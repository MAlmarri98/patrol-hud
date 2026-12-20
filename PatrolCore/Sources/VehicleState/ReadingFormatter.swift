// ReadingFormatter.swift (WP3). The only way numbers reach the screen.
import Foundation
import PIDDecoding

public enum ReadingFormatter {
    /// The placeholder shown for anything that is not a fresh, real value.
    public static let placeholder = "--"

    /// "--" unless `.fresh`. Locale-independent ("." decimal separator), never "-0".
    public static func string(_ r: Reading, decimals: Int) -> String {
        guard r.status == .fresh, let v = r.value else { return placeholder }
        return number(v, decimals: decimals) ?? placeholder
    }

    /// Fixed-point text for a real value; nil if not finite. `decimals` is clamped to 0...6.
    public static func number(_ v: Double, decimals: Int) -> String? {
        guard v.isFinite else { return nil }
        let d = min(max(decimals, 0), 6)
        let scale = pow(10.0, Double(d))
        var rounded = (v * scale).rounded(.toNearestOrAwayFromZero) / scale
        if !rounded.isFinite { rounded = v }
        if rounded == 0 { rounded = 0 }   // turns -0.0 into 0.0
        return String(format: "%.\(d)f", rounded)
    }
}
