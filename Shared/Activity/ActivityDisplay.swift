// ActivityDisplay.swift (WP7). Pure mapping and text helpers for the Live Activity and the widget.
// It has no UI imports, so AppTests can test it.
import Foundation
import PIDDecoding
import VehicleState

enum ActivityDisplay {
    // Gauge ranges (DESIGN gauge table).
    static let coolantRange: ClosedRange<Double> = 40...130
    static let voltageRange: ClosedRange<Double> = 9...16

    // MARK: Snapshot access

    /// The value only when the reading is `.fresh`. Stale, unsupported and missing readings give nil and show as "--".
    static func freshValue(_ s: VehicleSnapshot, _ id: MetricID) -> Double? {
        let r = s.reading(.standard(id))
        return r.status == .fresh ? r.value : nil
    }

    /// The highest alert level, from snapshot.maxAlert and the alert list together.
    static func maxLevel(_ s: VehicleSnapshot) -> AlertLevel {
        max(s.maxAlert, s.alerts.map(\.level).max() ?? .none)
    }

    static func level(for metric: MetricKey, in alerts: [ActiveAlert]) -> AlertLevel {
        alerts.filter { $0.metric == metric }.map(\.level).max() ?? .none
    }

    /// The highest-level alert. Ties go to the oldest one.
    static func topAlert(_ alerts: [ActiveAlert]) -> ActiveAlert? {
        alerts.max { a, b in a.level != b.level ? a.level < b.level : a.since > b.since }
    }

    // MARK: Text

    static func coolantText(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "--" }
        return String(format: "%.0f", v)
    }

    static func voltageText(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "--" }
        return String(format: "%.1f", v)
    }

    /// Engine chip text: "RUN", "IDLE", "OFF", "OFFLINE" or "--".
    static func engineText(engine: EngineStatus, rpmBand: RPMBand?, connection: ConnectionStatus) -> String {
        switch connection {
        case .disconnected, .connecting:
            return "OFFLINE"
        case .demo, .connected, .polling:
            switch engine {
            case .running: return rpmBand == .idle ? "IDLE" : "RUN"
            case .off: return "OFF"
            case .unknown: return "--"
            }
        }
    }

    /// "DEMO" while the simulator is running, so the Lock Screen never passes off demo data as real.
    static func connectionTag(_ c: ConnectionStatus) -> String? {
        c == .demo ? "DEMO" : nil
    }

    /// Short text for one alert, e.g. "Coolant high 113 °C" or "Voltage low 12.4 V".
    static func alertText(_ a: ActiveAlert) -> String {
        switch a.metric {
        case .standard(.coolant):
            return "Coolant high \(coolantText(a.value)) °C"
        case .standard(.voltage):
            // Voltage rules have both a high and a low limit. 14 V is between them, so it is safe for choosing the word.
            return a.value < 14 ? "Voltage low \(voltageText(a.value)) V"
                                : "Voltage high \(voltageText(a.value)) V"
        case .standard(let id):
            return "\(id.rawValue.capitalized) alert"
        case .custom:
            return "Custom PID alert"
        }
    }

    // MARK: Gauge fractions

    /// Clamped to 0...1. nil means no value, so the arc is drawn unlit.
    static func fraction(_ v: Double?, in range: ClosedRange<Double>) -> Double? {
        guard let v, v.isFinite else { return nil }
        let f = (v - range.lowerBound) / (range.upperBound - range.lowerBound)
        return min(max(f, 0), 1)
    }

    static func coolantFraction(_ v: Double?) -> Double? { fraction(v, in: coolantRange) }
    static func voltageFraction(_ v: Double?) -> Double? { fraction(v, in: voltageRange) }

    // MARK: Time

    /// An absolute time, e.g. "12:41". If the date is not today: "18 Dec 12:41". Uses the device locale.
    static func timeText(_ d: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(d, inSameDayAs: now) {
            return d.formatted(date: .omitted, time: .shortened)
        }
        return d.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}

// MARK: - Live Activity mapping

extension PatrolActivityAttributes.ContentState {
    /// Maps a snapshot to Live Activity content. Values come only from fresh readings.
    static func make(from s: VehicleSnapshot, profile: EngineProfile) -> Self {
        let top = ActivityDisplay.topAlert(s.alerts)
        let rpm = ActivityDisplay.freshValue(s, .rpm)
        return Self(
            coolant: ActivityDisplay.freshValue(s, .coolant),
            voltage: ActivityDisplay.freshValue(s, .voltage),
            rpmBand: RPMBand.classify(rpm, profile: profile),
            engine: s.engine,
            alertLevel: ActivityDisplay.maxLevel(s),
            alertText: top.map(ActivityDisplay.alertText),
            connection: s.connection,
            updated: s.updated,
            coolantLevel: ActivityDisplay.level(for: .standard(.coolant), in: s.alerts),
            voltageLevel: ActivityDisplay.level(for: .standard(.voltage), in: s.alerts))
    }

    /// True when the change should bypass the throttle: a change in what is shown (state, alert, a value
    /// appearing or turning "--"). Ordinary changes in a value go through ChangeThrottle.
    static func isStructuralChange(from old: Self?, to new: Self) -> Bool {
        guard let old else { return true }
        return old.engine != new.engine
            || old.connection != new.connection
            || old.rpmBand != new.rpmBand
            || old.alertLevel != new.alertLevel
            || old.coolantLevel != new.coolantLevel
            || old.voltageLevel != new.voltageLevel
            || (old.coolant == nil) != (new.coolant == nil)
            || (old.voltage == nil) != (new.voltage == nil)
    }
}
