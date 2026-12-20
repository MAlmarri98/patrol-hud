// ConsultProbe.swift. Pure logic for the read-only "Nissan Consult II probe": script, safety filter, reply
// classification and log formatting. Nothing here talks to hardware.
import Foundation

public enum ProbeRejection: Error, Sendable, Equatable {
    case malformed
    case forbiddenAT(String)
    case forbiddenService(UInt8)
    case forbiddenSubFunction(UInt8)
}

/// Probe-only safety filter. Allowed hex requests: StartCommunication 81, 10 with sub-function 81/C0/85, and
/// services 1A, 21, 22, 3E. Allowed AT commands: ATZ, ATE0, ATL0, ATS1, ATH1, ATAL, ATST, ATSP, ATFI, ATSH, ATDPN, ATI.
public enum ProbeSafety {
    public static let allowedReadServices: Set<UInt8> = [0x1A, 0x21, 0x22, 0x3E]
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
            case "Z", "E0", "L0", "S1", "H1", "AL", "FI", "DPN", "I":
                return .success(text)
            default:
                break
            }
            if rest.hasPrefix("ST") {
                let arg = String(rest.dropFirst(2))
                if (1...2).contains(arg.count), isHex(arg) { return .success(text) }
            } else if rest.hasPrefix("SP") {
                let arg = String(rest.dropFirst(2))
                if arg.count == 1, isHex(arg) { return .success(text) }
            } else if rest.hasPrefix("SH") {
                let arg = String(rest.dropFirst(2))
                if arg.count == 6, isHex(arg) { return .success(text) }
            } else {
                return .failure(.forbiddenAT(text))
            }
            return .failure(rest.hasPrefix("ST") || rest.hasPrefix("SP") || rest.hasPrefix("SH")
                            ? .malformed : .forbiddenAT(text))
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

public enum ProbeScript {
    public static let initCommands = ["ATZ", "ATE0", "ATL0", "ATS1", "ATH1", "ATAL", "ATSTFF"]
    public static let protocols = [5, 4]
    public static let addresses = ["10", "11", "12", "15", "01", "18", "1A", "28"]
    public static let headerForms = ["81", "C1"]
    public static let fastInit = "ATFI"
    public static let requests = ["81", "10 81", "10 C0", "1A 80", "1A 81", "21 01", "21 02", "21 03", "21 10",
                                  "21 11", "21 12", "21 20", "22 12 01", "22 12 02", "22 12 03", "3E 01"]

    public static func protocolCommand(_ p: Int) -> String { "ATSP\(p)" }

    /// "ATSH 81 10 F1" style header (spaces are removed by the safety filter).
    public static func headerCommand(form: String, address: String) -> String { "ATSH \(form) \(address) F1" }

    /// Worst-case full command list (every form tried); the runner stops early, so this is an upper bound.
    public static func fullSequence() -> [String] {
        var out = initCommands
        for p in protocols {
            out.append(protocolCommand(p))
            for a in addresses {
                for f in headerForms {
                    out.append(headerCommand(form: f, address: a))
                    if p == 5 { out.append(fastInit) }
                    out.append(contentsOf: requests)
                }
            }
        }
        return out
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
