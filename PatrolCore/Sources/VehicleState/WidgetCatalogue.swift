// WidgetCatalogue.swift. Every value a widget can show, with availability and style suggestions (PLAN 11.5).
import Foundation
import PIDDecoding
import ELM327

public enum WidgetGroup: CaseIterable, Sendable {
    case driving, engine, fuel, air, temperatures, electrical, phone, custom
}

/// `unknown` = not connected yet, so nothing can be said about the vehicle.
public enum SourceAvailability: Sendable {
    case available, unknown, unavailable
}

public struct CatalogueEntry: Sendable, Equatable {
    public var source: WidgetSource
    public var name: String
    public var label: String
    public var unit: String

    public init(source: WidgetSource, name: String, label: String, unit: String) {
        self.source = source
        self.name = name
        self.label = label
        self.unit = unit
    }
}

public enum WidgetCatalogue {
    /// Every value the profile decodes, then fuel rate, trip and phone values.
    public static func sources(profile: VehicleProtocol, customPIDs: [UUID]) -> [WidgetSource] {
        let vehicle: [MetricKey]
        if profile == .nissanConsultII {
            vehicle = ConsultIIMetrics.providedKeys
        } else {
            vehicle = MetricID.allCases.filter { $0 != .baro }.map { .standard($0) }
                + ConsultIIMetrics.derived.map(\.key) + customPIDs.map { .custom($0) }
        }
        return vehicle.map { .metric($0) } + [.fuelRate]
            + TripValue.allCases.map { .trip($0) } + PhoneValue.allCases.map { .phone($0) }
    }

    public static func group(of source: WidgetSource) -> WidgetGroup {
        switch source {
        case .fuelRate: return .fuel
        case .trip(let v): return v == .distance || v == .duration ? .driving : .fuel
        case .phone: return .phone
        case .unknown: return .custom
        case .metric(.standard(let m)):
            switch m {
            case .speed: return .driving
            case .rpm, .load, .throttle, .timing: return .engine
            case .stft1, .ltft1: return .fuel
            case .maf, .boost, .baro: return .air
            case .coolant, .oilTemp, .intakeTemp: return .temperatures
            case .voltage: return .electrical
            }
        case .metric(let key):
            if key == ConsultIIMetrics.horsepower.key { return .engine }
            if ConsultIIMetrics.derived.contains(where: { $0.key == key }) { return .fuel }
            switch ConsultIIMetrics.consultID(for: key) {
            case 0x1204, 0x1221, 0x1222: return .air
            case 0x1124, 0x1126, 0x1147, 0x1148, 0x1206, 0x1207, 0x1208, 0x121B, 0x121C: return .fuel
            case .some: return .engine
            case nil: return .custom
            }
        }
    }

    /// `supported`: keys the connected OBD vehicle answers (ignored for Consult, where `refused` decides).
    public static func availability(_ source: WidgetSource, profile: VehicleProtocol, isConnected: Bool,
                                    supported: Set<MetricKey>, refused: Set<MetricKey>,
                                    customPIDs: [UUID]) -> SourceAvailability {
        switch source {
        case .unknown: return .unavailable
        case .phone, .trip(.distance), .trip(.duration): return .available
        case .metric(let key):
            guard sources(profile: profile, customPIDs: customPIDs).contains(source) else { return .unavailable }
            guard isConnected else { return .unknown }
            if ConsultIIMetrics.derived.contains(where: { $0.key == key }) {
                return fuelAvailability(profile, supported, refused, needsAirflow: key == ConsultIIMetrics.horsepower.key)
            }
            if profile == .nissanConsultII { return refused.contains(key) ? .unavailable : .available }
            if case .custom = key { return .available }
            return supported.contains(key) ? .available : .unavailable
        case .fuelRate, .trip(.fuelUsed), .trip(.average):
            guard isConnected else { return .unknown }
            return fuelAvailability(profile, supported, refused, needsAirflow: false)
        }
    }

    /// HP and fuel come from the airflow; on the Patrol fuel can also come from the injection pulse.
    private static func fuelAvailability(_ profile: VehicleProtocol, _ supported: Set<MetricKey>,
                                         _ refused: Set<MetricKey>, needsAirflow: Bool) -> SourceAvailability {
        let maf = MetricKey.standard(.maf)
        guard profile == .nissanConsultII else { return supported.contains(maf) ? .available : .unavailable }
        guard refused.contains(maf) else { return .available }
        let pulse = ConsultIIMetrics.key(for: 0x1206)
        return needsAirflow || pulse.map(refused.contains) ?? true ? .unavailable : .available
    }

    /// The style, size and graph window a new widget starts with (DESIGN 14.5).
    public static func suggestion(for source: WidgetSource)
        -> (style: WidgetStyle, size: WidgetSize, span: GraphSpan) {
        let graph = (WidgetStyle.graph, WidgetSize.full, GraphSpan.five)
        let gauge = (WidgetStyle.gauge, WidgetSize.half, GraphSpan.five)
        let bar = (WidgetStyle.bar, WidgetSize.half, GraphSpan.five)
        let number = (WidgetStyle.number, WidgetSize.half, GraphSpan.five)
        switch source {
        case .fuelRate: return graph
        case .trip, .phone, .unknown: return number
        case .metric(.standard(let m)):
            switch m {
            case .rpm, .coolant, .oilTemp, .boost: return gauge
            case .speed, .baro: return number
            case .throttle, .load, .voltage, .stft1, .ltft1, .timing, .intakeTemp, .maf: return bar
            }
        case .metric(let key):
            if key == ConsultIIMetrics.fuelEconomy.key || key == ConsultIIMetrics.instFuel.key { return graph }
            if key == ConsultIIMetrics.horsepower.key || key == ConsultIIMetrics.fuelUsed.key { return number }
            // Fuel range and the Consult extras have a fixed range; user PIDs start as a number.
            return ConsultIIMetrics.isConsultKey(key) ? bar : number
        }
    }

    /// Bar and gauge need a range. Heading wraps at 360 and duration only counts up: number only.
    public static func allowedStyles(for source: WidgetSource, hasRange: Bool) -> Set<WidgetStyle> {
        switch source {
        case .phone(.heading), .trip(.duration), .unknown: return [.number]
        default: return hasRange ? [.number, .bar, .gauge, .graph] : [.number, .graph]
        }
    }

    /// Case and accent insensitive match on name, label or unit. Empty text returns everything.
    public static func search(_ entries: [CatalogueEntry], _ text: String) -> [CatalogueEntry] {
        let query = fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty else { return entries }
        return entries.filter { e in [e.name, e.label, e.unit].contains { fold($0).contains(query) } }
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The first widgets of a new page (DESIGN 14.2), without the ones this vehicle cannot fill.
    public static func starterSet(isAvailable: (WidgetSource) -> Bool) -> [DashboardWidget] {
        let sources: [WidgetSource] = [
            .metric(.standard(.speed)), .metric(.standard(.coolant)), .metric(ConsultIIMetrics.fuelEconomy.key),
            .metric(.standard(.voltage)), .metric(.standard(.throttle)),
        ]
        return sources.filter(isAvailable).map { DashboardWidget(suggestedFor: $0) }
    }
}
