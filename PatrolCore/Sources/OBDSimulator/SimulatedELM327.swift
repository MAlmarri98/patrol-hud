// SimulatedELM327.swift (WP4). A text-level ELM327 simulator with time-based physical scenarios.
//
// It behaves like a real adapter on the wire: commands end with CR, replies end with "\r\r>" (or CRLF with
// linefeeds on), echo is on until ATE0, SEARCHING... / BUS INIT lines appear on the first bus request, unknown
// commands answer "?", unsupported PIDs answer NO DATA, and replies arrive split into small random chunks.
// All delays use the injected `TimeSource`, so tests with `ManualTimeSource` are fully deterministic.
import Foundation
import PIDDecoding
import ELM327

public struct SimOptions: Sendable {
    /// ATSP0 + first request answers SEARCHING... / UNABLE TO CONNECT (the K-line-only variant uses this).
    public var failAutoDetect = false
    /// The one protocol the imaginary car speaks. `.auto` is treated as `.can11_500`.
    public var workingProtocol: OBDProtocol = .can11_500
    /// Time the first request takes when a K-line (3/4/5) init or a failing auto-search happens.
    public var kLineInitDelay: Duration = .seconds(3)
    /// false: 0142 is NO DATA and not in the bitmaps (so the app must fall back to ATRV).
    public var supportsPID42 = true
    public var splitChunkSize: ClosedRange<Int> = 1...20
    public var responseLatency: Duration = .milliseconds(60)
    public var seed: UInt64 = 1

    public init() {}
}

public actor SimulatedELM327: OBDTransport {
    public nonisolated let states: AsyncStream<TransportState>
    public nonisolated let inbound: AsyncStream<[UInt8]>

    public static let adapterName = "Simulated ELM327"
    static let version = "ELM327 v1.5"

    private let statesContinuation: AsyncStream<TransportState>.Continuation
    private let inboundContinuation: AsyncStream<[UInt8]>.Continuation
    private let options: SimOptions
    private let time: any TimeSource

    private var scenario: Scenario
    private var scenarioStart: Date
    private var rng: SplitMix64

    // Link state
    private var isOpen = false
    private var generation = 0
    private var pendingOpenFailures = SimTiming.openFailuresBeforeSuccess
    private var rxBuffer = ""
    private var queue: [String] = []
    private var draining = false
    private var drainTask: Task<Void, Never>?
    private var dropTask: Task<Void, Never>?

    // ELM327 state (reset by ATZ / ATD / open)
    private var echoOn = true
    private var linefeeds = true
    private var spaces = true
    private var headersOn = false
    private var selected: OBDProtocol = .auto
    private var active: OBDProtocol?     // set once the bus is initialised
    private var storedDTCs: [String] = SimDemoData.storedDTCs
    private var pendingDTCs: [String] = SimDemoData.pendingDTCs

    public init(scenario: Scenario, options: SimOptions = .init(), time: any TimeSource = SystemTimeSource()) {
        let (states, statesContinuation) = AsyncStream<TransportState>.makeStream()
        let (inbound, inboundContinuation) = AsyncStream<[UInt8]>.makeStream()
        self.states = states
        self.statesContinuation = statesContinuation
        self.inbound = inbound
        self.inboundContinuation = inboundContinuation
        self.scenario = scenario
        self.options = options
        self.time = time
        self.scenarioStart = time.now()
        self.rng = SplitMix64(seed: options.seed)
    }

    /// Live switch. The scenario's own clock restarts from the moment of the switch.
    public func setScenario(_ s: Scenario) {
        scenario = s
        scenarioStart = time.now()
        scheduleDropIfNeeded()
    }

    // MARK: - OBDTransport

    public func open() async throws(TransportError) {
        if isOpen { return }
        statesContinuation.yield(.connecting)
        if scenario == .disconnection, pendingOpenFailures > 0 {
            pendingOpenFailures -= 1
            statesContinuation.yield(.disconnected(reason: "Simulated open failure"))
            throw .notConnected
        }
        resetLink()
        resetELM()
        isOpen = true
        statesContinuation.yield(.connected(name: Self.adapterName))
        scheduleDropIfNeeded()
    }

    public func close() async {
        resetLink()
        statesContinuation.yield(.disconnected(reason: nil))
    }

    public func send(_ bytes: [UInt8]) async throws(TransportError) {
        guard isOpen else { throw .notConnected }
        for b in bytes {
            switch b {
            case 13:
                if !rxBuffer.isEmpty {
                    queue.append(rxBuffer)
                    rxBuffer = ""
                }
            case 10, 0:
                break
            default:
                rxBuffer.unicodeScalars.append(Unicode.Scalar(b))
            }
        }
        startDrainIfNeeded()
    }

    // MARK: - Link lifecycle

    private func resetLink() {
        isOpen = false
        generation += 1
        drainTask?.cancel()
        drainTask = nil
        dropTask?.cancel()
        dropTask = nil
        queue = []
        draining = false
        rxBuffer = ""
    }

    private func resetELM() {
        echoOn = true
        linefeeds = true
        spaces = true
        headersOn = false
        selected = .auto
        active = nil
    }

    private func scheduleDropIfNeeded() {
        dropTask?.cancel()
        dropTask = nil
        guard scenario == .disconnection, isOpen else { return }
        let gen = generation
        let time = self.time
        dropTask = Task {
            do { try await time.sleep(for: SimTiming.dropInterval) } catch { return }
            await self.forceDrop(generation: gen)
        }
    }

    private func forceDrop(generation g: Int) {
        guard g == generation, isOpen, scenario == .disconnection else { return }
        resetLink()
        pendingOpenFailures = SimTiming.openFailuresBeforeSuccess
        statesContinuation.yield(.disconnected(reason: "Simulated link loss"))
    }

    // MARK: - Command queue (one command at a time, like the real chip)

    private func startDrainIfNeeded() {
        guard !draining, !queue.isEmpty else { return }
        draining = true
        drainTask = Task { await self.drain() }
    }

    private func drain() async {
        let gen = generation
        while gen == generation, !queue.isEmpty {
            let typed = queue.removeFirst()
            let (bytes, extra) = handle(typed)
            do { try await time.sleep(for: options.responseLatency + extra) } catch { return }
            guard gen == generation, isOpen else { return }
            emit(bytes)
        }
        if gen == generation { draining = false }
    }

    /// Splits `bytes` into random chunks (deterministic for a given seed) and delivers them.
    private func emit(_ bytes: [UInt8]) {
        let lo = max(1, options.splitChunkSize.lowerBound)
        let hi = max(lo, options.splitChunkSize.upperBound)
        var i = 0
        while i < bytes.count {
            let n = min(rng.next(in: lo...hi), bytes.count - i)
            inboundContinuation.yield(Array(bytes[i..<(i + n)]))
            i += n
        }
    }

    // MARK: - Reply construction

    private struct Reply {
        var lines: [String]
        var extraDelay: Duration = .zero
        init(_ lines: [String], extraDelay: Duration = .zero) {
            self.lines = lines
            self.extraDelay = extraDelay
        }
    }

    private func handle(_ typed: String) -> (bytes: [UInt8], extra: Duration) {
        let echoed = echoOn
        let normalized = typed.uppercased().filter { $0 != " " }
        let reply = respond(normalized)
        let eol = linefeeds ? "\r\n" : "\r"
        var text = ""
        if echoed { text += typed + "\r" }
        for line in reply.lines { text += line + eol }
        text += eol + ">"
        return (Array(text.utf8), reply.extraDelay)
    }

    private func respond(_ cmd: String) -> Reply {
        if cmd.hasPrefix("AT") { return respondAT(String(cmd.dropFirst(2))) }
        guard cmd.count >= 2, cmd.count % 2 == 0, cmd.allSatisfy({ $0.isHexDigit }) else { return Reply(["?"]) }
        return respondOBD(SimHex.parse(cmd))
    }

    private func physical() -> SimPhysical {
        SimModel.state(scenario, t: time.now().timeIntervalSince(scenarioStart))
    }

    private var workingProtocol: OBDProtocol {
        options.workingProtocol == .auto ? .can11_500 : options.workingProtocol
    }

    private static let acceptedATPrefixes = [
        "SH", "CAF", "AT", "ST", "CFC", "AL", "NL", "AR", "FE", "SS", "SW", "CRA", "CF", "CM", "FC", "JE",
        "M0", "M1", "R0", "R1", "PC", "LP", "CV", "IB", "SD", "SR", "KW", "JS", "JHF", "D0", "D1", "DM", "V0", "V1",
    ]

    private func respondAT(_ arg: String) -> Reply {
        switch arg {
        case "Z":
            resetELM()
            return Reply(["", Self.version], extraDelay: .milliseconds(300))
        case "WS":
            active = nil
            return Reply(["", Self.version], extraDelay: .milliseconds(150))
        case "D":
            resetELM()
            return Reply(["OK"])
        case "I":
            return Reply([Self.version])
        case "E0": echoOn = false; return Reply(["OK"])
        case "E1": echoOn = true; return Reply(["OK"])
        case "L0": linefeeds = false; return Reply(["OK"])
        case "L1": linefeeds = true; return Reply(["OK"])
        case "S0": spaces = false; return Reply(["OK"])
        case "S1": spaces = true; return Reply(["OK"])
        case "H0": headersOn = false; return Reply(["OK"])
        case "H1": headersOn = true; return Reply(["OK"])
        case "RV":
            return Reply([String(format: "%.1fV", physical().volts)])
        case "DPN":
            let n = active ?? selected
            let digit = String(n.rawValue, radix: 16, uppercase: true)
            if selected == .auto { return Reply([active == nil ? "A0" : "A" + digit]) }
            return Reply([digit])
        case "DP":
            let desc = Self.describe(active ?? selected)
            return Reply([selected == .auto ? "AUTO, " + desc : desc])
        default:
            break
        }
        if arg.hasPrefix("SP") || arg.hasPrefix("TP") {
            var rest = arg.dropFirst(2)
            if rest.hasPrefix("A") { rest = rest.dropFirst() }   // ATTPA6 = "try, auto"
            guard rest.count == 1, let n = Int(rest, radix: 10), let p = OBDProtocol(rawValue: n) else {
                return Reply(["?"])
            }
            selected = p
            active = nil
            return Reply(["OK"])
        }
        if Self.acceptedATPrefixes.contains(where: { arg.hasPrefix($0) }) {
            return Reply(["OK"])
        }
        return Reply(["?"])
    }

    static func describe(_ p: OBDProtocol) -> String {
        switch p {
        case .auto: "N/A"
        case .j1850pwm: "SAE J1850 PWM"
        case .j1850vpw: "SAE J1850 VPW"
        case .iso9141: "ISO 9141-2"
        case .kwpSlow: "ISO 14230-4 (KWP 5BAUD)"
        case .kwpFast: "ISO 14230-4 (KWP FAST)"
        case .can11_500: "ISO 15765-4 (CAN 11/500)"
        case .can29_500: "ISO 15765-4 (CAN 29/500)"
        case .can11_250: "ISO 15765-4 (CAN 11/250)"
        case .can29_250: "ISO 15765-4 (CAN 29/250)"
        }
    }

    // MARK: OBD requests

    /// Tries to bring the bus up (first OBD request after ATZ / ATSP). Returns the status lines and the time taken.
    private func connectBus() -> (lines: [String], ok: Bool, delay: Duration) {
        let working = workingProtocol
        if selected == .auto {
            if options.failAutoDetect {
                return (["SEARCHING...", "UNABLE TO CONNECT"], false, options.kLineInitDelay)
            }
            active = working
            if working.isKLine {
                return (["SEARCHING...", "BUS INIT: ...OK"], true, options.kLineInitDelay)
            }
            return (["SEARCHING..."], true, .milliseconds(300))
        }
        if selected == working {
            active = working
            if working.isKLine { return (["BUS INIT: ...OK"], true, options.kLineInitDelay) }
            return ([], true, .milliseconds(100))
        }
        if selected.isKLine {
            return (["BUS INIT: ...ERROR"], false, options.kLineInitDelay)
        }
        return (["UNABLE TO CONNECT"], false, .milliseconds(100))
    }

    private func respondOBD(_ req: [UInt8]) -> Reply {
        var prefix: [String] = []
        var delay: Duration = .zero
        if active == nil {
            let result = connectBus()
            prefix = result.lines
            delay = result.delay
            if !result.ok { return Reply(prefix, extraDelay: delay) }
        }
        guard let proto = active else { return Reply(["UNABLE TO CONNECT"]) }
        if proto.isKLine { delay += .milliseconds(120) }   // slow K-line round trip

        guard let groups = payloads(for: req, proto: proto) else {
            return Reply(prefix + ["NO DATA"], extraDelay: delay)
        }
        var lines = prefix
        for payload in groups { lines += frames(payload, proto: proto) }
        return Reply(lines, extraDelay: delay)
    }

    /// Logical response payloads (one per ECU frame group) or nil for NO DATA.
    private func payloads(for req: [UInt8], proto: OBDProtocol) -> [[UInt8]]? {
        let mode = req[0]
        switch mode {
        case 0x01:
            guard req.count >= 2 else { return nil }
            let pid = req[1]
            if [0x00, 0x20, 0x40, 0x60].contains(pid) {
                guard let map = bitmap(base: pid) else { return nil }
                return [[0x41, pid] + map]
            }
            guard SimModel.supportedPIDs.contains(pid) || pid == 0x42,
                  pid < 0x40 || options.supportsPID42,
                  let data = SimModel.data(pid: pid, physical())
            else { return nil }
            return [[0x41, pid] + data]
        case 0x03:
            return dtcPayloads(responseMode: 0x43, codes: storedDTCs, proto: proto)
        case 0x07:
            return dtcPayloads(responseMode: 0x47, codes: pendingDTCs, proto: proto)
        case 0x04:
            storedDTCs = []
            pendingDTCs = []
            return [[0x44]]
        default:
            return nil
        }
    }

    /// Supported-PID bitmap for the 32 PIDs after `base`, consistent with what `payloads(for:)` answers.
    private func bitmap(base: UInt8) -> [UInt8]? {
        switch base {
        case 0x40 where !options.supportsPID42: return nil
        case 0x60: return nil
        default: break
        }
        var out = [UInt8](repeating: 0, count: 4)
        for off in 1...32 {
            let pid = Int(base) + off
            var on = SimModel.supportedPIDs.contains(UInt8(pid))
            if pid == 0x42 { on = options.supportsPID42 }
            if pid == 0x20 { on = true }                          // chain flag: 0120 exists
            if pid == 0x40 { on = options.supportsPID42 }         // chain flag: 0140 exists
            if pid == 0x60 { on = false }
            if on { out[(off - 1) / 8] |= UInt8(0x80 >> ((off - 1) % 8)) }
        }
        return out
    }

    private func dtcPayloads(responseMode: UInt8, codes: [String], proto: OBDProtocol) -> [[UInt8]] {
        let encoded = codes.compactMap { SimDTCCodec.encode($0) }
        let pairs: [UInt8] = encoded.flatMap { (pair: (UInt8, UInt8)) -> [UInt8] in [pair.0, pair.1] }
        if proto.isCAN {
            let head: [UInt8] = [responseMode, UInt8(pairs.count / 2)]
            return [head + pairs]   // count byte; multi-frame if > 5 bytes of codes
        }
        // K-line / J1850: no count byte, three DTCs (6 bytes) per line, padded with 00.
        if pairs.isEmpty { return [[responseMode] + [UInt8](repeating: 0, count: 6)] }
        var out: [[UInt8]] = []
        var i = 0
        while i < pairs.count {
            var chunk = Array(pairs[i..<min(i + 6, pairs.count)])
            while chunk.count < 6 { chunk.append(0) }
            out.append([responseMode] + chunk)
            i += 6
        }
        return out
    }

    // MARK: Framing

    private func hex(_ bytes: [UInt8]) -> String {
        let parts = bytes.map { SimHex.byte($0) }
        return spaces ? parts.joined(separator: " ") + " " : parts.joined()
    }

    private func frames(_ payload: [UInt8], proto: OBDProtocol) -> [String] {
        guard proto.isCAN else {
            if headersOn {
                var f: [UInt8] = [0x48, 0x6B, 0x10] + payload
                f.append(UInt8(truncatingIfNeeded: f.reduce(0) { Int($0) + Int($1) }))
                return [hex(f)]
            }
            return [hex(payload)]
        }
        let header = proto == .can29_500 || proto == .can29_250 ? "18DAF110" : "7E8"
        if payload.count <= 7 {
            if headersOn {
                var padded = [UInt8(payload.count)] + payload
                while padded.count < 8 { padded.append(0) }
                return [header + (spaces ? " " : "") + hex(padded)]
            }
            return [hex(payload)]
        }
        // ISO-TP multi-frame: first frame carries 6 data bytes, each consecutive frame 7.
        let total = payload.count
        let first = Array(payload[0..<6])
        var lines: [String] = []
        var rest = Array(payload[6...])
        if headersOn {
            lines.append(header + (spaces ? " " : "") + hex([UInt8(0x10 | (total >> 8)), UInt8(total & 0xFF)] + first))
        } else {
            lines.append(SimHex.three(total))
            lines.append("0:" + (spaces ? " " : "") + hex(first))
        }
        var seq = 1
        while !rest.isEmpty {
            var chunk = Array(rest.prefix(7))
            rest.removeFirst(chunk.count)
            while chunk.count < 7 { chunk.append(0) }
            if headersOn {
                lines.append(header + (spaces ? " " : "") + hex([UInt8(0x20 | (seq & 0x0F))] + chunk))
            } else {
                lines.append(SimHex.digit(seq) + ":" + (spaces ? " " : "") + hex(chunk))
            }
            seq += 1
        }
        return lines
    }
}
