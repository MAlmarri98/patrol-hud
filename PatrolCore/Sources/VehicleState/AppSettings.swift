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

/// Which diagnostic protocol the car speaks. Consult II cars never run the normal OBD-II session.
public enum VehicleProtocol: String, Sendable, Codable, CaseIterable {
    case standardOBD2
    case nissanConsultII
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
    /// Older settings files have no value: decoded as `.standardOBD2`.
    public var vehicleProtocol: VehicleProtocol
    /// The layout of the mode not currently active (OBD-II vs Consult II); swapped with `layout` on a mode
    /// switch by `reconcilingLayout(from:)`. nil = not set yet (older files).
    public var otherModeLayout: GaugeLayout?
    /// Turn the speed number red when over the road's limit + tolerance. Older files: true.
    public var speedLimitWarningEnabled: Bool
    /// One of `speedLimitToleranceOptions`. Older files: 5.
    public var speedLimitToleranceKmh: Int

    public static let speedLimitToleranceOptions = [5, 10, 15, 20, 25]

    /// Nearest valid tolerance option (ties go to the lower one).
    public static func clampedTolerance(_ v: Int) -> Int {
        speedLimitToleranceOptions.min { abs($0 - v) < abs($1 - v) } ?? 5
    }

    public init(session: SessionSettings, alerts: AlertSettings, layout: GaugeLayout, engine: EngineProfile,
                transport: TransportChoice, adapter: AdapterRecord?, keepAwake: Bool, nightMode: NightMode,
                vehicleProtocol: VehicleProtocol = .standardOBD2, otherModeLayout: GaugeLayout? = nil,
                speedLimitWarningEnabled: Bool = true, speedLimitToleranceKmh: Int = 5) {
        self.session = session
        self.alerts = alerts
        self.layout = layout
        self.engine = engine
        self.transport = transport
        self.adapter = adapter
        self.keepAwake = keepAwake
        self.nightMode = nightMode
        self.vehicleProtocol = vehicleProtocol
        self.otherModeLayout = otherModeLayout
        self.speedLimitWarningEnabled = speedLimitWarningEnabled
        self.speedLimitToleranceKmh = AppSettings.clampedTolerance(speedLimitToleranceKmh)
    }

    private enum CodingKeys: String, CodingKey {
        case session, alerts, layout, engine, transport, adapter, keepAwake, nightMode, vehicleProtocol, otherModeLayout
        case speedLimitWarningEnabled, speedLimitToleranceKmh
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        session = try c.decode(SessionSettings.self, forKey: .session)
        alerts = try c.decode(AlertSettings.self, forKey: .alerts)
        layout = try c.decode(GaugeLayout.self, forKey: .layout)
        engine = try c.decode(EngineProfile.self, forKey: .engine)
        transport = try c.decode(TransportChoice.self, forKey: .transport)
        adapter = try c.decodeIfPresent(AdapterRecord.self, forKey: .adapter)
        keepAwake = try c.decode(Bool.self, forKey: .keepAwake)
        nightMode = try c.decode(NightMode.self, forKey: .nightMode)
        vehicleProtocol = try c.decodeIfPresent(VehicleProtocol.self, forKey: .vehicleProtocol) ?? .standardOBD2
        otherModeLayout = try c.decodeIfPresent(GaugeLayout.self, forKey: .otherModeLayout)
        speedLimitWarningEnabled = try c.decodeIfPresent(Bool.self, forKey: .speedLimitWarningEnabled) ?? true
        speedLimitToleranceKmh = AppSettings.clampedTolerance(
            try c.decodeIfPresent(Int.self, forKey: .speedLimitToleranceKmh) ?? 5)
    }

    /// The single gate for the main (dashboard) session. Demo always runs (no adapter involved).
    /// A Bluetooth session (OBD-II or Consult II) never runs while a diagnostics screen owns the adapter.
    public func allowsNormalSession(diagnosticsOwnsAdapter: Bool) -> Bool {
        if case .demo = transport { return true }
        return !diagnosticsOwnsAdapter
    }

    /// True when the main session is the read-only Consult II session (Bluetooth + Consult II protocol).
    /// Demo always uses the simulated OBD-II session.
    public var usesConsultSession: Bool {
        transport == .bluetooth && vehicleProtocol == .nissanConsultII
    }

    public static let defaults = AppSettings(
        session: SessionSettings(), alerts: .defaults, layout: .default, engine: .petrol48,
        transport: .demo(.driving), adapter: nil, keepAwake: true, nightMode: .auto)
}
