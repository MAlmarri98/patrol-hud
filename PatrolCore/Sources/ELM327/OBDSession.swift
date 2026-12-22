// OBDSession.swift (WP2). connect -> negotiate -> discover -> poll, with auto-reconnect.
import Foundation
import PIDDecoding

/// Forwards client log lines into the session event stream.
private struct EventLogSink: LogSink {
    let continuation: AsyncStream<SessionEvent>.Continuation
    func log(_ e: LogEntry) {
        continuation.yield(.log(e))
    }
}

public actor OBDSession {
    /// Single consumer: AppModel. (`nonisolated let` so it can be read without `await`.)
    public nonisolated let events: AsyncStream<SessionEvent>

    // MARK: Private types

    private enum JobKind: Sendable {
        case dtc
        case raw(RawCommand)
        case clear(confirmed: Bool)
    }

    private enum JobResult: Sendable {
        case dtcs([DTC])
        case text(String)
        case done
        case sessionError(SessionError)
        case clearError(ClearDTCError)
    }

    private struct Job {
        let kind: JobKind
        let continuation: CheckedContinuation<JobResult, Never>
    }

    private enum NegotiationResult {
        case success(OBDProtocol)
        case adapterSilent(String)
        case noECU(String)
        /// Every protocol failed, but these answered 0100 with an all-zero bitmap (probe PIDs directly).
        case emptyBitmap([OBDProtocol])
        case cancelled
    }

    private enum PollExit {
        case cancelled, linkLost, reinit, rebuild
    }

    private enum PollResult {
        case sample, noData, bad, timeout, linkLost
    }

    // MARK: State

    private let continuation: AsyncStream<SessionEvent>.Continuation
    private let transport: any OBDTransport
    private let time: any TimeSource
    private let client: ELM327Client
    private var settings: SessionSettings

    private var runTask: Task<Void, Never>?
    private var pumpsStarted = false

    private var jobs: [Job] = []
    private var consoleMode = false
    private var reinitRequested = false
    private var rebuildRequested = false
    private var rawNeedsReinit = false
    private var ready = false
    private var linkDown = false
    private var transportOpen = false

    private var currentProtocol: OBDProtocol?
    /// Protocol in use after a direct-probe fallback (never remembered). Only used for timeouts and headers.
    private var probedProtocol: OBDProtocol?
    /// A remembered protocol failed: ignore it (and settings.rememberedProtocol) until another one works.
    private var rememberedForgotten = false
    private var lastATDPN: String?
    private var supportedCache: SupportedPIDs?
    private var diag = Diagnostics()
    private var meter = SampleRateMeter()
    private var scheduler = PollScheduler(items: [])
    private var pollFocus: MetricKey?
    private var noDataCounts: [MetricKey: Int] = [:]
    private var customByID: [UUID: CustomPID] = [:]
    private var lastRPM: Sample?
    private var lastDiagEmit: Date = .distantPast
    private var consecutiveFailures = 0
    private var backoff = BackoffPolicy()
    private var attempt = 0

    private var wakeContinuation: CheckedContinuation<Void, Never>?
    private var wakePending = false

    public init(transport: any OBDTransport, settings: SessionSettings, time: any TimeSource = SystemTimeSource()) {
        let (stream, continuation) = AsyncStream<SessionEvent>.makeStream(bufferingPolicy: .bufferingNewest(256))
        self.events = stream
        self.continuation = continuation
        self.transport = transport
        self.time = time
        self.settings = settings
        self.client = ELM327Client(transport: transport, time: time, log: EventLogSink(continuation: continuation))
    }

    // MARK: Public API

    /// connect -> negotiate -> discover -> poll; auto-reconnect with BackoffPolicy on errors. Idempotent.
    public func start() {
        guard runTask == nil else { return }
        startPumps()
        backoff = BackoffPolicy()
        attempt = 0
        runTask = Task { await self.run() }
    }

    public func stop() async {
        let task = runTask
        runTask = nil
        task?.cancel()
        ready = false
        await client.abort()
        wake()
        await task?.value
        transportOpen = false
        await transport.close()
        failJobs()
        scheduler = PollScheduler(items: [])
        emit(.state(.idle))
    }

    /// Polls `key` as fast as the adapter answers, plus coolant every 5 s, until called with nil. Survives reconnects.
    public func setPollFocus(_ key: MetricKey?) {
        pollFocus = key
        scheduler.focus = key
        wake()
    }

    /// Custom PIDs, enabled metrics.
    public func update(settings newSettings: SessionSettings) {
        let changed = newSettings.customPIDs != settings.customPIDs
            || newSettings.disabledMetrics != settings.disabledMetrics
        settings = newSettings
        if changed, ready {
            rebuildRequested = true
            wake()
        }
    }

    /// Modes 03 + 07, queued between polls.
    public func readDTCs() async throws(SessionError) -> [DTC] {
        switch await submit(.dtc) {
        case .dtcs(let codes): return codes
        case .sessionError(let error): throw error
        default: throw SessionError.notReady
        }
    }

    /// Mode 04, only after ClearDTCGuard passes (session fetches a fresh 010C first).
    public func clearDTCs(confirmed: Bool) async throws(ClearDTCError) {
        switch await submit(.clear(confirmed: confirmed)) {
        case .done: return
        case .clearError(let error): throw error
        default: throw ClearDTCError.engineStateUnknown
        }
    }

    /// Policy-checked; returns raw text minus '>'.
    public func sendRaw(_ text: String) async throws(SessionError) -> String {
        switch RawCommandPolicy.validate(text) {
        case .failure(let rejection):
            throw SessionError.rejected(rejection)
        case .success(let command):
            switch await submit(.raw(command)) {
            case .text(let reply): return reply
            case .sessionError(let error): throw error
            default: throw SessionError.notReady
            }
        }
    }

    /// on: pause polling; off: re-init if any requiresReinit command ran, then resume.
    public func setConsoleMode(_ on: Bool) async {
        consoleMode = on
        if !on, rawNeedsReinit {
            rawNeedsReinit = false
            reinitRequested = true
        }
        wake()
    }

    // MARK: Pumps (transport streams are single-consumer; the session owns them)

    private func startPumps() {
        guard !pumpsStarted else { return }
        pumpsStarted = true
        let t = transport
        let c = client
        Task {
            for await bytes in t.inbound {
                await c.receive(bytes)
            }
        }
        Task { [weak self] in
            for await state in t.states {
                guard let self else { return }
                await self.handle(state: state)
            }
        }
    }

    private func handle(state: TransportState) async {
        switch state {
        case .unavailable(let reason):
            emit(.state(.unavailable(reason)))
        case .disconnected(let reason):
            guard transportOpen else { return }   // late notification for a close we initiated
            note("link lost: \(reason ?? "unknown")", level: .warning)
            linkDown = true
            await client.abort()
            wake()
        case .connected(let name):
            diag.adapterName = name
        case .idle, .connecting:
            break
        }
    }

    // MARK: Main loop

    private func run() async {
        var needOpen = true
        var skipNegotiation = false

        outer: while !Task.isCancelled {
            if needOpen {
                emit(.state(.connecting))
                transportOpen = false
                ready = false
                let failure = await openTransport()
                if let failure {
                    if case .cancelled = failure, Task.isCancelled { break outer }
                    if case .unavailable(let reason) = failure {
                        emit(.state(.unavailable(reason)))
                        if !(await pause(backoff.nextDelay())) { break outer }
                    } else {
                        note("open failed: \(failure)", level: .warning)
                        if !(await reconnectWait()) { break outer }
                    }
                    continue outer
                }
                transportOpen = true
                linkDown = false
                await client.reset()
                needOpen = false
                skipNegotiation = false
            }

            let supported: SupportedPIDs
            if skipNegotiation, let cached = supportedCache {
                supported = cached
            } else {
                emit(.state(.initializing(diag.adapterName ?? "adapter")))
                var directFound: SupportedPIDs?
                switch await negotiate() {
                case .cancelled:
                    break outer
                case .adapterSilent(let reason):
                    note("adapter silent: \(reason)", level: .warning)
                    diag.lastError = reason
                    await closeTransport()
                    needOpen = true
                    if !(await reconnectWait()) { break outer }
                    continue outer
                case .noECU(let reason):
                    note("no ECU answer: \(reason)", level: .warning)
                    diag.lastError = reason
                    let delay = backoff.nextDelay()
                    emit(.state(.waitingForECU(retryIn: delay)))
                    if !(await pause(delay)) { break outer }
                    continue outer
                case .success(let proto):
                    rememberedForgotten = false
                    probedProtocol = nil
                    if proto != .auto, proto != currentProtocol { emit(.protocolLearned(proto)) }
                    if proto != .auto { currentProtocol = proto }
                    setProtocolDescription(proto == .auto ? (currentProtocol ?? .auto) : proto)
                case .emptyBitmap(let candidates):
                    note("no protocol returned a PID bitmap, probing PIDs directly", level: .warning)
                    currentProtocol = nil
                    emit(.state(.discovering))
                    directFound = await directProbeAcrossProtocols(candidates)
                    if directFound == nil {
                        if Task.isCancelled { break outer }
                        if linkDown {
                            await closeTransport()
                            needOpen = true
                            if !(await reconnectWait()) { break outer }
                        } else {
                            let delay = backoff.nextDelay()
                            emit(.state(.waitingForECU(retryIn: delay)))
                            if !(await pause(delay)) { break outer }
                        }
                        continue outer
                    }
                }

                if let direct = directFound {
                    supported = direct
                    supportedCache = direct
                } else {
                    emit(.state(.discovering))
                    guard let found = await discover() else {
                        if Task.isCancelled { break outer }
                        if linkDown {
                            await closeTransport()
                            needOpen = true
                            if !(await reconnectWait()) { break outer }
                        } else {
                            let delay = backoff.nextDelay()
                            emit(.state(.waitingForECU(retryIn: delay)))
                            if !(await pause(delay)) { break outer }
                        }
                        continue outer
                    }
                    supported = found
                    supportedCache = found
                }
            }
            skipNegotiation = false
            diag.supported = supported

            buildItems(supported: supported)
            consecutiveFailures = 0
            ready = true
            emit(.state(.polling))
            emitDiagnostics(force: true)

            let exit = await pollLoop()
            ready = false
            failJobs()
            switch exit {
            case .cancelled:
                break outer
            case .linkLost:
                await closeTransport()
                needOpen = true
                if !(await reconnectWait()) { break outer }
            case .reinit:
                break
            case .rebuild:
                skipNegotiation = true
            }
        }
        ready = false
        failJobs()
    }

    private func openTransport() async -> TransportError? {
        do {
            try await transport.open()
            return nil
        } catch {
            return (error as? TransportError) ?? .notConnected
        }
    }

    private func closeTransport() async {
        transportOpen = false
        await client.abort()
        await transport.close()
    }

    /// Emits `.reconnecting` and sleeps the next backoff delay. False if cancelled.
    private func reconnectWait() async -> Bool {
        attempt += 1
        let delay = backoff.nextDelay()
        emit(.state(.reconnecting(attempt: attempt, retryIn: delay)))
        return await pause(delay)
    }

    private func pause(_ duration: Duration) async -> Bool {
        do {
            try await time.sleep(for: duration)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    // MARK: Requests

    private func ask(_ command: String, _ timeout: Duration) async -> Result<ELMReply, ELMError> {
        let result = await client.request(command, timeout: timeout)
        if case .failure(let error) = result {
            switch error {
            case .timeout:
                diag.timeouts += 1
                diag.lastError = "timeout: \(command)"
            case .disconnected:
                diag.lastError = "disconnected"
            case .transport(let e):
                diag.lastError = "transport: \(e)"
            case .stoppedTwice:
                diag.lastError = "STOPPED: \(command)"
            }
        }
        return result
    }

    // MARK: Negotiation

    private func negotiate() async -> NegotiationResult {
        let remembered = settings.initialProtocol(current: currentProtocol, rememberedForgotten: rememberedForgotten)
        var machine = NegotiationMachine(remembered: remembered)
        var step = machine.start()
        lastATDPN = nil
        var fatal = false
        var silent = false
        var announced = false
        while true {
            if Task.isCancelled { return .cancelled }
            switch step {
            case .succeeded(let proto):
                if lastATDPN == nil { await queryATDPN() }
                if let remembered, remembered != .auto, proto != remembered { currentProtocol = nil }
                return .success(proto)
            case .failed(let reason):
                if Task.isCancelled { return .cancelled }
                // A remembered protocol that did not lead to a working link is forgotten.
                if let remembered, remembered != .auto {
                    rememberedForgotten = true
                    currentProtocol = nil
                }
                if fatal || silent { return .adapterSilent(reason) }
                if !machine.emptyBitmapProtocols.isEmpty { return .emptyBitmap(machine.emptyBitmapProtocols) }
                return .noECU(reason)
            case .send(let command, let timeout):
                if command == "0100", !announced {
                    announced = true
                    emit(.state(.negotiating(currentProtocol ?? settings.rememberedProtocol)))
                }
                let result = await ask(command, timeout)
                if case .failure(let error) = result {
                    switch error {
                    case .disconnected, .transport:
                        fatal = true
                    case .timeout:
                        if command == "ATE0" { silent = true }
                    case .stoppedTwice:
                        break
                    }
                } else if case .success(let reply) = result, command == "ATDPN" {
                    recordATDPN(reply.raw)
                }
                step = machine.next(after: result.map { $0.response })
            }
        }
    }

    private func queryATDPN() async {
        if case .success(let reply) = await ask("ATDPN", .seconds(2)) { recordATDPN(reply.raw) }
    }

    private func recordATDPN(_ raw: String) {
        let text = raw.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        note("ATDPN: \(text)", level: .info)
        if !text.isEmpty { lastATDPN = text }
    }

    private func setProtocolDescription(_ proto: OBDProtocol) {
        var text = Self.describe(proto)
        if let atdpn = lastATDPN { text += " [ATDPN \(atdpn)]" }
        diag.protocolDescription = text
    }

    // MARK: Discovery

    private static let directProbePIDs: [UInt8] = [0x0C, 0x0D, 0x05, 0x04, 0x11, 0x0F, 0x10, 0x0E, 0x06, 0x07, 0x42]

    /// Last resort when no protocol returns a PID bitmap: ask for common PIDs one by one on each candidate
    /// protocol. Any valid answer marks that PID supported. The protocol is NOT remembered.
    private func directProbeAcrossProtocols(_ candidates: [OBDProtocol]) async -> SupportedPIDs? {
        for proto in candidates {
            if Task.isCancelled || linkDown { return nil }
            guard case .success(let set) = await ask("ATSP\(proto.rawValue)", .seconds(2)), set.response == .ok else { continue }
            probedProtocol = proto
            var supported = SupportedPIDs()
            var first = true
            for code in Self.directProbePIDs {
                if Task.isCancelled || linkDown { return nil }
                let timeout = (first && proto.isKLine) ? max(proto.initTimeout, .seconds(10)) : proto.requestTimeout
                first = false
                guard case .success(let reply) = await ask("01" + Self.hex(code), timeout),
                      case .data(let lines) = reply.response else { continue }
                if lines.contains(where: { $0.count >= 3 && $0[0] == 0x41 && $0[1] == code }) {
                    supported.insert(code)
                }
            }
            if !supported.isEmpty {
                setProtocolDescription(proto)
                note("direct probe found PIDs on protocol \(proto.rawValue)", level: .info)
                await queryATDPN()
                setProtocolDescription(proto)
                return supported
            }
        }
        probedProtocol = nil
        diag.lastError = "no PIDs answered direct probe"
        return nil
    }

    private func discover() async -> SupportedPIDs? {
        if case .success(let reply) = await ask("ATI", .seconds(2)) {
            switch reply.response {
            case .text(let text): diag.elmVersion = text
            default: break
            }
        }
        var supported = SupportedPIDs()
        var base: UInt8 = 0x00
        while true {
            if Task.isCancelled { return nil }
            let proto = currentProtocol ?? probedProtocol ?? .auto
            let first = base == 0x00
            let result = await ask("01" + Self.hex(base), (first && proto.isKLine) ? .seconds(10) : .seconds(5))
            guard case .success(let reply) = result else { return nil }
            guard case .data(let lines) = reply.response else { break }
            for line in lines where line.count >= 6 && line[0] == 0x41 && line[1] == base {
                supported.merge(base: base, bitmap: Array(line[2..<6]))
            }
            if base >= 0x40 { break }
            let next = base + 0x20
            if !supported.shouldQuery(nextBase: next) { break }
            base = next
        }
        if supported.isEmpty {
            diag.lastError = "no supported PIDs reported"
            note("no supported PIDs reported", level: .warning)
            return nil
        }
        return supported
    }

    private func buildItems(supported: SupportedPIDs) {
        var items: [PollItem] = []
        var voltage: VoltageSource = .none
        for spec in StandardPIDs.all {
            if settings.disabledMetrics.contains(spec.id) { continue }
            let key = MetricKey.standard(spec.id)
            if spec.id == .voltage {
                if supported.supports(spec.pid.code) {
                    items.append(PollItem(key: key, command: spec.pid.command, pollClass: spec.pollClass))
                    voltage = .pid0142
                } else {
                    items.append(PollItem(key: key, command: "ATRV", pollClass: .slow))
                    voltage = .atrv
                }
                continue
            }
            if supported.supports(spec.pid.code) {
                items.append(PollItem(key: key, command: spec.pid.command, pollClass: spec.pollClass))
            } else {
                emit(.unsupported(key))
            }
        }
        customByID = [:]
        for custom in settings.customPIDs where custom.enabled {
            switch RawCommandPolicy.validate(custom.command) {
            case .failure(let rejection):
                note("custom PID \(custom.name) rejected: \(rejection)", level: .warning)
            case .success(let command):
                guard !command.text.hasPrefix("AT") else { continue }
                let pollClass: PollClass = (custom.pollClass == .verySlow) ? .verySlow : .slow
                let header = custom.header?.trimmingCharacters(in: .whitespaces)
                items.append(PollItem(key: .custom(custom.id), command: command.text,
                                      header: (header?.isEmpty ?? true) ? nil : header, pollClass: pollClass))
                customByID[custom.id] = custom
            }
        }
        scheduler = PollScheduler(items: items)
        scheduler.focus = pollFocus
        noDataCounts = [:]
        diag.voltageSource = voltage
    }

    // MARK: Polling

    private func pollLoop() async -> PollExit {
        while true {
            if Task.isCancelled { return .cancelled }
            if linkDown { return .linkLost }
            if !jobs.isEmpty {
                let job = jobs.removeFirst()
                let result = await execute(job.kind)
                job.continuation.resume(returning: result)
                continue
            }
            if consoleMode {
                await waitForWake()
                continue
            }
            if reinitRequested {
                reinitRequested = false
                return .reinit
            }
            if rebuildRequested {
                rebuildRequested = false
                return .rebuild
            }
            guard let item = scheduler.next(now: time.now()) else {
                if !(await pause(.milliseconds(250))) { return .cancelled }
                continue
            }
            let result = await poll(item)
            scheduler.didComplete(item, at: time.now())
            switch result {
            case .sample:
                consecutiveFailures = 0
                if attempt != 0 {
                    backoff.reset()
                    attempt = 0
                }
            case .noData:
                break
            case .bad, .timeout:
                consecutiveFailures += 1
                if consecutiveFailures >= 3 {
                    note("3 consecutive failures, re-initialising", level: .warning)
                    consecutiveFailures = 0
                    return .reinit
                }
            case .linkLost:
                return .linkLost
            }
            emitDiagnostics(force: false)
        }
    }

    private func poll(_ item: PollItem) async -> PollResult {
        let proto = currentProtocol ?? probedProtocol ?? .auto
        var headerSet = false
        if let header = item.header {
            let set = await ask("ATSH" + header, .seconds(2))
            guard case .success(let reply) = set, reply.response == .ok else {
                if case .failure(let error) = set { return Self.isLinkError(error) ? .linkLost : .timeout }
                return .bad
            }
            headerSet = true
        }
        let result = await ask(item.command, proto.requestTimeout)
        if headerSet {
            if let defaultHeader = proto.defaultHeader {
                _ = await ask("ATSH" + defaultHeader, .seconds(2))
            } else {
                reinitRequested = true
            }
        }
        switch result {
        case .failure(let error):
            return Self.isLinkError(error) ? .linkLost : .timeout
        case .success(let reply):
            switch reply.response {
            case .data(let lines):
                return accept(item: item, lines: lines, text: nil)
            case .text(let text):
                return accept(item: item, lines: [], text: text)
            case .noData, .unknownCommand, .error:
                diag.noData += 1
                let count = (noDataCounts[item.key] ?? 0) + 1
                noDataCounts[item.key] = count
                if count >= 3 {
                    scheduler.remove(item.key)
                    emit(.unsupported(item.key))
                    note("\(item.command) unsupported after 3 empty answers", level: .info)
                }
                return .noData
            case .unableToConnect, .busInitError, .canError, .stopped, .bufferFull, .busBusy, .ok:
                diag.lastError = "\(reply.response)"
                return .bad
            }
        }
    }

    private func accept(item: PollItem, lines: [[UInt8]], text: String?) -> PollResult {
        var value: Double?
        switch item.key {
        case .standard(let id):
            let spec = StandardPIDs.spec(id)
            if item.command == "ATRV" {
                if let text {
                    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: "V", with: "")
                        .replacingOccurrences(of: "v", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    if let parsed = Double(cleaned), spec.range.contains(parsed) { value = parsed }
                }
            } else if let line = lines.first(where: { $0.count >= 2 && $0[0] == 0x41 && $0[1] == spec.pid.code }) {
                value = spec.decode(Array(line.dropFirst(2)))
            }
        case .custom(let uuid):
            if let custom = customByID[uuid], let line = lines.first {
                let echo = custom.command.count / 2
                let start = echo + custom.dataOffset
                if start >= 0, line.count > start,
                   let evaluated = custom.formula.evaluate(Array(line.dropFirst(start))),
                   custom.range.contains(evaluated) {
                    value = evaluated
                }
            }
        }
        guard let value else {
            note("could not decode \(item.command)", level: .warning)
            return .noData
        }
        let now = time.now()
        let sample = Sample(key: item.key, value: value, date: now)
        if item.key == .standard(.rpm) { lastRPM = sample }
        meter.record(item.key, at: now)
        noDataCounts[item.key] = 0
        emit(.sample(sample))
        return .sample
    }

    private static func isLinkError(_ error: ELMError) -> Bool {
        switch error {
        case .disconnected, .transport: return true
        case .timeout, .stoppedTwice: return false
        }
    }

    private func emitDiagnostics(force: Bool) {
        let now = time.now()
        guard force || now.timeIntervalSince(lastDiagEmit) >= 1 else { return }
        lastDiagEmit = now
        var rates: [MetricKey: Double] = [:]
        for spec in StandardPIDs.all {
            let key = MetricKey.standard(spec.id)
            let rate = meter.rate(key, now: now)
            if rate > 0 { rates[key] = rate }
        }
        for id in customByID.keys {
            let rate = meter.rate(.custom(id), now: now)
            if rate > 0 { rates[.custom(id)] = rate }
        }
        diag.rateHz = rates
        diag.totalRateHz = meter.rate(nil, now: now)
        emit(.diagnostics(diag))
    }

    // MARK: Jobs

    private func submit(_ kind: JobKind) async -> JobResult {
        guard ready else { return .sessionError(.notReady) }
        return await withCheckedContinuation { (continuation: CheckedContinuation<JobResult, Never>) in
            jobs.append(Job(kind: kind, continuation: continuation))
            wake()
        }
    }

    private func failJobs() {
        let pending = jobs
        jobs.removeAll()
        for job in pending {
            job.continuation.resume(returning: .sessionError(.notReady))
        }
    }

    private func execute(_ kind: JobKind) async -> JobResult {
        let proto = currentProtocol ?? probedProtocol ?? .auto
        switch kind {
        case .dtc:
            var stored: [DTC] = []
            var pending: [DTC] = []
            for (command, isStored) in [("03", true), ("07", false)] {
                switch await ask(command, .seconds(5)) {
                case .failure(let error):
                    if Self.isLinkError(error) { linkDown = true }
                    return .sessionError(.elm(error))
                case .success(let reply):
                    switch reply.response {
                    case .data(let lines):
                        let codes = DTC.decodeResponses(lines, kind: isStored ? .stored : .pending)
                        if isStored { stored = codes } else { pending = codes }
                    case .noData:
                        break
                    default:
                        return .sessionError(.noData)
                    }
                }
            }
            return .dtcs(stored + pending)

        case .raw(let command):
            if command.requiresReinit { rawNeedsReinit = true }
            switch await ask(command.text, .seconds(5)) {
            case .failure(let error):
                if Self.isLinkError(error) { linkDown = true }
                return .sessionError(.elm(error))
            case .success(let reply):
                return .text(reply.raw.trimmingCharacters(in: .whitespacesAndNewlines))
            }

        case .clear(let confirmed):
            // Fresh RPM first: the guard rejects stale or running-engine state.
            var fresh: Sample?
            if case .success(let reply) = await ask("010C", proto.requestTimeout),
               case .data(let lines) = reply.response,
               let line = lines.first(where: { $0.count >= 2 && $0[0] == 0x41 && $0[1] == 0x0C }),
               let value = StandardPIDs.spec(.rpm).decode(Array(line.dropFirst(2))) {
                let sample = Sample(key: .standard(.rpm), value: value, date: time.now())
                fresh = sample
                lastRPM = sample
                emit(.sample(sample))
            }
            switch ClearDTCGuard.check(lastRPM: fresh, confirmed: confirmed, now: time.now()) {
            case .failure(let error):
                return .clearError(error)
            case .success:
                break
            }
            switch await ask("04", .seconds(5)) {
            case .failure(let error):
                if Self.isLinkError(error) { linkDown = true }
                return .clearError(.failed("\(error)"))
            case .success(let reply):
                if case .data(let lines) = reply.response, lines.contains(where: { $0.first == 0x44 }) {
                    return .done
                }
                return .clearError(.failed(reply.raw))
            }
        }
    }

    // MARK: Wake signal

    private func waitForWake() async {
        if wakePending {
            wakePending = false
            return
        }
        if Task.isCancelled { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            wakeContinuation = continuation
        }
    }

    private func wake() {
        if let continuation = wakeContinuation {
            wakeContinuation = nil
            continuation.resume()
        } else {
            wakePending = true
        }
    }

    // MARK: Helpers

    private func emit(_ event: SessionEvent) {
        continuation.yield(event)
    }

    private func note(_ message: String, level: LogEntry.Level = .info) {
        continuation.yield(.log(LogEntry(date: time.now(), level: level, category: .session, message: message)))
    }

    private static func hex(_ byte: UInt8) -> String {
        let digits = Array("0123456789ABCDEF")
        return String([digits[Int(byte >> 4)], digits[Int(byte & 0x0F)]])
    }

    private static func describe(_ proto: OBDProtocol) -> String {
        switch proto {
        case .auto: return "Automatic"
        case .j1850pwm: return "SAE J1850 PWM"
        case .j1850vpw: return "SAE J1850 VPW"
        case .iso9141: return "ISO 9141-2"
        case .kwpSlow: return "ISO 14230-4 KWP (5 baud init)"
        case .kwpFast: return "ISO 14230-4 KWP (fast init)"
        case .can11_500: return "ISO 15765-4 CAN (11 bit, 500 kbaud)"
        case .can29_500: return "ISO 15765-4 CAN (29 bit, 500 kbaud)"
        case .can11_250: return "ISO 15765-4 CAN (11 bit, 250 kbaud)"
        case .can29_250: return "ISO 15765-4 CAN (29 bit, 250 kbaud)"
        }
    }
}
