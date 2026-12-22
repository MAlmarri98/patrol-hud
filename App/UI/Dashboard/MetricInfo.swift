// MetricInfo.swift (WP5). Display metadata for a MetricKey: label, unit, decimals, gauge range, bands.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct MetricInfo {
    var key: MetricKey
    var label: String
    var name: String
    var unit: String
    var decimals: Int
    /// Range mapped to the arc (0...1).
    var range: ClosedRange<Double>
    /// Bipolar origin value (fuel trims, timing). nil = fills from the start.
    var zero: Double?
    var bands: [ArcBand]
    var supportsCode: UInt8?

    /// Label for the narrow sideways gauges.
    var compactLabel: String {
        guard case .custom(let id) = key, let x = ConsultIIMetrics.extra(for: id) else { return label }
        return x.compactLabel
    }

    func fraction(_ v: Double) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0, v.isFinite else { return 0 }
        return min(max((v - range.lowerBound) / span, 0), 1)
    }

    var zeroFraction: Double? { zero.map { fraction($0) } }

    func text(_ r: Reading) -> String { ReadingFormatter.string(r, decimals: decimals) }

    /// Spoken value for VoiceOver.
    func spoken(_ r: Reading) -> String {
        let t = text(r)
        return t == ReadingFormatter.placeholder ? "No data" : "\(t) \(unit)"
    }

    static func info(for key: MetricKey, settings: AppSettings) -> MetricInfo {
        let bands: [ArcBand] = []
        switch key {
        case .custom(let id):
            if let x = ConsultIIMetrics.extra(for: id) {
                // Ranges that cross zero (fuel trims) get a centre mark.
                let zero: Double? = x.range.lowerBound < 0 ? 0 : nil
                return MetricInfo(key: key, label: x.name, name: x.name, unit: x.unit, decimals: x.decimals,
                                  range: x.range, zero: zero, bands: bands, supportsCode: nil)
            }
            if let c = settings.session.customPIDs.first(where: { $0.id == id }) {
                let decimals = (c.range.upperBound - c.range.lowerBound) > 50 ? 0 : 1
                return MetricInfo(key: key, label: c.name, name: c.name, unit: c.unit, decimals: decimals,
                                  range: c.range, zero: nil, bands: bands, supportsCode: nil)
            }
            return MetricInfo(key: key, label: "Custom", name: "Custom PID (removed)", unit: "", decimals: 1,
                              range: 0...1, zero: nil, bands: [], supportsCode: nil)
        case .standard(let id):
            let spec = StandardPIDs.spec(id)
            var range: ClosedRange<Double>
            var zero: Double?
            var label: String
            switch id {
            case .rpm: range = 0...settings.engine.gaugeMaxRPM; label = "RPM"
            case .coolant: range = 40...130; label = "Coolant"
            case .speed: range = 0...220; label = "Speed"
            case .voltage: range = 9...16; label = "Volts"
            case .load: range = 0...100; label = "Load"
            case .throttle: range = 0...100; label = "Throttle"
            case .intakeTemp: range = -20...80; label = "IAT"
            case .maf: range = 0...300; label = "MAF"
            case .timing: range = -10...50; zero = 0; label = "Timing"
            case .stft1: range = -25...25; zero = 0; label = "STFT"
            case .ltft1: range = -25...25; zero = 0; label = "LTFT"
            case .oilTemp: range = 40...160; label = "Oil"
            case .boost: range = -1...2; zero = 0; label = "Boost"
            case .baro: range = 80...110; label = "Baro"
            }
            return MetricInfo(key: key, label: label, name: spec.name, unit: spec.unit, decimals: spec.decimals,
                              range: range, zero: zero, bands: bands, supportsCode: spec.pid.code)
        }
    }

    /// Bands in 0...1 for this metric's own range.
    func bandsResolved(rules: [ThresholdRule]) -> [ArcBand] {
        guard let rule = rules.first(where: { $0.metric == key }) else { return [] }
        var out: [ArcBand] = []
        if let w = rule.warnAbove {
            let end = rule.critAbove ?? range.upperBound
            out.append(ArcBand(from: fraction(w), to: fraction(end), severity: .warning))
        }
        if let c = rule.critAbove { out.append(ArcBand(from: fraction(c), to: 1, severity: .critical)) }
        if let w = rule.warnBelow {
            let start = rule.critBelow ?? range.lowerBound
            out.append(ArcBand(from: fraction(start), to: fraction(w), severity: .warning))
        }
        if let c = rule.critBelow { out.append(ArcBand(from: 0, to: fraction(c), severity: .critical)) }
        return out.filter { $0.to > $0.from }
    }

    /// Warn / crit thresholds that fall inside the range, as notches for the linear scale.
    func thresholdMarks(rules: [ThresholdRule]) -> [ScaleMark] {
        guard let rule = rules.first(where: { $0.metric == key }) else { return [] }
        let limits: [(Double?, HUDSeverity)] = [(rule.warnBelow, .warning), (rule.warnAbove, .warning),
                                                (rule.critBelow, .critical), (rule.critAbove, .critical)]
        return limits.compactMap { limit, severity in
            guard let limit, limit > range.lowerBound, limit < range.upperBound else { return nil }
            return ScaleMark(position: fraction(limit), severity: severity)
        }
    }
}

/// Threshold position (0...1) on a linear scale.
struct ScaleMark: Equatable, Sendable {
    var position: Double
    var severity: HUDSeverity
}

extension AlertLevel {
    var hudSeverity: HUDSeverity {
        switch self {
        case .none: .normal
        case .warning: .warning
        case .critical: .critical
        }
    }
}

extension VehicleSnapshot {
    /// Highest alert level raised for `key`.
    func level(for key: MetricKey) -> AlertLevel {
        alerts.filter { $0.metric == key }.map(\.level).max() ?? .none
    }
}
