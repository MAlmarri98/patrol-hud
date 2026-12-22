// WidgetSourceInfo.swift (PLAN 11). Names, units, ranges and symbols for everything a widget can show.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct WidgetSourceInfo {
    var source: WidgetSource
    var label: String
    var name: String
    var unit: String
    var decimals: Int
    /// Nil = no known range, so bar and gauge are not offered.
    var range: ClosedRange<Double>?
    var zero: Double?
    var symbol: String
    var isApproximate = false
    /// Set for vehicle values: gives threshold bands and marks.
    var metric: MetricInfo?

    func fraction(_ v: Double) -> Double? {
        guard let range, v.isFinite else { return nil }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return nil }
        return min(max((v - range.lowerBound) / span, 0), 1)
    }

    var zeroFraction: Double? { zero.flatMap { fraction($0) } }

    func number(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(decimals)).grouping(.never)) }

    /// Digits only; the direction of roll and pitch goes in the unit.
    func text(_ r: Reading) -> String {
        guard r.status == .fresh, let v = r.value, v.isFinite else { return ReadingFormatter.placeholder }
        switch source {
        case .trip(.duration):
            let minutes = max(Int(v / 60), 0)
            return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        case .phone(.roll), .phone(.pitch):
            return number(abs(v))
        case .phone(.heading):
            let whole = Int(v.rounded()) % 360
            return String(whole < 0 ? whole + 360 : whole)
        default:
            return ReadingFormatter.string(r, decimals: decimals)
        }
    }

    /// Unit next to the digits, with the direction word where the sign carries meaning.
    func unitText(_ r: Reading, override: String?) -> String {
        guard r.status == .fresh, let v = r.value, v.isFinite else { return override ?? unit }
        switch source {
        case .phone(.roll): return abs(v) < 0.5 ? unit : (v > 0 ? "° right" : "° left")
        case .phone(.pitch): return abs(v) < 0.5 ? unit : (v > 0 ? "° up" : "° down")
        case .phone(.heading): return "° " + OffRoadHeading.cardinal(v)
        default: return override ?? unit
        }
    }

    static func info(for source: WidgetSource, settings: AppSettings) -> WidgetSourceInfo {
        func make(_ label: String, _ name: String, _ unit: String, _ decimals: Int, _ symbol: String,
                  range: ClosedRange<Double>? = nil, zero: Double? = nil, approx: Bool = false) -> WidgetSourceInfo {
            WidgetSourceInfo(source: source, label: label, name: name, unit: unit, decimals: decimals,
                             range: range, zero: zero, symbol: symbol, isApproximate: approx, metric: nil)
        }
        switch source {
        case .metric(let key):
            let m = MetricInfo.info(for: key, settings: settings)
            let approx = key == ConsultIIMetrics.fuelEconomy.key || key == ConsultIIMetrics.horsepower.key
            return WidgetSourceInfo(source: source, label: m.label, name: m.name, unit: m.unit, decimals: m.decimals,
                                    range: m.range, zero: m.zero, symbol: symbol(for: key),
                                    isApproximate: approx, metric: m)
        case .fuelRate:
            return make("Fuel now", "Fuel flow right now", "L/h", 1, "fuelpump", range: 0...40, approx: true)
        case .trip(.distance): return make("Trip distance", "Trip distance", "km", 1, "road.lanes")
        case .trip(.duration): return make("Trip time", "Trip time", "h:min", 0, "clock")
        case .trip(.fuelUsed): return make("Trip fuel", "Trip fuel used", "L", 1, "fuelpump")
        case .trip(.average): return make("Trip average", "Trip average fuel use", "L/100 km", 1, "fuelpump")
        case .phone(.speed): return make("GPS speed", "GPS speed", "km/h", 0, "location", range: 0...220)
        case .phone(.altitude): return make("Altitude", "Altitude", "m", 0, "mountain.2", approx: true)
        case .phone(.heading): return make("Heading", "Compass heading", "°", 0, "safari")
        case .phone(.roll):
            return make("Roll", "Side tilt (roll)", "°", 0, "rotate.right", range: -45...45, zero: 0)
        case .phone(.pitch):
            return make("Pitch", "Nose tilt (pitch)", "°", 0, "arrow.up.and.down", range: -45...45, zero: 0)
        case .unknown:
            return make("Unknown data", "Unknown data", "", 0, "questionmark.circle")
        }
    }

    private static func symbol(for key: MetricKey) -> String {
        switch key {
        case .custom: "waveform.path.ecg"
        case .standard(let id):
            switch id {
            case .rpm, .boost: "gauge.with.dots.needle.67percent"
            case .coolant: "thermometer.medium"
            case .speed: "speedometer"
            case .voltage: "minus.plus.batteryblock"
            case .load: "engine.combustion"
            case .throttle: "pedal.accelerator"
            case .intakeTemp, .maf: "wind"
            case .timing: "timer"
            case .stft1, .ltft1: "fuelpump"
            case .oilTemp: "oilcan"
            case .baro: "barometer"
            }
        }
    }
}

extension WidgetStyle {
    var title: String {
        switch self {
        case .number: "Number"
        case .bar: "Bar"
        case .gauge: "Round gauge"
        case .graph: "Graph"
        }
    }

    var symbol: String {
        switch self {
        case .number: "number"
        case .bar: "chart.bar.xaxis"
        case .gauge: "gauge.with.dots.needle.67percent"
        case .graph: "chart.xyaxis.line"
        }
    }
}

extension WidgetGroup {
    var title: String {
        switch self {
        case .driving: "Driving"
        case .engine: "Engine"
        case .fuel: "Fuel"
        case .air: "Air and boost"
        case .temperatures: "Temperatures"
        case .electrical: "Electrical"
        case .phone: "Phone sensors"
        case .custom: "Custom values"
        }
    }
}

extension GraphSpan {
    var title: String { "\(rawValue) min" }
}

/// One moment of one source, ready to draw.
struct WidgetSample {
    var info: WidgetSourceInfo
    var reading: Reading
    var unit: String
    var severity: HUDSeverity
    var availability: SourceAvailability

    var text: String { info.text(reading) }
    var isFresh: Bool { reading.status == .fresh && text != ReadingFormatter.placeholder }
    /// Nil unless fresh, so an old value is never drawn as live.
    var fraction: Double? { isFresh ? reading.value.flatMap { info.fraction($0) } : nil }

    var spoken: String {
        if availability == .unavailable { return "Unavailable on this vehicle" }
        guard isFresh else { return "No data" }
        let base = "\(text) \(unit)" + (info.isApproximate ? ", approximate" : "")
        return severity == .normal ? base : base + ", " + severity.spoken
    }

    @MainActor
    static func read(_ source: WidgetSource, model: AppModel) -> WidgetSample {
        let info = WidgetSourceInfo.info(for: source, settings: model.settings)
        if case .trip = source { _ = model.snapshot }
        let live = model.widgetReading(source)
        var severity = HUDSeverity.normal
        if live.reading.status == .fresh, let key = source.metricKey {
            severity = model.snapshot.level(for: key).hudSeverity
        }
        return WidgetSample(info: info, reading: live.reading,
                            unit: info.unitText(live.reading, override: live.unit),
                            severity: severity, availability: model.availability(source))
    }
}
