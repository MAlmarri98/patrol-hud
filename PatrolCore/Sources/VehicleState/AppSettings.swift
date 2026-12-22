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

    /// First-use layout for the Mercedes-AMG E63 (W213): coolant and boost on the flanks; oil temp, load,
    /// throttle, IAT, voltage and timing on the strip. Slots the car does not report simply show "--".
    public static let e63Default = GaugeLayout(
        left: .standard(.coolant), right: .standard(.boost),
        strip: [.standard(.oilTemp), .standard(.load), .standard(.throttle), .standard(.intakeTemp),
                .standard(.voltage), .standard(.timing)])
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
    /// 2019 Mercedes-AMG E63 (W213). Standard OBD-II PIDs only for now; CAN 11-bit 500k is tried first.
    case mercedesE63W213

    public var displayName: String {
        switch self {
        case .standardOBD2: "Standard OBD-II"
        case .nissanConsultII: "Nissan Consult II"
        case .mercedesE63W213: "Mercedes-AMG E63 (W213)"
        }
    }

    /// Protocol tried first on connect (ATSP<n>), before falling back to automatic detection (ATSP0).
    public var preferredELMProtocol: OBDProtocol? {
        switch self {
        case .mercedesE63W213: .can11_500
        case .standardOBD2, .nissanConsultII: nil
        }
    }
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
    /// Saved layouts of the vehicle protocols not currently active, keyed by `VehicleProtocol.rawValue`.
    /// `layout` is the active one (see `layoutProtocol`); `reconcilingLayout(from:)` swaps them on a switch.
    public var protocolLayouts: [String: GaugeLayout]
    /// Turn the speed number red when over the road's limit + tolerance. Older files: true.
    public var speedLimitWarningEnabled: Bool
    /// One of `speedLimitToleranceOptions`. Older files: 5.
    public var speedLimitToleranceKmh: Int
    /// Fill-up used to calibrate the fuel economy estimate (default 125 L over 620 km). Older files: defaults.
    public var fuelCalibrationLiters: Double
    public var fuelCalibrationKm: Double
    /// Raw (uncalibrated) MAF-derived liters and km accumulated across launches (see FuelEconomy.swift).
    public var fuelTotals: FuelTotals
    /// True once the one-time MAF -> HP (est.) swap of saved Consult layouts has run. Older files: false.
    public var hpMigrationDone: Bool

    /// Tank size used by a "filled to full" refuel. Older files: 125.
    public var fuelTankCapacityLiters: Double
    /// Level since the last refuel (see FuelTank.swift). Older files: unknown level.
    public var fuelTank: FuelTank
    /// Fill-ups measured between full refuels, oldest first.
    public var fillUps: [FillUpSample]
    /// User-built dashboard pages after page 1. Shared by all vehicle profiles; never touched by layout repair.
    public var extraPages: [DashboardPage]
    public static let maxExtraPages = 1
    /// Screen direction of the Dashboard. Older files: automatic.
    public var dashboardOrientation: DashboardOrientation

    /// Target L/100 km: total liters / total km over the manual fill-up and the recorded ones
    /// (nil when nothing positive is entered).
    public var fuelTargetLitersPer100: Double? {
        let samples = fillUps.filter(\.isPlausible)
        let manual = FuelEconomy.targetLitersPer100(liters: fuelCalibrationLiters, km: fuelCalibrationKm) != nil
        let liters = samples.reduce(manual ? fuelCalibrationLiters : 0) { $0 + $1.liters }
        let km = samples.reduce(manual ? fuelCalibrationKm : 0) { $0 + $1.km }
        return FuelEconomy.targetLitersPer100(liters: liters, km: km)
    }

    /// Current calibration factor (1.0 until enough km are accumulated).
    public var fuelCalibrationFactor: Double {
        FuelEconomy.calibrationFactor(totals: fuelTotals, targetLitersPer100: fuelTargetLitersPer100)
    }

    public static let speedLimitToleranceOptions = [5, 10, 15, 20, 25]

    /// Nearest valid tolerance option (ties go to the lower one).
    public static func clampedTolerance(_ v: Int) -> Int {
        speedLimitToleranceOptions.min { abs($0 - v) < abs($1 - v) } ?? 5
    }

    public init(session: SessionSettings, alerts: AlertSettings, layout: GaugeLayout, engine: EngineProfile,
                transport: TransportChoice, adapter: AdapterRecord?, keepAwake: Bool, nightMode: NightMode,
                vehicleProtocol: VehicleProtocol = .standardOBD2, protocolLayouts: [String: GaugeLayout] = [:],
                speedLimitWarningEnabled: Bool = true, speedLimitToleranceKmh: Int = 5,
                fuelCalibrationLiters: Double = FuelEconomy.defaultCalibrationLiters,
                fuelCalibrationKm: Double = FuelEconomy.defaultCalibrationKm,
                fuelTotals: FuelTotals = FuelTotals(), hpMigrationDone: Bool = false,
                fuelTankCapacityLiters: Double = FuelTank.defaultCapacityLiters,
                fuelTank: FuelTank = FuelTank(), fillUps: [FillUpSample] = [],
                extraPages: [DashboardPage] = [],
                dashboardOrientation: DashboardOrientation = DashboardOrientation()) {
        self.session = session
        self.alerts = alerts
        self.layout = layout
        self.engine = engine
        self.transport = transport
        self.adapter = adapter
        self.keepAwake = keepAwake
        self.nightMode = nightMode
        self.vehicleProtocol = vehicleProtocol
        self.protocolLayouts = protocolLayouts
        self.speedLimitWarningEnabled = speedLimitWarningEnabled
        self.speedLimitToleranceKmh = AppSettings.clampedTolerance(speedLimitToleranceKmh)
        self.fuelCalibrationLiters = fuelCalibrationLiters
        self.fuelCalibrationKm = fuelCalibrationKm
        self.fuelTotals = fuelTotals
        self.hpMigrationDone = hpMigrationDone
        self.fuelTankCapacityLiters = fuelTankCapacityLiters
        self.fuelTank = fuelTank
        self.fillUps = fillUps
        self.extraPages = extraPages
        self.dashboardOrientation = dashboardOrientation
    }

    private enum CodingKeys: String, CodingKey {
        case session, alerts, layout, engine, transport, adapter, keepAwake, nightMode, vehicleProtocol
        case protocolLayouts, otherModeLayout  // otherModeLayout: read-only (migration of older files)
        case speedLimitWarningEnabled, speedLimitToleranceKmh
        case fuelCalibrationLiters, fuelCalibrationKm, fuelTotals, hpMigrationDone
        case fuelTankCapacityLiters, fuelTank, fillUps, extraPages, dashboardOrientation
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
        // An unknown protocol value (newer or removed case) falls back to standard instead of failing the load.
        vehicleProtocol = (try? c.decodeIfPresent(VehicleProtocol.self, forKey: .vehicleProtocol)) ?? .standardOBD2
        let stored = try c.decodeIfPresent([String: GaugeLayout].self, forKey: .protocolLayouts)
        let legacyOther = try c.decodeIfPresent(GaugeLayout.self, forKey: .otherModeLayout)
        protocolLayouts = stored ?? [:]
        speedLimitWarningEnabled = try c.decodeIfPresent(Bool.self, forKey: .speedLimitWarningEnabled) ?? true
        speedLimitToleranceKmh = AppSettings.clampedTolerance(
            try c.decodeIfPresent(Int.self, forKey: .speedLimitToleranceKmh) ?? 5)
        fuelCalibrationLiters = try c.decodeIfPresent(Double.self, forKey: .fuelCalibrationLiters)
            ?? FuelEconomy.defaultCalibrationLiters
        fuelCalibrationKm = try c.decodeIfPresent(Double.self, forKey: .fuelCalibrationKm)
            ?? FuelEconomy.defaultCalibrationKm
        fuelTotals = try c.decodeIfPresent(FuelTotals.self, forKey: .fuelTotals) ?? FuelTotals()
        hpMigrationDone = try c.decodeIfPresent(Bool.self, forKey: .hpMigrationDone) ?? false
        fuelTankCapacityLiters = try c.decodeIfPresent(Double.self, forKey: .fuelTankCapacityLiters)
            ?? FuelTank.defaultCapacityLiters
        fuelTank = try c.decodeIfPresent(FuelTank.self, forKey: .fuelTank) ?? FuelTank()
        fillUps = try c.decodeIfPresent([FillUpSample].self, forKey: .fillUps) ?? []
        // A page that cannot be read is dropped; it must never cost the user the other settings.
        extraPages = ((try? c.decodeIfPresent([Lossy<DashboardPage>].self, forKey: .extraPages)) ?? [])
            .compactMap(\.value)
        dashboardOrientation = (try? c.decodeIfPresent(DashboardOrientation.self, forKey: .dashboardOrientation))
            ?? DashboardOrientation()
        // Older files kept one "other mode" layout (OBD-II vs Consult II): file it under the opposite protocol.
        if stored == nil, let legacyOther {
            let key = layoutProtocol == .nissanConsultII ? VehicleProtocol.standardOBD2 : .nissanConsultII
            protocolLayouts[key.rawValue] = legacyOther
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(session, forKey: .session)
        try c.encode(alerts, forKey: .alerts)
        try c.encode(layout, forKey: .layout)
        try c.encode(engine, forKey: .engine)
        try c.encode(transport, forKey: .transport)
        try c.encodeIfPresent(adapter, forKey: .adapter)
        try c.encode(keepAwake, forKey: .keepAwake)
        try c.encode(nightMode, forKey: .nightMode)
        try c.encode(vehicleProtocol, forKey: .vehicleProtocol)
        try c.encode(protocolLayouts, forKey: .protocolLayouts)
        try c.encode(speedLimitWarningEnabled, forKey: .speedLimitWarningEnabled)
        try c.encode(speedLimitToleranceKmh, forKey: .speedLimitToleranceKmh)
        try c.encode(fuelCalibrationLiters, forKey: .fuelCalibrationLiters)
        try c.encode(fuelCalibrationKm, forKey: .fuelCalibrationKm)
        try c.encode(fuelTotals, forKey: .fuelTotals)
        try c.encode(hpMigrationDone, forKey: .hpMigrationDone)
        try c.encode(fuelTankCapacityLiters, forKey: .fuelTankCapacityLiters)
        try c.encode(fuelTank, forKey: .fuelTank)
        try c.encode(fillUps, forKey: .fillUps)
        try c.encode(extraPages, forKey: .extraPages)
        try c.encode(dashboardOrientation, forKey: .dashboardOrientation)
    }

    /// The protocol the active `layout` belongs to. Consult only while the Consult session runs; Demo with the
    /// Consult protocol selected shows the standard layout.
    public var layoutProtocol: VehicleProtocol {
        if usesConsultSession { return .nissanConsultII }
        return vehicleProtocol == .nissanConsultII ? .standardOBD2 : vehicleProtocol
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
        transport: .demo(.driving), adapter: nil, keepAwake: true, nightMode: .auto,
        hpMigrationDone: true)  // fresh installs get the HP default layout directly
}
