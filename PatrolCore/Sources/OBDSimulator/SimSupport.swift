// SimSupport.swift (WP4). Deterministic RNG, hex helpers and demo data for the simulator.
import Foundation

/// Fixed demo trouble codes. Mode 03 returns `stored`, mode 07 returns `pending`, mode 04 clears both.
/// Three stored codes make the CAN mode 03 reply a multi-frame (ISO-TP) response on purpose.
public enum SimDemoData {
    public static let storedDTCs: [String] = ["P0128", "P0420", "P0455"]
    public static let pendingDTCs: [String] = ["P0171"]
}

/// SplitMix64: tiny, fast, deterministic for a given seed (used for chunk splitting).
struct SplitMix64: Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform-ish value in `range` (modulo bias is irrelevant here).
    mutating func next(in range: ClosedRange<Int>) -> Int {
        let width = UInt64(range.upperBound - range.lowerBound) + 1
        return range.lowerBound + Int(next() % width)
    }
}

enum SimHex {
    private static let digits: [Character] = Array("0123456789ABCDEF")

    /// Two uppercase hex digits.
    static func byte(_ b: UInt8) -> String {
        String([digits[Int(b >> 4)], digits[Int(b & 0x0F)]])
    }

    /// One uppercase hex digit (low nibble of `n`).
    static func digit(_ n: Int) -> String {
        String(digits[n & 0x0F])
    }

    /// Three uppercase hex digits (ISO-TP length line, e.g. "008").
    static func three(_ n: Int) -> String {
        digit(n >> 8) + digit(n >> 4) + digit(n)
    }

    /// Parses an even-length hex string (no separators). Invalid pairs are skipped.
    static func parse(_ hex: String) -> [UInt8] {
        let chars = Array(hex)
        var out: [UInt8] = []
        var i = 0
        while i + 1 < chars.count {
            if let hi = chars[i].hexDigitValue, let lo = chars[i + 1].hexDigitValue {
                out.append(UInt8(hi << 4 | lo))
            }
            i += 2
        }
        return out
    }
}
