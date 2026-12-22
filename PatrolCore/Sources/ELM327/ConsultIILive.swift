// ConsultIILive.swift. Read-only Nissan Consult II (KWP2000 service 22 over ISO 14230, ATSP5) live session.
// Init sequence copied from a working Car Scanner log on a vLinker (ELM327 v2.3). Every command passes
// ConsultIISafety before it reaches the transport. Each candidate carries a confidence level (ConsultIIConfidence).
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

// MARK: - Candidates

/// How far a candidate formula has been checked against a reference scanner (Car Scanner).
public enum ConsultIIConfidence: String, Sendable, Equatable, CaseIterable {
    /// Matched Car Scanner with the engine running.
    case confirmed
    /// Formula believed right but only a trivial value (e.g. 0 km/h) has been seen: verify on a drive.
    case verifyOnDrive
    /// Likely but not checked. Only reaches the dashboard when the user picks it (labelled "(unconfirmed)").
    case unconfirmed

    public var text: String {
        switch self {
        case .confirmed: "confirmed"
        case .verifyOnDrive: "verify on drive"
        case .unconfirmed: "unconfirmed"
        }
    }
}

/// What a Consult id carries. Only `.value` rows have a numeric conversion.
public enum ConsultIIKind: String, Sendable, Equatable, CaseIterable {
    /// Numeric value with a formula (see `confidence`).
    case value
    /// Status/switch bit-flag word: shown as hex + binary, no names.
    case bitFlags
    /// Static information, read once per session.
    case staticInfo
    /// Meaning not known: raw only.
    case unknown
}

/// Live screen grouping.
public enum ConsultIILiveSection: String, Sendable, Equatable, CaseIterable {
    case confirmed, unconfirmed, raw

    public var title: String {
        switch self {
        case .confirmed: "Confirmed"
        case .unconfirmed: "Unconfirmed"
        case .raw: "Raw (bit flags, static, unknown)"
        }
    }
}

/// `transform` is nil for ids with no hypothesis (candidate value nil).
public struct ConsultIICandidate: Sendable {
    public let id: UInt16
    public let label: String
    public let unit: String
    public let transform: (@Sendable (Int) -> Double)?
    public let confidence: ConsultIIConfidence
    public let kind: ConsultIIKind

    public init(id: UInt16, label: String, unit: String, transform: (@Sendable (Int) -> Double)?,
                confidence: ConsultIIConfidence = .unconfirmed, kind: ConsultIIKind? = nil) {
        self.id = id
        self.label = label
        self.unit = unit
        self.transform = transform
        self.confidence = confidence
        self.kind = kind ?? (transform == nil ? .unknown : .value)
    }

    public func value(_ raw: Int) -> Double? { transform?(raw) }

    /// Confirmed = value confirmed or verify-on-drive; Unconfirmed = value unconfirmed; Raw = everything else.
    public var section: ConsultIILiveSection {
        guard kind == .value else { return .raw }
        return confidence == .unconfirmed ? .unconfirmed : .confirmed
    }
}

public enum ConsultIICandidates {
    /// Polled every cycle, in this order.
    public static let fastIDs: [UInt16] = [0x1201, 0x1101, 0x1103, 0x1102, 0x1209]
    /// Polled every 5th cycle (cycles 0, 5, 10, ...), after the fast ids, in this order.
    public static let slowIDs: [UInt16] = valueSlowIDs + unconfirmedIDs + unknownIDs + bitFlagIDs
    /// Read once per session (in cycle 0, after the fast and slow ids).
    public static let staticIDs: [UInt16] = [0x1100, 0x1120, 0x1140, 0x1200, 0x1220, 0x1300]
    /// Every id the live screen reads, in row order.
    public static var pollIDs: [UInt16] { fastIDs + slowIDs + staticIDs }

    static let valueSlowIDs: [UInt16] = [0x110D, 0x1123, 0x1124, 0x1125, 0x1126, 0x1147, 0x1148, 0x1150,
                                         0x1204, 0x1206, 0x1207, 0x1208, 0x121B, 0x121C,
                                         0x120D, 0x120E, 0x120F, 0x1210, 0x1221, 0x1222]
    static let unconfirmedIDs: [UInt16] = [0x1118, 0x1119, 0x1108, 0x1110]
    static let unknownIDs: [UInt16] = [0x1106, 0x112D, 0x112E]
    public static let bitFlagIDs: [UInt16] = [0x1302, 0x1303, 0x1304, 0x1305, 0x1306, 0x1307, 0x1308,
                                              0x130A, 0x130B, 0x130F]

    private static func known(_ id: UInt16, _ label: String, _ unit: String, _ confidence: ConsultIIConfidence,
                              _ f: @escaping @Sendable (Int) -> Double) -> ConsultIICandidate {
        ConsultIICandidate(id: id, label: label, unit: unit, transform: f, confidence: confidence)
    }

    /// Formulas keyed by id (client numbers from Car Scanner in the comments). Every polled id has an entry.
    public static let all: [UInt16: ConsultIICandidate] = {
        var table: [UInt16: ConsultIICandidate] = [:]
        for id in unknownIDs {
            table[id] = ConsultIICandidate(id: id, label: "unknown", unit: "", transform: nil, kind: .unknown)
        }
        for id in bitFlagIDs {
            table[id] = ConsultIICandidate(id: id, label: "bit flags", unit: "", transform: nil, kind: .bitFlags)
        }
        for id in staticIDs {
            table[id] = ConsultIICandidate(id: id, label: "static", unit: "", transform: nil, kind: .staticInfo)
        }
        let list: [ConsultIICandidate] = [
            // Confirmed against Car Scanner.
            known(0x1201, "Engine speed", "rpm", .confirmed) { Double($0) * 12.5 },             // 69 -> 862.5
            known(0x1101, "Coolant temp", "C", .confirmed) { Double($0) - 50 },                 // 129 -> 79
            known(0x1103, "Battery voltage", "V", .confirmed) { Double($0) * 0.08 },            // 175 -> 14.0
            known(0x1204, "MAF voltage", "V", .confirmed) { Double($0) * 0.005 },               // 330 -> 1.65
            known(0x1209, "MAF air flow", "g/s", .confirmed) { Double($0) * 0.01 },             // 868 -> 8.68
            known(0x1206, "Injection pulse #1", "ms", .confirmed) { Double($0) * 0.01 },        // 342 -> 3.42
            known(0x1207, "Injection pulse #2", "ms", .confirmed) { Double($0) * 0.01 },        // 343 -> 3.43
            known(0x1208, "Base injection", "ms", .confirmed) { Double($0) / 2048 },            // 12629 -> 6.17
            known(0x121B, "Base inj. high threshold", "ms", .confirmed) { Double($0) / 2048 },  // 9175 -> 4.48
            known(0x121C, "Base inj. low threshold", "ms", .confirmed) { Double($0) / 2048 },   // 11346 -> 5.54
            known(0x120D, "Accel pedal sensor 1", "V", .confirmed) { Double($0) * 0.005 },      // 101 -> 0.505
            known(0x120E, "Accel pedal sensor 2", "V", .confirmed) { Double($0) * 0.005 },      // 102 -> 0.51
            known(0x120F, "Throttle sensor 1", "V", .confirmed) { Double($0) * 0.005 },         // 138 -> 0.69
            known(0x1210, "Throttle sensor 2", "V", .confirmed) { Double($0) * 0.005 },         // 123 -> 0.615
            known(0x1221, "Lowest MAF voltage", "V", .confirmed) { Double($0) * 0.005 },        // 276 -> 1.38
            known(0x1222, "Highest MAF voltage", "V", .confirmed) { Double($0) * 0.005 },       // 294 -> 1.47
            known(0x1123, "Short fuel trim B1", "%", .confirmed) { Double($0) - 100 },          // 95 -> -5
            known(0x1124, "Short fuel trim B2", "%", .confirmed) { Double($0) - 100 },
            known(0x1125, "Long fuel trim B1", "%", .confirmed) { Double($0) - 100 },           // 93 -> -7
            known(0x1126, "Long fuel trim B2", "%", .confirmed) { Double($0) - 100 },           // 94 -> -6
            known(0x1147, "Lowest STFT B1", "%", .confirmed) { Double($0) - 100 },              // 75 -> -25
            known(0x1148, "Highest STFT B1", "%", .confirmed) { Double($0) - 100 },             // 125 -> 25
            known(0x1150, "O2 heater duty", "%", .confirmed) { Double($0) * 10 },               // 11 -> 110
            known(0x110D, "Idle RPM setpoint", "rpm", .confirmed) { Double($0) * 12.5 },        // 66 -> 825
            // Client drive check: app read half the speedometer at raw x1, so raw x2.
            known(0x1102, "Vehicle speed", "km/h", .confirmed) { Double($0) * 2 },               // 30 -> 60
            // Likely, not yet confirmed.
            known(0x1118, "O2 sensor 1 B1", "V", .unconfirmed) { Double($0) * 0.01 },
            known(0x1119, "O2 sensor 1 B2", "V", .unconfirmed) { Double($0) * 0.01 },
            known(0x1108, "Ignition timing (raw)", "", .unconfirmed) { Double($0) },
            known(0x1110, "Idle corr. / EVAP (raw)", "", .unconfirmed) { Double($0) },
        ]
        for c in list { table[c.id] = c }
        return table
    }()

    public static func candidate(for id: UInt16) -> ConsultIICandidate {
        all[id] ?? ConsultIICandidate(id: id, label: "unknown", unit: "", transform: nil)
    }

    /// "0x20BF" style value as 16-bit binary groups: "0010 0000 1011 1111" (width follows the hex length).
    public static func binary(hex: String) -> String {
        guard !hex.isEmpty, let v = UInt64(hex, radix: 16) else { return "" }
        let bits = max(4, hex.count * 4)
        var s = String(v, radix: 2)
        s = String(repeating: "0", count: max(0, bits - s.count)) + s
        var groups: [String] = []
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 4, limitedBy: s.endIndex) ?? s.endIndex
            groups.append(String(s[i..<j]))
            i = j
        }
        return groups.joined(separator: " ")
    }
}

// MARK: - Rows and state

public struct ConsultIIRow: Sendable, Identifiable, Equatable {
    public let id: UInt16
    /// Data bytes as hex ("" until the first positive reply).
    public var rawHex: String
    public var rawDecimal: Int?
    public var label: String
    /// Candidate value (nil when unknown or not yet read). Trust level in `confidence`.
    public var candidateValue: Double?
    public var unit: String
    public var confidence: ConsultIIConfidence
    public var lastUpdate: Date?
    public var sampleCount: Int
    /// "waiting", "ok", "no reply", "rejected", "invalid".
    public var status: String

    public init(id: UInt16, rawHex: String = "", rawDecimal: Int? = nil, label: String, candidateValue: Double? = nil,
                unit: String, lastUpdate: Date? = nil, sampleCount: Int = 0, status: String = "waiting",
                confidence: ConsultIIConfidence = .unconfirmed) {
        self.id = id
        self.confidence = confidence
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

    /// What this id carries (value / bit flags / static / unknown).
    public var kind: ConsultIIKind { ConsultIICandidates.candidate(for: id).kind }

    /// Raw data as binary groups ("" until the first reply).
    public var rawBinary: String { ConsultIICandidates.binary(hex: rawHex) }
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
    /// Pause when a cycle has nothing to poll (no visible rows); the adapter keepalive covers the ECU.
    public static let idlePause: Duration = .milliseconds(100)
    /// This many consecutive non-ok replies in the poll loop ends the session as failed.
    public static let maxConsecutiveFailures = 20

    /// "22" + id + "1" (trailing 1 = expected reply count).
    public static func pollCommand(_ id: UInt16) -> String { "22" + ConsultIIHex.id(id) + "1" }

    /// Ids polled in cycle `cycle` (0-based), in order, with the default lists (static ids read in cycle 0).
    public static func pollIDs(cycle: Int) -> [UInt16] {
        let once: [UInt16] = cycle == 0 ? ConsultIICandidates.staticIDs : []
        return pollIDs(cycle: cycle, fast: ConsultIICandidates.fastIDs, slow: ConsultIICandidates.slowIDs, once: once)
    }

    /// All `fast` ids every cycle, then ONE `slow` id round-robin (`slow[cycle % slow.count]`), then every
    /// `once` id (the caller passes only the once ids not read yet). Duplicates are dropped.
    public static func pollIDs(cycle: Int, fast: [UInt16], slow: [UInt16], once: [UInt16]) -> [UInt16] {
        var ids: [UInt16] = []
        for id in fast where !ids.contains(id) { ids.append(id) }
        if !slow.isEmpty {
            let id = slow[cycle % slow.count]
            if !ids.contains(id) { ids.append(id) }
        }
        for id in once where !ids.contains(id) { ids.append(id) }
        return ids
    }

    private let transport: any OBDTransport
    private let time: any TimeSource
    private var fastIDs: [UInt16]
    private var slowIDs: [UInt16]
    private var onceIDs: [UInt16]
    /// Ids read once every `PollScheduler.focusCoolantInterval` seconds, between cycles.
    private var timedIDs: [UInt16] = []
    private var timedLast: [UInt16: Date] = [:]
    /// Once ids already attempted this session (not polled again).
    private var onceDone: Set<UInt16> = []
    /// Ids behind graphs that are not on screen: at most one read between cycles, <= 0.5 requests/s in total.
    private var backgroundIDs: [UInt16] = []
    private var backgroundLast: [UInt16: Date] = [:]
    private var backgroundLastAny: Date?
    /// Ids the ECU rejected, and unanswered tries per id, while the id never gave a value in this session.
    private var rejectedIDs: Set<UInt16> = []
    private var silentTries: [UInt16: Int] = [:]
    /// Completion times of the answered requests of the last `rateWindow` seconds.
    private var completions: [Date] = []
    private var orderedIDs: [UInt16] {
        var ids = fastIDs + slowIDs
        for id in timedIDs + onceIDs + backgroundIDs where !ids.contains(id) { ids.append(id) }
        return ids
    }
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
    /// `fastIDs` are polled every cycle, `slowIDs` one per cycle round-robin, `onceIDs` once per session.
    /// Defaults: the full candidate list.
    public init(transport: any OBDTransport, time: any TimeSource = SystemTimeSource(),
                requestTimeout: Duration = .seconds(2), openTimeout: Duration = .seconds(20),
                fastIDs: [UInt16] = ConsultIICandidates.fastIDs, slowIDs: [UInt16] = ConsultIICandidates.slowIDs,
                onceIDs: [UInt16] = ConsultIICandidates.staticIDs) {
        self.transport = transport
        self.time = time
        self.fastIDs = fastIDs
        self.slowIDs = slowIDs
        self.onceIDs = onceIDs
        self.requestTimeout = requestTimeout
        self.openTimeout = openTimeout
        (updates, updatesCont) = AsyncStream.makeStream(of: [ConsultIIRow].self, bufferingPolicy: .bufferingNewest(1))
        (stateStream, stateCont) = AsyncStream.makeStream(of: ConsultIIState.self, bufferingPolicy: .bufferingNewest(8))
        rowsByID = Self.freshRows(fastIDs + slowIDs + onceIDs)
    }

    // MARK: Public API

    /// Opens the transport and starts init + polling in the background. Returns immediately.
    public func start() async {
        guard runTask == nil else { return }
        rowsByID = Self.freshRows(orderedIDs)
        onceDone = []
        backgroundLast = [:]
        backgroundLastAny = nil
        rejectedIDs = []
        silentTries = [:]
        completions = []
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

    /// Replaces the poll lists (takes effect from the next cycle). New ids get fresh rows; existing rows are kept.
    /// `once` nil keeps the current once list; once ids already read are not read again.
    /// `timed` ids are read right away and then every 5 s, whatever the cycle length.
    /// `background` ids are read rarely (see `backgroundInterval`); calling this again does not make them due.
    public func setPollIDs(fast: [UInt16], slow: [UInt16], once: [UInt16]? = nil, timed: [UInt16] = [],
                           background: [UInt16] = []) {
        backgroundIDs = background
        fastIDs = fast
        slowIDs = slow
        timedIDs = timed
        timedLast = [:]
        if let once { onceIDs = once }
        for id in fast + slow + timed + onceIDs + background where rowsByID[id] == nil {
            let c = ConsultIICandidates.candidate(for: id)
            rowsByID[id] = ConsultIIRow(id: id, label: c.label, unit: c.unit, confidence: c.confidence)
        }
    }

    public static let maxSilentTries = 3
    public static let rateWindow: TimeInterval = 10

    /// Seconds between two reads of the same background id: at most 0.5 requests/s for all of them together.
    public static func backgroundInterval(count: Int) -> TimeInterval { TimeInterval(max(10, 2 * count)) }

    /// The background id to read now, or nil. Reads are spread evenly; the id read longest ago goes first.
    public static func backgroundDue(ids: [UInt16], lastRead: [UInt16: Date], lastAny: Date?, now: Date) -> UInt16? {
        guard !ids.isEmpty else { return nil }
        let spacing = backgroundInterval(count: ids.count) / Double(ids.count)
        if let lastAny, now.timeIntervalSince(lastAny) < spacing { return nil }
        return ids.first { lastRead[$0] == nil } ?? ids.min { lastRead[$0]! < lastRead[$1]! }
    }

    /// Ids that never gave a value in this session and were rejected or stayed silent `maxSilentTries` times.
    public func refusedIDs() -> Set<UInt16> {
        rejectedIDs.union(silentTries.filter { $0.value >= Self.maxSilentTries }.keys)
    }

    /// Answered requests per second over the last 10 s. Nil until 2 s were measured.
    public func requestRate() -> Double? {
        let now = time.now()
        let recent = completions.filter { now.timeIntervalSince($0) <= Self.rateWindow }
        guard let first = recent.first, recent.count > 1 else { return nil }
        let span = now.timeIntervalSince(first)
        return span >= 2 ? Double(recent.count) / span : nil
    }

    /// Current poll lists (fast, slow).
    public func pollLists() -> (fast: [UInt16], slow: [UInt16]) { (fastIDs, slowIDs) }

    /// Rows in poll order.
    public func snapshot() -> [ConsultIIRow] {
        orderedIDs.compactMap { rowsByID[$0] }
    }

    public func tableText() -> String {
        Self.tableText(snapshot())
    }

    public static func tableText(_ rows: [ConsultIIRow]) -> String {
        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s + " " : s + String(repeating: " ", count: n - s.count) }
        var lines = ["Consult II values (level per row: confirmed / verify on drive / unconfirmed)",
                     pad("ID", 6) + pad("RAW HEX", 10) + pad("RAW DEC", 9) + pad("LABEL", 20) + pad("LEVEL", 17) + "VALUE"]
        for r in rows {
            let dec = r.rawDecimal.map(String.init) ?? "-"
            let hex = r.rawHex.isEmpty ? "-" : r.rawHex
            let value: String
            if let v = r.candidateValue {
                value = String(format: "%.2f", v) + (r.unit.isEmpty ? "" : " " + r.unit)
            } else if r.kind == .bitFlags, !r.rawHex.isEmpty {
                value = r.rawBinary
            } else {
                value = "-"
            }
            lines.append(pad(r.idHex, 6) + pad(hex, 10) + pad(dec, 9) + pad(r.label, 20) + pad(r.confidence.text, 17) + value
                         + (r.status == "ok" ? "" : "  (\(r.status))"))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Run

    private static func freshRows(_ ids: [UInt16]) -> [UInt16: ConsultIIRow] {
        var rows: [UInt16: ConsultIIRow] = [:]
        for id in ids {
            let c = ConsultIICandidates.candidate(for: id)
            rows[id] = ConsultIIRow(id: id, label: c.label, unit: c.unit, confidence: c.confidence)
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
            let pendingOnce = onceIDs.filter { !onceDone.contains($0) }
            let now = time.now()
            let due = timedIDs.filter { PollScheduler.focusCoolantDue(last: timedLast[$0], now: now) }
            for id in due { timedLast[id] = now }
            let ids = Self.pollIDs(cycle: cycle, fast: fastIDs, slow: slowIDs, once: due + pendingOnce)
            for id in pendingOnce { onceDone.insert(id) }
            if ids.isEmpty {
                try await time.sleep(for: Self.idlePause)
            }
            for id in ids {
                try Task.checkCancellation()
                let raw = try await exchange(Self.pollCommand(id), timeout: requestTimeout)
                let answered = apply(id: id, raw: raw)
                noteReply(id: id, answered: answered, linkWasUp: failures == 0)
                if answered { failures = 0 } else { failures += 1 }
                if failures >= Self.maxConsecutiveFailures {
                    throw Stop.failed("Lost ECU connection (\(failures) requests without a reply)")
                }
            }
            try await pollBackground(linkIsUp: failures == 0)
            cycle += 1
        }
    }

    /// At most one background read per cycle. A silent background id never counts as a lost connection.
    private func pollBackground(linkIsUp: Bool) async throws {
        let refused = refusedIDs()
        let ids = backgroundIDs.filter { !refused.contains($0) }
        let now = time.now()
        guard linkIsUp, let id = Self.backgroundDue(ids: ids, lastRead: backgroundLast, lastAny: backgroundLastAny,
                                                    now: now) else { return }
        backgroundLast[id] = now
        // Count from the planned time, not the slightly later cycle, so reads do not drift apart.
        let spacing = Self.backgroundInterval(count: ids.count) / Double(ids.count)
        let planned = backgroundLastAny.map { $0.addingTimeInterval(spacing) } ?? now
        backgroundLastAny = now.timeIntervalSince(planned) < spacing ? planned : now
        let raw = try await exchange(Self.pollCommand(id), timeout: requestTimeout)
        noteReply(id: id, answered: apply(id: id, raw: raw), linkWasUp: true)
    }

    /// Request rate and refused bookkeeping. Silence only counts against an id while the link works.
    private func noteReply(id: UInt16, answered: Bool, linkWasUp: Bool) {
        if answered {
            let now = time.now()
            completions.append(now)
            if let old = completions.first, now.timeIntervalSince(old) > Self.rateWindow {
                completions.removeAll { now.timeIntervalSince($0) > Self.rateWindow }
            }
        }
        guard let row = rowsByID[id] else { return }
        if row.sampleCount > 0 {
            rejectedIDs.remove(id)
            silentTries[id] = nil
        } else if row.status == "rejected" {
            rejectedIDs.insert(id)
        } else if !answered, linkWasUp {
            silentTries[id, default: 0] += 1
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
