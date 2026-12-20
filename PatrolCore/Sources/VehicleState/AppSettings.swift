// AppSettings.swift (WP3). Persisted user settings (stored by the app's SettingsStore).
import Foundation
import PIDDecoding
import ELM327

public struct GaugeLayout: Sendable, Codable, Equatable {
    public var left: MetricKey
    public var right: MetricKey
    /// At most 6.
    public var strip: [MetricKey]

    public init(left: MetricKey, right: MetricKey, strip: [MetricKey]) {
        self.left = left
        self.right = right
        self.strip = strip
    }

    /// Center = RPM arc + speed (fixed); left coolant, right voltage; strip load, throttle, IAT, MAF, timing, STFT.
    public static let `default` = GaugeLayout(
        left: .standard(.coolant), right: .standard(.voltage),
        strip: [.standard(.load), .standard(.throttle), .standard(.intakeTemp),
                .standard(.maf), .standard(.timing), .standard(.stft1)])
}

public enum TransportChoice: Sendable, Codable, Equatable {
    case demo(Scenario)
    case bluetooth
}

public struct AdapterRecord: Sendable, Codable, Equatable {
    public var peripheralID: UUID
    public var name: String
    public var serviceUUID: String?
    public var writeUUID: String?
    public var notifyUUID: String?

    public init(peripheralID: UUID, name: String, serviceUUID: String? = nil, writeUUID: String? = nil,
                notifyUUID: String? = nil) {
        self.peripheralID = peripheralID
        self.name = name
        self.serviceUUID = serviceUUID
        self.writeUUID = writeUUID
        self.notifyUUID = notifyUUID
    }
}

public enum NightMode: String, Sendable, Codable {
    case auto, on, off
}

public struct AppSettings: Sendable, Codable, Equatable {
    public var session: SessionSettings
    public var alerts: AlertSettings
    public var layout: GaugeLayout
    public var engine: EngineProfile
    public var transport: TransportChoice
    public var adapter: AdapterRecord?
    public var keepAwake: Bool
    public var nightMode: NightMode

    public init(session: SessionSettings, alerts: AlertSettings, layout: GaugeLayout, engine: EngineProfile,
                transport: TransportChoice, adapter: AdapterRecord?, keepAwake: Bool, nightMode: NightMode) {
        self.session = session
        self.alerts = alerts
        self.layout = layout
        self.engine = engine
        self.transport = transport
        self.adapter = adapter
        self.keepAwake = keepAwake
        self.nightMode = nightMode
    }

    public static let defaults = AppSettings(
        session: SessionSettings(), alerts: .defaults, layout: .default, engine: .petrol48,
        transport: .demo(.driving), adapter: nil, keepAwake: true, nightMode: .auto)
}
