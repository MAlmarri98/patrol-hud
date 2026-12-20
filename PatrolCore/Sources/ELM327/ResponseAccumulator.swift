// ResponseAccumulator.swift (WP2). Buffers inbound bytes until the '>' prompt.
import Foundation
import PIDDecoding

/// Strips \0; normalises \r / \r\n to line breaks ("\n"). Responses are delivered without the '>' prompt.
public struct ResponseAccumulator: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    /// Returns zero or more complete raw responses (text before each '>').
    public mutating func append(_ bytes: [UInt8]) -> [String] {
        var out: [String] = []
        for byte in bytes {
            if byte == 0 { continue }
            if byte == UInt8(ascii: ">") {
                out.append(Self.normalise(buffer))
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer.append(byte)
            }
        }
        return out
    }

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    /// True when bytes are buffered but no prompt has arrived yet.
    public var hasPartial: Bool { !buffer.isEmpty }

    private static func normalise(_ bytes: [UInt8]) -> String {
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x0D {
                result.append(0x0A)
                if i + 1 < bytes.count, bytes[i + 1] == 0x0A { i += 1 }
            } else {
                result.append(b)
            }
            i += 1
        }
        return String(decoding: result, as: UTF8.self)
    }
}
