// ConsultProbe.swift. Pure logic for the read-only "Nissan Consult II probe": script, safety filter, reply
// classification and log formatting. Nothing here talks to hardware.
import Foundation

public enum ProbeRejection: Error, Sendable, Equatable {
    case malformed
    case forbiddenAT(String)
    case forbiddenService(UInt8)
    case forbiddenSubFunction(UInt8)
}

/// Probe-only safety filter. Allowed hex requests: services 01, 03, 09, 1A, 21, 22, 3E, StartCommunication 81 and
/// 10 with sub-function 81/C0/85. Allowed AT commands: ATZ, ATE0, ATL0, ATS1, ATH1, ATAL, ATST, ATSP, ATFI, ATSH,
/// ATIIA (2 hex digits), ATPC, ATDPN, ATI.
public enum ProbeSafety {
    public static let allowedReadServices: Set<UInt8> = [0x01, 0x03, 0x09, 0x1A, 0x21, 0x22, 0x3E]
    public static let allowedDiagSubFunctions: Set<UInt8> = [0x81, 0xC0, 0x85]
    static let maxHexDigits = 16

    /// Whitespace removed, uppercased. The normalised text is what gets sent.
    public static func validate(_ cmd: String) -> Result<String, ProbeRejection> {
        let text = String(cmd.uppercased().filter { !$0.isWhitespace })
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return .failure(.malformed)
        }
        if text.hasPrefix("AT") {
            let rest = String(text.dropFirst(2))
            switch rest {
            case "Z", "E0", "L0", "S1", "H1", "AL", "FI", "DPN", "I", "PC":
                return .success(text)
            default:
                break
            }
            let prefixes: [(String, (Int) -> Bool)] = [("ST", { (1...2).contains($0) }), ("SP", { $0 == 1 }),
                                                       ("SH", { $0 == 6 }), ("IIA", { $0 == 2 })]
            for (prefix, lengthOK) in prefixes where rest.hasPrefix(prefix) {
                let arg = String(rest.dropFirst(prefix.count))
                return lengthOK(arg.count) && isHex(arg) ? .success(text) : .failure(.malformed)
            }
            return .failure(.forbiddenAT(text))
        }

        guard text.count >= 2, text.count <= maxHexDigits, text.count % 2 == 0, isHex(text),
              let service = UInt8(text.prefix(2), radix: 16) else {
            return .failure(.malformed)
        }
        if service == 0x81 {
            return text.count == 2 ? .success(text) : .failure(.malformed)
        }
        if service == 0x10 {
            guard text.count == 4, let sub = UInt8(text.suffix(2), radix: 16) else { return .failure(.malformed) }
            return allowedDiagSubFunctions.contains(sub) ? .success(text) : .failure(.forbiddenSubFunction(sub))
        }
        guard allowedReadServices.contains(service) else { return .failure(.forbiddenService(service)) }
        return .success(text)
    }

    static func isHex(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isASCII && $0.isHexDigit }
    }
}

public struct ProbeStep: Sendable, Equatable {
    public let command: String
    /// True for diagnostic requests (hex), false for AT/setup commands.
    public let isRequest: Bool
    public let timeout: Double

    /// A positive reply to a Consult-type request (1A, 21, 22, 3E) ends the probe.
    public var isConsultRequest: Bool {
        let t = command.filter { !$0.isWhitespace }
        guard isRequest, let s = UInt8(t.prefix(2), radix: 16) else { return false }
        return [0x1A, 0x21, 0x22, 0x3E].contains(s)
    }
}

public struct ProbeBlock: Sendable, Equatable {
    public let title: String
    public let steps: [ProbeStep]
    /// Step 3 rule: stop the block after 2 consecutive NO DATA.
    public let stopOnNoData: Bool
}

/// Probe 2: ISO 9141-2 (ATSP3) only. Short, ordered, stops at the first positive Consult reply.
public enum ProbeScript {
    public static let initCommands = ["ATZ", "ATE0", "ATL0", "ATS1", "ATH1", "ATAL", "ATSTFF", "ATSP3"]
    public static let baseline = ["0100", "ATDPN", "0900", "0902", "03"]
    public static let defaultHeaderRequests = ["1A 80", "1A 81", "21 01", "21 02", "21 03", "21 10", "21 11",
                                               "21 12", "21 20", "21 01", "22 12 01", "3E 01"]
    public static let targets = ["10", "12", "01", "11"]
    public static let headerForms = ["68", "C1"]
    public static let targetRequests = ["1A 80", "21 01", "21 02", "21 10", "22 12 01", "3E 01"]
    public static let iiaAddresses = ["10", "12", "01"]
    public static let iiaRequests = ["0100", "1A 80", "21 01", "21 10", "22 12 01"]
    public static let restoreIIA = "ATIIA33"
    public static let normalTimeout: Double = 3
    public static let reinitTimeout: Double = 8

    /// "ATSH 68 10 F1" style header (spaces are removed by the safety filter).
    public static func headerCommand(form: String, target: String) -> String { "ATSH \(form) \(target) F1" }

    private static func setup(_ c: String, _ t: Double = normalTimeout) -> ProbeStep {
        ProbeStep(command: c, isRequest: false, timeout: t)
    }

    private static func request(_ c: String, _ t: Double = normalTimeout) -> ProbeStep {
        ProbeStep(command: c, isRequest: true, timeout: t)
    }

    public static func blocks() -> [ProbeBlock] {
        var out: [ProbeBlock] = []
        out.append(ProbeBlock(title: "Init", steps: initCommands.map { setup($0, $0 == "ATZ" ? 5 : 3) },
                              stopOnNoData: false))
        var base: [ProbeStep] = []
        for (i, c) in baseline.enumerated() {
            base.append(c.hasPrefix("AT") ? setup(c) : request(c, i == 0 ? reinitTimeout : normalTimeout))
        }
        out.append(ProbeBlock(title: "Baseline", steps: base, stopOnNoData: false))
        out.append(ProbeBlock(title: "Default header 68 6A F1", steps: defaultHeaderRequests.map { request($0) },
                              stopOnNoData: false))
        for t in targets {
            for f in headerForms {
                let steps = [setup(headerCommand(form: f, target: t))] + targetRequests.map { request($0) }
                out.append(ProbeBlock(title: "Header \(f) \(t) F1", steps: steps, stopOnNoData: true))
            }
        }
        for a in iiaAddresses {
            var steps = [setup("ATIIA \(a)"), setup("ATPC", reinitTimeout)]
            for (i, r) in iiaRequests.enumerated() { steps.append(request(r, i == 0 ? reinitTimeout : normalTimeout)) }
            out.append(ProbeBlock(title: "5-baud init address \(a)", steps: steps, stopOnNoData: false))
        }
        out.append(ProbeBlock(title: "Restore", steps: [setup(restoreIIA)], stopOnNoData: false))
        return out
    }

    /// Planned number of steps (the "N of M" counter).
    public static var totalSteps: Int { blocks().reduce(0) { $0 + $1.steps.count } }

    /// Every command of the full plan, in order (an upper bound; the runner stops early).
    public static func fullSequence() -> [String] {
        blocks().flatMap { $0.steps.map(\.command) }
    }
}

/// Per-block skip rules: 2 consecutive "BUS INIT: ...ERROR" skips the block; 2 consecutive NO DATA (or timeouts)
/// stop it when `stopOnNoData` is set.
public struct ProbeBlockTracker: Sendable {
    public let stopOnNoData: Bool
    private var busErrors = 0
    private var noData = 0

    public init(stopOnNoData: Bool) { self.stopOnNoData = stopOnNoData }

    /// Records a reply (nil = timeout). Returns true when the rest of the block should be skipped.
    public mutating func record(raw: String?) -> Bool {
        let upper = (raw ?? "").uppercased()
        if upper.contains("BUS INIT") && upper.contains("ERROR") { busErrors += 1 } else { busErrors = 0 }
        if raw == nil || upper.contains("NO DATA") { noData += 1 } else { noData = 0 }
        return busErrors >= 2 || (stopOnNoData && noData >= 2)
    }
}

public enum ProbeReplyKind: Sendable, Equatable {
    case positive
    case negative(code: UInt8)
    case noReply
    case other
}

public enum ProbeReply {
    static let noReplyMarkers = ["NO DATA", "BUS INIT: ERROR", "BUS INIT:ERROR", "UNABLE TO CONNECT", "CAN ERROR",
                                 "BUS ERROR", "DATA ERROR", "FB ERROR", "TIMEOUT"]

    /// Hex bytes of a line made only of 2-digit hex tokens; nil otherwise.
    public static func bytes(ofLine line: String) -> [UInt8]? {
        let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard !tokens.isEmpty else { return nil }
        var out: [UInt8] = []
        for t in tokens {
            guard t.count == 2, let b = UInt8(t, radix: 16) else { return nil }
            out.append(b)
        }
        return out
    }

    /// `request` is hex text (spaces allowed). Positive means the first data byte is request service + 0x40.
    public static func classify(request: String, raw: String) -> ProbeReplyKind {
        let req = request.uppercased().filter { !$0.isWhitespace }
        guard req.count >= 2, let service = UInt8(req.prefix(2), radix: 16) else { return .other }
        let expected = service &+ 0x40
        var negative: UInt8?
        for sub in raw.uppercased().split(whereSeparator: \.isNewline) {
            guard let b = bytes(ofLine: String(sub)), !b.isEmpty else { continue }
            var candidates: [Int] = []
            if b[0] >= 0x80 {
                candidates.append((b[0] & 0x3F) == 0 ? 4 : 3)
            } else if b[0] == 0x48 || b[0] == 0x68 {
                candidates.append(3)  // ISO 9141-2: 3 header bytes then data
            }
            candidates.append(0)
            for o in candidates where o < b.count {
                if b[o] == expected { return .positive }
                if b[o] == 0x7F, o + 1 < b.count, b[o + 1] == service {
                    negative = o + 2 < b.count ? b[o + 2] : 0
                }
            }
        }
        if let n = negative { return .negative(code: n) }
        let upper = raw.uppercased()
        let trimmed = upper.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .noReply }
        if noReplyMarkers.contains(where: { upper.contains($0) }) { return .noReply }
        if upper.split(whereSeparator: \.isNewline).contains(where: { $0.trimmingCharacters(in: .whitespaces) == "?" }) {
            return .noReply
        }
        return .other
    }

    /// Reply to an AT/other command that means "skip quickly".
    public static func isFailureText(_ raw: String) -> Bool {
        let upper = raw.uppercased()
        if noReplyMarkers.contains(where: { upper.contains($0) }) { return true }
        return upper.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces) == "?" }
    }
}

public struct ProbeLogEntry: Sendable, Equatable {
    public enum Kind: String, Sendable { case tx, rx, note }
    public let kind: Kind
    /// Seconds since the probe started.
    public let offset: Double
    public let text: String

    public init(kind: Kind, offset: Double, text: String) {
        self.kind = kind
        self.offset = offset
        self.text = text
    }
}

public enum ProbeLogFormatter {
    public static func line(_ e: ProbeLogEntry) -> String {
        let t = String(format: "%8.3f", e.offset)
        let marker: String
        switch e.kind { case .tx: marker = ">"; case .rx: marker = "<"; case .note: marker = "#" }
        return "[+\(t)s] \(marker) \(e.text)"
    }

    public static func format(entries: [ProbeLogEntry], startedAt: Date, totalSeconds: Double, outcome: String) -> String {
        var lines = ["Nissan Consult II probe (read-only)",
                     "Started: \(ISO8601DateFormatter().string(from: startedAt))",
                     "Outcome: \(outcome)",
                     String(format: "Total time: %.1f s", totalSeconds),
                     ""]
        lines.append(contentsOf: entries.map(line))
        return lines.joined(separator: "\n")
    }
}
