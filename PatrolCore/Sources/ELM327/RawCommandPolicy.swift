// RawCommandPolicy.swift (WP2). Allow/deny list for the raw console and custom PIDs.
import Foundation
import PIDDecoding

/// ATZ/ATD/ATWS/ATE/ATL/ATS/ATH/ATSP/ATCAF/ATSH -> requiresReinit (session re-inits after the console closes).
public struct RawCommand: Sendable, Equatable {
    public let text: String
    public let requiresReinit: Bool

    public init(text: String, requiresReinit: Bool) {
        self.text = text
        self.requiresReinit = requiresReinit
    }
}

public enum RawRejection: Error, Sendable, Equatable {
    case writeService(UInt8), forbiddenAT(String), clearUseDedicatedFlow, malformed
}

/// Allowed OBD services: 01,02,03,05,06,07,09,0A,19,1A,21,22,3E. Rejected: 04 (use clear flow), 08,10,11,14,27,2E,2F,
/// 31,34-37,3B,3D and anything else. Rejected AT: ATPP* (EEPROM), ATBRD/ATBRT, ATMA/ATMR/ATMT, ATWM, ATPB.
public enum RawCommandPolicy {
    public static let allowedServices: Set<UInt8> = [0x01, 0x02, 0x03, 0x05, 0x06, 0x07, 0x09, 0x0A, 0x19, 0x1A, 0x21, 0x22, 0x3E]

    static let forbiddenATPrefixes = ["ATPP", "ATBRD", "ATBRT", "ATMA", "ATMR", "ATMT", "ATWM", "ATPB"]
    static let reinitATPrefixes = ["ATZ", "ATWS", "ATE", "ATL", "ATS", "ATH", "ATCAF"]
    static let maxHexDigits = 16

    /// Whitespace removed, uppercased. The normalised text is what gets sent.
    public static func validate(_ cmd: String) -> Result<RawCommand, RawRejection> {
        let text = String(cmd.uppercased().filter { !$0.isWhitespace })
        guard !text.isEmpty else { return .failure(.malformed) }

        if text.hasPrefix("AT") {
            guard text.count > 2,
                  text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "@") }) else {
                return .failure(.malformed)
            }
            if forbiddenATPrefixes.contains(where: { text.hasPrefix($0) }) {
                return .failure(.forbiddenAT(text))
            }
            let reinit = reinitATPrefixes.contains { text.hasPrefix($0) }
                || (text.hasPrefix("ATD") && !text.hasPrefix("ATDP"))
            return .success(RawCommand(text: text, requiresReinit: reinit))
        }

        guard text.count >= 2, text.count <= maxHexDigits, text.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let mode = UInt8(text.prefix(2), radix: 16) else {
            return .failure(.malformed)
        }
        if mode == 0x04 { return .failure(.clearUseDedicatedFlow) }
        guard allowedServices.contains(mode) else { return .failure(.writeService(mode)) }
        return .success(RawCommand(text: text, requiresReinit: false))
    }
}
