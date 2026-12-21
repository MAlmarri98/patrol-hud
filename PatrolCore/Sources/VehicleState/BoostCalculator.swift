// BoostCalculator.swift. Pure derivation of boost from standard PIDs 010B (MAP) and 0133 (barometric).
import Foundation
import PIDDecoding

public enum BoostCalculator {
    /// Standard sea-level pressure in kPa, used when the vehicle does not report 0133.
    public static let baselineBaroKPa: Double = 101.3

    /// Boost in bar = (MAP - baro) / 100. Negative values (vacuum) are kept. When `baroKPa` is nil or not
    /// finite, the 101.3 kPa baseline is used. Returns nil if `mapKPa` is not finite.
    public static func boostBar(mapKPa: Double, baroKPa: Double?) -> Double? {
        guard mapKPa.isFinite else { return nil }
        let baro: Double
        if let b = baroKPa, b.isFinite, b > 0 { baro = b } else { baro = baselineBaroKPa }
        return (mapKPa - baro) / 100
    }

    /// True when the boost value relies on the baseline: the barometric PID was never read.
    public static func isEstimated(baro: Reading) -> Bool {
        baro.date == nil
    }

    /// Dashboard label for the boost metric.
    public static func label(baro: Reading) -> String {
        isEstimated(baro: baro) ? "Boost (est.)" : "Boost"
    }
}
