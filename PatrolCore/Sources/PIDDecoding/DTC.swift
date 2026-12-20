// DTC.swift (WP1). Diagnostic trouble codes from modes 03 / 07.
import Foundation

public struct DTC: Hashable, Sendable, Codable {
    /// e.g. "P0123".
    public let code: String
    public let kind: Kind

    public enum Kind: Sendable, Codable {
        case stored   // mode 03
        case pending  // mode 07
    }

    public init(code: String, kind: Kind) {
        self.code = code
        self.kind = kind
    }

    /// Decodes two bytes (P/C/B/U letter from the top 2 bits). 0x0000 -> nil.
    /// Layout (SAE J2012): bits 15-14 letter, 13-12 first digit (0-3), 11-8, 7-4, 3-0 hex digits.
    public static func decode(_ hi: UInt8, _ lo: UInt8, kind: Kind) -> DTC? {
        if hi == 0 && lo == 0 { return nil }
        let letters: [Character] = ["P", "C", "B", "U"]
        let letter = letters[Int(hi >> 6)]
        let first = Int((hi >> 4) & 0x03)
        let hexDigits: [Character] = Array("0123456789ABCDEF")
        let second = hexDigits[Int(hi & 0x0F)]
        let code = "\(letter)\(first)\(second)" + hexByte(lo)
        return DTC(code: code, kind: kind)
    }

    /// Decodes one mode 03 / 07 response payload (echo byte 0x43 / 0x47 included, as delivered by the
    /// ELM327 parser). CAN payloads carry a count byte after the echo (`43 02 01 23 04 56`); K-line / J1850
    /// payloads do not and are padded with `00 00` (`43 01 23 04 56 00 00`). The two are told apart by
    /// parity: CAN = echo + count + 2n bytes (odd remainder), non-CAN = echo + 2n bytes.
    /// Zero pairs are skipped; duplicates are removed, order kept.
    public static func decodeResponse(_ payload: [UInt8], kind: Kind) -> [DTC] {
        guard payload.count >= 2 else { return [] }
        var body = Array(payload.dropFirst())
        if body.count % 2 == 1 {
            let count = Int(body[0])
            body.removeFirst()
            if count * 2 < body.count { body = Array(body.prefix(count * 2)) }
        }
        var result: [DTC] = []
        var index = 0
        while index + 1 < body.count {
            if let dtc = decode(body[index], body[index + 1], kind: kind), !result.contains(dtc) {
                result.append(dtc)
            }
            index += 2
        }
        return result
    }

    /// Decodes several payloads (one per ECU line) and removes duplicates across them.
    public static func decodeResponses(_ payloads: [[UInt8]], kind: Kind) -> [DTC] {
        var result: [DTC] = []
        for p in payloads {
            for d in decodeResponse(p, kind: kind) where !result.contains(d) {
                result.append(d)
            }
        }
        return result
    }
}
