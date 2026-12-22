// DashboardPage.swift. The user-built second dashboard page: widget and page model (PLAN 11.5).
// Decoding is lenient: unknown values fall back, one bad widget is skipped, unavailable sources are kept.
import Foundation
import PIDDecoding

public enum TripValue: String, CaseIterable, Sendable, Codable {
    case distance, duration, fuelUsed, average
}

public enum PhoneValue: String, CaseIterable, Sendable, Codable {
    case speed, altitude, heading, roll, pitch
}

/// What a widget shows. Stored as one string (`id`), so ids from a newer version survive a load and save.
public enum WidgetSource: Hashable, Sendable, Codable {
    case metric(MetricKey)
    /// Fuel rate in L/h.
    case fuelRate
    case trip(TripValue)
    case phone(PhoneValue)
    /// Kept as is, shown as unavailable.
    case unknown(String)

    public var id: String {
        switch self {
        case .metric(.standard(let m)): "std." + m.rawValue
        case .metric(.custom(let uuid)): "custom." + uuid.uuidString
        case .fuelRate: "car.fuelRate"
        case .trip(let v): "trip." + v.rawValue
        case .phone(let v): "phone." + v.rawValue
        case .unknown(let raw): raw
        }
    }

    public init(id: String) {
        let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
        self = .unknown(id)
        guard parts.count == 2 else { return }
        switch parts[0] {
        case "std": if let m = MetricID(rawValue: parts[1]) { self = .metric(.standard(m)) }
        case "custom": if let u = UUID(uuidString: parts[1]) { self = .metric(.custom(u)) }
        case "car": if parts[1] == "fuelRate" { self = .fuelRate }
        case "trip": if let v = TripValue(rawValue: parts[1]) { self = .trip(v) }
        case "phone": if let v = PhoneValue(rawValue: parts[1]) { self = .phone(v) }
        default: break
        }
    }

    public init(from decoder: any Decoder) throws {
        self.init(id: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(id)
    }

    /// The vehicle metric behind the source, if it is one.
    public var metricKey: MetricKey? {
        if case .metric(let key) = self { return key }
        return nil
    }
}

public enum WidgetStyle: String, CaseIterable, Sendable, Codable {
    case number, bar, gauge, graph
}

public enum WidgetSize: String, CaseIterable, Sendable, Codable {
    case half, full
}

/// Graph window in minutes.
public enum GraphSpan: Int, CaseIterable, Sendable, Codable {
    case one = 1, five = 5, fifteen = 15

    public var seconds: TimeInterval { TimeInterval(rawValue * 60) }
}

public struct DashboardWidget: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var source: WidgetSource
    public var style: WidgetStyle
    public var size: WidgetSize
    public var span: GraphSpan

    public init(id: UUID = UUID(), source: WidgetSource, style: WidgetStyle, size: WidgetSize,
                span: GraphSpan = .five) {
        self.id = id
        self.source = source
        self.style = style
        self.size = size
        self.span = span
    }

    /// A widget with the suggested style, size and span for `source`.
    public init(suggestedFor source: WidgetSource) {
        let s = WidgetCatalogue.suggestion(for: source)
        self.init(source: source, style: s.style, size: s.size, span: s.span)
    }

    private enum CodingKeys: String, CodingKey { case id, source, style, size, span }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        source = try c.decode(WidgetSource.self, forKey: .source)
        style = (try? c.decode(WidgetStyle.self, forKey: .style)) ?? .number
        size = (try? c.decode(WidgetSize.self, forKey: .size)) ?? .half
        span = (try? c.decode(GraphSpan.self, forKey: .span)) ?? .five
    }
}

public struct DashboardPage: Identifiable, Codable, Sendable, Equatable {
    public static let maxWidgets = 12

    public let id: UUID
    public var widgets: [DashboardWidget]

    public init(id: UUID = UUID(), widgets: [DashboardWidget] = []) {
        self.id = id
        self.widgets = widgets
    }

    private enum CodingKeys: String, CodingKey { case id, widgets }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        widgets = (try c.decode([Lossy<DashboardWidget>].self, forKey: .widgets)).compactMap(\.value)
    }

    /// Sources shown as graphs, in page order without duplicates.
    public var graphSources: [WidgetSource] {
        var seen: Set<WidgetSource> = []
        return widgets.filter { $0.style == .graph }.map(\.source).filter { seen.insert($0).inserted }
    }
}

/// Decodes to nil instead of failing the whole array.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}
