// ConsultIILive.swift. Read-only Nissan Consult II (KWP2000 service 22 over ISO 14230, ATSP5) live session.
// Init sequence copied from a working Car Scanner log on a vLinker (ELM327 v2.3). Every command passes
// ConsultIISafety before it reaches the transport. Candidate value formulas are UNCONFIRMED hypotheses.
import Foundation
import PIDDecoding

// MARK: - Frames and parsing

/// One positive service 22 reply. `data` excludes the 62, the 2-byte id and the checksum.
public struct ConsultIIFrame: Sendable, Equatable {
    public let id: UInt16
    public let data: [UInt8]

    public init(id: UInt16, data: [UInt8]) {
        self.id = id
        self.data = data
    }

    /// Big-endian integer of `data` (0 when empty).
    public var rawValue: Int { data.reduce(0) { ($0 << 8) | Int($1) } }

    /// Hex of `data`, uppercase, no spaces (e.g. "0065").
    public var hex: String { data.map { ConsultIIHex.byte($0) }.joined() }
}

public enum ConsultIIParseResult: Sendable, Equatable {
    case positive(ConsultIIFrame)
    case negative(service: UInt8, code: UInt8)
    case invalid(String)
}

/// Parses one adapter reply (ATH1, ATS0): "85FC10" + "62" + id(2) + data + checksum. Low nibble of byte 1 =
/// byte count from 62 through data. Checksum = sum of all previous bytes mod 256. Ignores spaces, "SEARCHING...",
/// "BUS INIT: OK" (with or without a line break after it) and a trailing ">".
public enum ConsultIIParser {
    public static func parse(_ text: String) -> ConsultIIParseResult {
        let upper = text.uppercased()
        if upper.contains("ERROR") { return .invalid(firstLine(upper)) }
        if upper.contains("NO DATA") { return .invalid("NO DATA") }
        var negative: ConsultIIParseResult?
        var firstProblem: String?
        for piece in upper.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            var line = String(piece)
            for noise in ["SEARCHING", "BUS INIT", "OK", ">", ".", ":"] {
                line = line.replacingOccurrences(of: noise, with: "")
            }
            line = line.filter { !$0.isWhitespace }
            if line.isEmpty { continue }
            let result = parseFrame(line)
            switch result {
            case .positive: return result
            case .negative: if negative == nil { negative = result }
            case .invalid(let why): if firstProblem == nil { firstProblem = why }
            }
        }
        return negative ?? .invalid(firstProblem ?? "empty reply")
    }

    /// `hex` is compact uppercase text of one frame.
    static func parseFrame(_ hex: String) -> ConsultIIParseResult {
        guard hex.count % 2 == 0, hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            return .invalid("not hex: \(hex)")
        }
        var bytes: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            bytes.append(UInt8(hex[i..<j], radix: 16) ?? 0)
            i = j
        }
        guard bytes.count >= 4, bytes[0] & 0xC0 == 0x80 else { return .invalid("bad header: \(hex)") }
        let count = Int(bytes[0] & 0x3F)
        let payloadEnd = 3 + count
        let hasChecksum = bytes.count == payloadEnd + 1
        guard count >= 1, hasChecksum || bytes.count == payloadEnd else { return .invalid("bad length: \(hex)") }
        if hasChecksum {
            let sum = bytes[0..<payloadEnd].reduce(UInt8(0)) { $0 &+ $1 }
            guard sum == bytes[payloadEnd] else { return .invalid("bad checksum: \(hex)") }
        }
        let payload = Array(bytes[3..<payloadEnd])
        if payload[0] == 0x7F {
            guard payload.count >= 3 else { return .invalid("short negative reply: \(hex)") }
            return .negative(service: payload[1], code: payload[2])
        }
        // A positive frame must carry its checksum.
        guard hasChecksum else { return .invalid("missing checksum: \(hex)") }
        guard payload[0] == 0x62, payload.count >= 3 else { return .invalid("not a service 22 reply: \(hex)") }
        let id = UInt16(payload[1]) << 8 | UInt16(payload[2])
        return .positive(ConsultIIFrame(id: id, data: Array(payload.dropFirst(3))))
    }

    private static func firstLine(_ s: String) -> String {
        s.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? s
    }
}

enum ConsultIIHex {
    static func byte(_ b: UInt8) -> String {
        let s = String(b, radix: 16, uppercase: true)
        return s.count == 1 ? "0" + s : s
    }

    static func id(_ id: UInt16) -> String {
        let s = String(id, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 4 - s.count)) + s
    }
}

// MARK: - Candidates (UNCONFIRMED)

/// `transform` is nil for ids with no hypothesis (label "unknown", candidate value nil).
public struct ConsultIICandidate: Sendable {
    public let id: UInt16
    public let label: String
    public let unit: String
    public let transform: (@Sendable (Int) -> Double)?

    public init(id: UInt16, label: String, unit: String, transform: (@Sendable (Int) -> Double)?) {
        self.id = id
        self.label = label
        self.unit = unit
        self.transform = transform
    }

    public func value(_ raw: Int) -> Double? { transform?(raw) }
}

public enum ConsultIICandidates {
    /// Polled every cycle, in this order.
    public static let fastIDs: [UInt16] = [0x1201, 0x1101, 0x1103, 0x1102, 0x1209]
    /// Polled every 5th cycle (cycles 0, 5, 10, ...), after the fast ids, in this order.
    public static let slowIDs: [UInt16] = [0x110D, 0x1123, 0x1124, 0x1118, 0x1119, 0x1204,
                                           0x1100, 0x1120, 0x1140, 0x1200, 0x1220, 0x1300, 0x1302,
                                           0x1108, 0x120F, 0x1210]
    public static var pollIDs: [UInt16] { fastIDs + slowIDs }

    private static func known(_ id: UInt16, _ label: String, _ unit: String,
                              _ f: @escaping @Sendable (Int) -> Double) -> ConsultIICandidate {
        ConsultIICandidate(id: id, label: label, unit: unit, transform: f)
    }

    /// Client hypotheses, keyed by id. Every polled id has an entry.
    public static let all: [UInt16: ConsultIICandidate] = {
        var table: [UInt16: ConsultIICandidate] = [:]
        for id in fastIDs + slowIDs {
            table[id] = ConsultIICandidate(id: id, label: "unknown", unit: "", transform: nil)
        }
        let list = [
            known(0x1201, "Engine speed", "rpm") { Double($0) * 10 },
            known(0x1101, "Coolant temp", "C") { Double($0) - 50 },
            known(0x1103, "Battery voltage", "V") { Double($0) * 0.08 },
            known(0x1102, "Vehicle speed", "km/h") { Double($0) },
            known(0x110D, "Intake air temp", "C") { Double($0) - 50 },
            known(0x1123, "A/F alpha B1", "%") { Double($0) },
            known(0x1124, "A/F alpha B2", "%") { Double($0) },
            known(0x1118, "O2 sensor B1", "mV") { Double($0) * 10 },
            known(0x1119, "O2 sensor B2", "mV") { Double($0) * 10 },
            known(0x1204, "MAF voltage", "V") { Double($0) * 0.005 },
        ]
        for c in list { table[c.id] = c }
        return table
    }()

    public static func candidate(for id: UInt16) -> ConsultIICandidate {
        all[id] ?? ConsultIICandidate(id: id, label: "unknown", unit: "", transform: nil)
    }
}

// MARK: - Rows and state

public struct ConsultIIRow: Sendable, Identifiable, Equatable {
    public let id: UInt16
    /// Data bytes as hex ("" until the first positive reply).
    public var rawHex: String
    public var rawDecimal: Int?
    public var label: String
    /// UNCONFIRMED candidate value (nil when unknown or not yet read).
    public var candidateValue: Double?
    public var unit: String
    public var lastUpdate: Date?
    public var sampleCount: Int
    /// "waiting", "ok", "no reply", "rejected", "invalid".
    public var status: String

    public init(id: UInt16, rawHex: String = "", rawDecimal: Int? = nil, label: String, candidateValue: Double? = nil,
                unit: String, lastUpdate: Date? = nil, sampleCount: Int = 0, status: String = "waiting") {
        self.id = id
        self.rawHex = rawHex
        self.rawDecimal = rawDecimal
        self.label = label
        self.candidateValue = candidateValue
        self.unit = unit
        self.lastUpdate = lastUpdate
        self.sampleCount = sampleCount
        self.status = status
    }

    /// "1201".
    public var idHex: String { ConsultIIHex.id(id) }
}

public enum ConsultIIState: Sendable, Equatable {
    case idle
    case connecting
    case running
    case failed(String)
}

// MARK: - Safety

public enum ConsultIISafetyError: Error, Sendable, Equatable {
    case refused(String)
}

/// Read-only filter: only the listed AT commands and service 22 requests (^22[0-9A-F]{4}[0-9A-F]*$).
public enum ConsultIISafety {
    public static let allowedAT: Set<String> = ["ATZ", "ATD0", "ATE0", "ATH1", "ATM0", "ATS0", "ATAT1", "ATSP5",
                                                "ATAL", "ATIB10", "ATSH8110FC", "ATST20", "ATST64", "ATSW05",
                                                "ATWM221201"]

    /// Returns the normalised command (uppercase, whitespace removed) or throws.
    public static func validate(_ command: String) throws(ConsultIISafetyError) -> String {
        let text = String(command.uppercased().filter { !$0.isWhitespace })
        if allowedAT.contains(text) { return text }
        if text.count >= 6, text.hasPrefix("22"), text.allSatisfy({ $0.isASCII && $0.isHexDigit }) { return text }
        throw .refused(command)
    }

    public static func isAllowed(_ command: String) -> Bool {
        (try? validate(command)) != nil
    }
}

// MARK: - Session

public actor ConsultIISession {
    public static let initCommands = ["ATZ", "ATD0", "ATE0", "ATH1", "ATM0", "ATS0", "ATAT1", "ATSP5", "ATAL",
                                      "ATIB10", "ATSH8110FC", "ATST20", "ATSW05"]
    public static let startRequest = "2212010401"
    public static let startAttempts = 3
    public static let keepAliveCommands = ["ATWM221201", "ATST64"]
    /// Every 5th cycle (0, 5, 10, ...) also polls the slow ids.
    public static let slowEvery = 5
    /// This many consecutive non-ok replies in the poll loop ends the session as failed.
    public static let maxConsecutiveFailures = 20

    /// "22" + id + "1" (trailing 1 = expected reply count).
    public static func pollCommand(_ id: UInt16) -> String { "22" + ConsultIIHex.id(id) + "1" }

    /// Ids polled in cycle `cycle` (0-based), in order.
    public static func pollIDs(cycle: Int) -> [UInt16] {
        cycle % slowEvery == 0 ? ConsultIICandidates.fastIDs + ConsultIICandidates.slowIDs
                               : ConsultIICandidates.fastIDs
    }

    private let transport: any OBDTransport
    private let time: any TimeSource
    private let requestTimeout: Duration
    private let openTimeout: Duration

    /// Single consumer each. Buffer keeps only the newest values.
    public nonisolated let updates: AsyncStream<[ConsultIIRow]>
    public nonisolated let stateStream: AsyncStream<ConsultIIState>
    private let updatesCont: AsyncStream<[ConsultIIRow]>.Continuation
    private let stateCont: AsyncStream<ConsultIIState>.Continuation

    public private(set) var state: ConsultIIState = .idle
    private var rowsByID: [UInt16: ConsultIIRow] = [:]
    private var runTask: Task<Void, Never>?

    // Reply plumbing.
    private var accumulator = ResponseAccumulator()
    private var pending: [String] = []
    private var waiter: (token: Int, continuation: CheckedContinuation<String?, Never>)?
    private var waitToken = 0

    /// `transport.inbound` is single-consumer: use one session per transport instance.
    public init(transport: any OBDTransport, time: any TimeSource = SystemTimeSource(),
                requestTimeout: Duration = .seconds(2), openTimeout: Duration = .seconds(20)) {
        self.transport = transport
        self.time = time
        self.requestTimeout = requestTimeout
        self.openTimeout = openTimeout
        (updates, updatesCont) = AsyncStream.makeStream(of: [ConsultIIRow].self, bufferingPolicy: .bufferingNewest(1))
        (stateStream, stateCont) = AsyncStream.makeStream(of: ConsultIIState.self, bufferingPolicy: .bufferingNewest(8))
        rowsByID = Self.freshRows()
    }

    // MARK: Public API

    /// Opens the transport and starts init + polling in the background. Returns immediately.
    public func start() async {
        guard runTask == nil else { return }
        rowsByID = Self.freshRows()
        updatesCont.yield(snapshot())
        setState(.connecting)
        runTask = Task { await self.run() }
    }

    /// Cancels polling, closes the transport and waits for the run to end. State becomes idle (unless failed).
    public func stop() async {
        guard let task = runTask else { return }
        task.cancel()
        await task.value
    }

    /// Rows in poll order.
    public func snapshot() -> [ConsultIIRow] {
        ConsultIICandidates.pollIDs.compactMap { rowsByID[$0] }
    }

    public func tableText() -> String {
        Self.tableText(snapshot())
    }

    public static func tableText(_ rows: [ConsultIIRow]) -> String {
        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s + " " : s + String(repeating: " ", count: n - s.count) }
        var lines = ["UNCONFIRMED candidate values",
                     pad("ID", 6) + pad("RAW HEX", 10) + pad("RAW DEC", 9) + pad("LABEL", 18) + "CANDIDATE"]
        for r in rows {
            let dec = r.rawDecimal.map(String.init) ?? "-"
            let hex = r.rawHex.isEmpty ? "-" : r.rawHex
            let value: String
            if let v = r.candidateValue {
                value = String(format: "%.2f", v) + (r.unit.isEmpty ? "" : " " + r.unit)
            } else {
                value = "-"
            }
            lines.append(pad(r.idHex, 6) + pad(hex, 10) + pad(dec, 9) + pad(r.label, 18) + value
                         + (r.status == "ok" ? "" : "  (\(r.status))"))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Run

    private static func freshRows() -> [UInt16: ConsultIIRow] {
        var rows: [UInt16: ConsultIIRow] = [:]
        for id in ConsultIICandidates.pollIDs {
            let c = ConsultIICandidates.candidate(for: id)
            rows[id] = ConsultIIRow(id: id, label: c.label, unit: c.unit)
        }
        return rows
    }

    private func setState(_ s: ConsultIIState) {
        state = s
        stateCont.yield(s)
    }

    private enum Stop: Error { case failed(String) }

    private func run() async {
        if let failure = await openTransportWithRetry() {
            await transport.close()
            finish(Task.isCancelled ? .idle : .failed(failure))
            return
        }
        let inbound = transport.inbound
        let reader = Task { [weak self] in
            for await bytes in inbound { await self?.feed(bytes) }
        }
        let outcome: ConsultIIState
        do {
            try await initialise()
            setState(.running)
            try await pollLoop()
            outcome = .idle
        } catch Stop.failed(let message) {
            outcome = Task.isCancelled ? .idle : .failed(message)
        } catch {
            outcome = Task.isCancelled ? .idle : .failed("\(error)")
        }
        reader.cancel()
        await transport.close()
        finish(outcome)
    }

    private func finish(_ s: ConsultIIState) {
        resolveWaiter(nil)
        runTask = nil
        setState(s)
    }

    private enum OpenOutcome: Sendable {
        case opened
        case failed(TransportError)
        case timedOut
    }

    /// Opens the transport, retrying once after 2 s. Returns nil on success, otherwise the failure text.
    private func openTransportWithRetry() async -> String? {
        var failure = "Could not open the adapter"
        for attempt in 0..<2 {
            if attempt > 0 {
                await transport.close()
                do { try await time.sleep(for: .seconds(2)) } catch { return "Cancelled" }
            }
            if Task.isCancelled { return "Cancelled" }
            let started = time.now()
            let outcome = await openTransport()
            if Task.isCancelled { return "Cancelled" }
            let elapsed = String(format: "%.1f", time.now().timeIntervalSince(started))
            switch outcome {
            case .opened:
                return nil
            case .failed(let error):
                failure = "Could not open the adapter: \(error.detail) after \(elapsed) s"
            case .timedOut:
                failure = "Could not open the adapter: timed out after \(elapsed) s"
            }
        }
        return failure
    }

    private func openTransport() async -> OpenOutcome {
        let transport = self.transport
        let time = self.time
        let limit = openTimeout
        return await withTaskGroup(of: OpenOutcome.self) { group in
            group.addTask {
                do {
                    try await transport.open()
                    return OpenOutcome.opened
                } catch {
                    return OpenOutcome.failed((error as? TransportError) ?? .notConnected)
                }
            }
            group.addTask {
                try? await time.sleep(for: limit)
                return OpenOutcome.timedOut
            }
            let first: OpenOutcome = await group.next() ?? OpenOutcome.timedOut
            group.cancelAll()
            return first
        }
    }

    private func initialise() async throws {
        for cmd in Self.initCommands {
            let timeout: Duration = cmd == "ATZ" ? .seconds(5) : requestTimeout
            guard let raw = try await exchange(cmd, timeout: timeout) else { throw Stop.failed("Adapter did not answer \(cmd)") }
            if raw.contains("?") { throw Stop.failed("Adapter refused \(cmd)") }
        }
        var started = false
        for _ in 0..<Self.startAttempts {
            let raw = try await exchange(Self.startRequest, timeout: .seconds(8))
            if let raw, case .positive(let frame) = ConsultIIParser.parse(raw), frame.id == 0x1201 {
                apply(id: 0x1201, raw: raw)
                started = true
                break
            }
        }
        guard started else { throw Stop.failed("ECU did not answer (BUS INIT failed \(Self.startAttempts) times)") }
        for cmd in Self.keepAliveCommands {
            guard let raw = try await exchange(cmd, timeout: requestTimeout) else { throw Stop.failed("Adapter did not answer \(cmd)") }
            if raw.contains("?") { throw Stop.failed("Adapter refused \(cmd)") }
        }
    }

    private func pollLoop() async throws {
        var cycle = 0
        var failures = 0
        while !Task.isCancelled {
            for id in Self.pollIDs(cycle: cycle) {
                try Task.checkCancellation()
                let raw = try await exchange(Self.pollCommand(id), timeout: requestTimeout)
                if apply(id: id, raw: raw) { failures = 0 } else { failures += 1 }
                if failures >= Self.maxConsecutiveFailures {
                    throw Stop.failed("Lost ECU connection (\(failures) requests without a reply)")
                }
            }
            cycle += 1
        }
    }

    /// Updates the row for `id`. Returns true for a positive or negative (rejected) reply.
    @discardableResult
    private func apply(id: UInt16, raw: String?) -> Bool {
        guard var row = rowsByID[id] else { return false }
        var answered = false
        if let raw {
            switch ConsultIIParser.parse(raw) {
            case .positive(let frame) where frame.id == id:
                row.rawHex = frame.hex
                row.rawDecimal = frame.rawValue
                row.candidateValue = ConsultIICandidates.candidate(for: id).value(frame.rawValue)
                row.lastUpdate = time.now()
                row.sampleCount += 1
                row.status = "ok"
                answered = true
            case .positive:
                row.status = "invalid"
            case .negative:
                row.status = "rejected"
                answered = true
            case .invalid(let why):
                row.status = why == "NO DATA" || why.contains("ERROR") ? "no reply" : "invalid"
            }
        } else {
            row.status = "no reply"
        }
        rowsByID[id] = row
        updatesCont.yield(snapshot())
        return answered
    }

    // MARK: Exchange

    /// Safety-checked send; returns the reply text (without '>') or nil on timeout.
    private func exchange(_ command: String, timeout: Duration) async throws -> String? {
        let text = try ConsultIISafety.validate(command)
        try Task.checkCancellation()
        pending.removeAll()
        accumulator.reset()
        do {
            try await transport.send(Array((text + "\r").utf8))
        } catch {
            throw Stop.failed("Send failed: \(error)")
        }
        let reply = await waitReply(timeout: timeout)
        try Task.checkCancellation()
        return reply
    }

    private func feed(_ bytes: [UInt8]) {
        for raw in accumulator.append(bytes) {
            if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if let w = waiter {
                waiter = nil
                w.continuation.resume(returning: raw)
            } else {
                pending.append(raw)
            }
        }
    }

    private func waitReply(timeout: Duration) async -> String? {
        if !pending.isEmpty { return pending.removeFirst() }
        waitToken += 1
        let token = waitToken
        let clock = time
        let timer = Task { [weak self] in
            do { try await clock.sleep(for: timeout) } catch { return }
            await self?.timerFired(token)
        }
        defer { timer.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in
                if Task.isCancelled {
                    c.resume(returning: nil)
                } else {
                    waiter = (token, c)
                }
            }
        } onCancel: {
            Task { await self.timerFired(token) }
        }
    }

    private func timerFired(_ token: Int) {
        guard let w = waiter, w.token == token else { return }
        waiter = nil
        w.continuation.resume(returning: nil)
    }

    private func resolveWaiter(_ value: String?) {
        if let w = waiter {
            waiter = nil
            w.continuation.resume(returning: value)
        }
    }
}
