// SupportedPIDs.swift (WP1). Mode 01 support bitmaps (0100 / 0120 / 0140 / ...).
import Foundation

public struct SupportedPIDs: Sendable, Equatable, Codable {
    /// Supported mode 01 PID codes.
    private var codes: Set<UInt8>

    public init() {
        codes = []
    }

    /// Merges a 4-byte bitmap returned for `01{base}`; base is 0x00, 0x20, 0x40, ... (multiple of 0x20).
    /// Bit 7 of byte 0 = PID base+1, bit 0 of byte 3 = PID base+0x20. Extra bytes are ignored; fewer than
    /// 4 bytes or a base that is not a multiple of 0x20 is ignored. Merging is a union (multi-ECU safe).
    public mutating func merge(base: UInt8, bitmap: [UInt8]) {
        guard bitmap.count >= 4, base % 0x20 == 0 else { return }
        for i in 0..<32 {
            let byte = bitmap[i / 8]
            let mask = UInt8(0x80) >> UInt8(i % 8)
            guard byte & mask != 0 else { continue }
            let code = Int(base) + i + 1
            if code <= 0xFF { codes.insert(UInt8(code)) }
        }
    }

    /// Marks a single PID as supported (used when a PID answered a direct probe).
    public mutating func insert(_ code: UInt8) {
        codes.insert(code)
    }

    /// Mode 01 support for `code`.
    public func supports(_ code: UInt8) -> Bool {
        codes.contains(code)
    }

    /// True if `01{base}` should be queried: always for 0x00, otherwise when the previous bitmap's
    /// "next range supported" bit (PID == base) is set.
    public func shouldQuery(nextBase base: UInt8) -> Bool {
        guard base % 0x20 == 0 else { return false }
        if base == 0 { return true }
        return codes.contains(base)
    }

    /// All supported codes, ascending (diagnostics display).
    public var allCodes: [UInt8] { codes.sorted() }

    /// True when no bitmap has been merged yet (or every bitmap was empty).
    public var isEmpty: Bool { codes.isEmpty }
}
