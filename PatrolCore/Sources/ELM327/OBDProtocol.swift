// OBDProtocol.swift (WP2). ELM327 protocol numbers (ATSP n / ATDPN).
import Foundation
import PIDDecoding

public enum OBDProtocol: Int, Sendable, Codable, CaseIterable {
    case auto = 0, j1850pwm, j1850vpw, iso9141, kwpSlow, kwpFast, can11_500, can29_500, can11_250, can29_250

    /// Parses ATDPN output: "A6" (auto, found 6) or "6".
    public init?(atdpn: String) {
        var s = atdpn.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.count == 2, s.hasPrefix("A") { s.removeFirst() }
        guard s.count == 1, let n = Int(s, radix: 16), let p = OBDProtocol(rawValue: n) else { return nil }
        self = p
    }

    public var isCAN: Bool { (6...9).contains(rawValue) }

    public var isKLine: Bool { (3...5).contains(rawValue) }

    public var defaultHeader: String? {
        switch self {
        case .auto: nil
        case .j1850pwm: "616AF1"
        case .j1850vpw, .iso9141: "686AF1"
        case .kwpSlow, .kwpFast: "C133F1"
        case .can11_500, .can11_250: "7DF"
        case .can29_500, .can29_250: "18DB33F1"
        }
    }

    /// Timeout for the first `0100` after ATSP n. K-line needs a long init (~12 s).
    public var initTimeout: Duration {
        switch self {
        case .auto: .seconds(10)
        case .iso9141, .kwpSlow, .kwpFast: .seconds(12)
        default: .seconds(5)
        }
    }

    /// Normal request timeout. K-line ~3 s.
    public var requestTimeout: Duration {
        isKLine ? .seconds(3) : .seconds(1)
    }
}
