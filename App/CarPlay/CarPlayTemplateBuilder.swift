// CarPlayTemplateBuilder.swift (WP8). Tab bar: "Engine" grid, "Status" list, "Faults" list. Depth <= 2
// (root tab + one pushed detail list). Only CPTabBarTemplate / CPGridTemplate / CPListTemplate are used.
// No real-time tach (RPM is a band label), no settings, no raw console, no DTC clearing.
// Pure content (rows / grid items) is separated from CarPlay objects so it is unit-testable.
#if CARPLAY_DRIVING_TASK
import CarPlay
import PIDDecoding
import VehicleState

// MARK: - Pure content model

struct CarPlayRow: Equatable, Sendable {
    let text: String
    let detail: String?
}

enum CarPlayGridID: String, CaseIterable, Sendable {
    case coolant, voltage, rpm, engine, alerts
}

struct CarPlayGridItem: Equatable, Sendable {
    let id: CarPlayGridID
    /// Grid title variants, longest first (max 2 lines on screen).
    let titles: [String]
    /// Short text drawn inside the icon ("92", "13.8", "OFF", "--"). Empty for the RPM band icon.
    let imageText: String
    let fraction: Double?
    let tint: CarPlayGaugeRenderer.Tint
}

@MainActor enum CarPlayTemplateBuilder {
    // Apple limits (CarPlay Developer Guide, PLAN 5).
    static let maxGridButtons = 8
    static let maxListItems = 12
    static let gridImageSize = CGSize(width: 40, height: 40)
    static let tabSymbolPointSize: CGFloat = 20 // tab icons <= 24 x 24 pt

    // Template tags (CPTemplate.userInfo) so the coordinator can find tabs for in-place updates.
    static let engineTag = "patrol.engine"
    static let statusTag = "patrol.status"
    static let faultsTag = "patrol.faults"
    static let detailTag = "patrol.detail"

    // Mini gauge ranges (DESIGN 14).
    static let coolantRange: ClosedRange<Double> = 40...130
    static let voltageRange: ClosedRange<Double> = 9...16

    private static let coolantKey = MetricKey.standard(.coolant)
    private static let voltageKey = MetricKey.standard(.voltage)
    private static let rpmKey = MetricKey.standard(.rpm)

    // MARK: Text helpers

    /// Number + unit, or "--" unless the reading is fresh (ReadingFormatter is the single number path).
    static func valueText(_ r: Reading, decimals: Int, unit: String) -> String {
        guard r.status == .fresh, r.value != nil else { return "--" }
        let s = ReadingFormatter.string(r, decimals: decimals)
        return s == "--" ? s : "\(s) \(unit)"
    }

    /// Number only (no unit) for icon text.
    static func numberText(_ r: Reading, decimals: Int) -> String {
        guard r.status == .fresh, r.value != nil else { return "--" }
        return ReadingFormatter.string(r, decimals: decimals)
    }

    static func fraction(_ r: Reading, in range: ClosedRange<Double>) -> Double? {
        guard r.status == .fresh, let v = r.value, v.isFinite else { return nil }
        return min(max((v - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }

    static func band(_ snapshot: VehicleSnapshot, profile: EngineProfile) -> RPMBand? {
        let r = snapshot.reading(rpmKey)
        return RPMBand.classify(r.status == .fresh ? r.value : nil, profile: profile)
    }

    static func bandText(_ band: RPMBand?) -> String {
        switch band {
        case .idle?: "Idle"
        case .cruise?: "Cruise"
        case .high?: "High"
        case nil: "--"
        }
    }

    /// Band position for the icon arc (not a tach).
    static func bandFraction(_ band: RPMBand?) -> Double? {
        switch band {
        case .idle?: 0.25
        case .cruise?: 0.6
        case .high?: 1.0
        case nil: nil
        }
    }

    static func engineText(_ e: EngineStatus) -> String {
        switch e {
        case .running: "On"
        case .off: "Off"
        case .unknown: "--"
        }
    }

    static func connectionText(_ c: ConnectionStatus) -> String {
        switch c {
        case .demo: "Demo"
        case .disconnected: "Adapter not connected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        case .polling: "Live"
        }
    }

    static func alertText(_ level: AlertLevel) -> String {
        switch level {
        case .none: "None"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }

    static func level(for key: MetricKey, in snapshot: VehicleSnapshot) -> AlertLevel {
        snapshot.alerts.filter { $0.metric == key }.map(\.level).max() ?? .none
    }

    /// HH:MM:SS in the current calendar / time zone.
    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    static func metricName(_ key: MetricKey) -> String {
        switch key {
        case .standard(.coolant): "Coolant"
        case .standard(.voltage): "Battery"
        case .standard(.rpm): "RPM"
        case .standard(let id): id.rawValue.capitalized
        case .custom: "Custom"
        }
    }

    // MARK: Content

    static func gridItems(for s: VehicleSnapshot, profile: EngineProfile) -> [CarPlayGridItem] {
        let coolant = s.reading(coolantKey)
        let voltage = s.reading(voltageKey)
        let coolantText = valueText(coolant, decimals: 0, unit: "°C")
        let voltageText = valueText(voltage, decimals: 1, unit: "V")
        let rpmBand = band(s, profile: profile)
        let engine = engineText(s.engine)
        let alertCount = s.alerts.count
        let items: [CarPlayGridItem] = [
            CarPlayGridItem(id: .coolant, titles: ["Coolant \(coolantText)", coolantText],
                            imageText: numberText(coolant, decimals: 0),
                            fraction: fraction(coolant, in: coolantRange),
                            tint: .init(level: level(for: coolantKey, in: s), hasValue: coolantText != "--")),
            CarPlayGridItem(id: .voltage, titles: ["Battery \(voltageText)", voltageText],
                            imageText: numberText(voltage, decimals: 1),
                            fraction: fraction(voltage, in: voltageRange),
                            tint: .init(level: level(for: voltageKey, in: s), hasValue: voltageText != "--")),
            CarPlayGridItem(id: .rpm, titles: ["RPM \(bandText(rpmBand))", bandText(rpmBand)],
                            imageText: rpmBand == nil ? "--" : "",
                            fraction: bandFraction(rpmBand),
                            tint: .init(level: level(for: rpmKey, in: s), hasValue: rpmBand != nil)),
            CarPlayGridItem(id: .engine, titles: ["Engine \(engine)", engine],
                            imageText: engine == "--" ? "--" : engine.uppercased(),
                            fraction: s.engine == .unknown ? nil : (s.engine == .running ? 1 : 0),
                            tint: .init(level: .none, hasValue: s.engine != .unknown)),
            CarPlayGridItem(id: .alerts, titles: ["Alerts \(alertCount)", "\(alertCount)"],
                            imageText: "\(alertCount)",
                            fraction: s.maxAlert == .none ? 0 : 1,
                            tint: .init(level: s.maxAlert, hasValue: true)),
        ]
        return Array(items.prefix(maxGridButtons))
    }

    /// Status tab rows after the image row (Connection, Coolant, Battery, RPM band, Engine, Alert, Last updated).
    static func statusRows(for s: VehicleSnapshot, profile: EngineProfile) -> [CarPlayRow] {
        let coolant = s.reading(coolantKey)
        let voltage = s.reading(voltageKey)
        let rows = [
            CarPlayRow(text: "Connection: \(connectionText(s.connection))", detail: nil),
            CarPlayRow(text: "Coolant \(valueText(coolant, decimals: 0, unit: "°C"))", detail: updatedDetail(coolant)),
            CarPlayRow(text: "Battery \(valueText(voltage, decimals: 1, unit: "V"))", detail: updatedDetail(voltage)),
            CarPlayRow(text: "RPM \(bandText(band(s, profile: profile)))", detail: nil),
            CarPlayRow(text: "Engine \(engineText(s.engine))", detail: nil),
            CarPlayRow(text: "Alert: \(alertText(s.maxAlert))", detail: nil),
            CarPlayRow(text: "Last updated \(clock(s.updated))", detail: nil),
        ]
        // One slot is reserved for the leading CPListImageRowItem.
        return Array(rows.prefix(maxListItems - 1))
    }

    static func updatedDetail(_ r: Reading) -> String? {
        guard let d = r.date else { return nil }
        return "updated \(clock(d))"
    }

    /// Read-only faults: active alerts, then stored/pending DTC codes. `dtcs == nil` means not read yet.
    /// `consultMode`: codes are never read in Nissan Consult II mode, so a fixed note replaces them.
    static func faultRows(for s: VehicleSnapshot, dtcs: [DTC]?, consultMode: Bool = false) -> [CarPlayRow] {
        var rows: [CarPlayRow] = []
        if s.alerts.isEmpty {
            rows.append(CarPlayRow(text: "No active alerts", detail: nil))
        } else {
            for a in s.alerts.sorted(by: { $0.level > $1.level }) {
                rows.append(CarPlayRow(text: "\(metricName(a.metric)) \(alertText(a.level).lowercased())",
                                       detail: "since \(clock(a.since))"))
            }
        }
        if consultMode {
            rows.append(CarPlayRow(text: "Fault codes: not available in Consult II mode yet", detail: nil))
            return Array(rows.prefix(maxListItems))
        }
        switch dtcs {
        case nil:
            rows.append(CarPlayRow(text: "Fault codes: not read", detail: nil))
        case let codes?:
            rows.append(CarPlayRow(text: "Fault codes: \(codes.count)", detail: nil))
            for c in codes {
                rows.append(CarPlayRow(text: c.code, detail: c.kind == .pending ? "pending" : "stored"))
            }
        }
        return Array(rows.prefix(maxListItems))
    }

    /// Rows for the detail list pushed when a grid button is tapped (depth 2, no further pushes).
    static func detailRows(_ id: CarPlayGridID, for s: VehicleSnapshot, profile: EngineProfile) -> [CarPlayRow] {
        let rows: [CarPlayRow]
        switch id {
        case .coolant:
            let r = s.reading(coolantKey)
            rows = [CarPlayRow(text: "Coolant \(valueText(r, decimals: 0, unit: "°C"))", detail: updatedDetail(r)),
                    CarPlayRow(text: "Alert: \(alertText(level(for: coolantKey, in: s)))", detail: nil)]
        case .voltage:
            let r = s.reading(voltageKey)
            rows = [CarPlayRow(text: "Battery \(valueText(r, decimals: 1, unit: "V"))", detail: updatedDetail(r)),
                    CarPlayRow(text: "Alert: \(alertText(level(for: voltageKey, in: s)))", detail: nil)]
        case .rpm:
            rows = [CarPlayRow(text: "RPM \(bandText(band(s, profile: profile)))", detail: profile.name),
                    CarPlayRow(text: "Engine \(engineText(s.engine))", detail: nil)]
        case .engine:
            rows = [CarPlayRow(text: "Engine \(engineText(s.engine))", detail: nil),
                    CarPlayRow(text: "Connection: \(connectionText(s.connection))", detail: nil)]
        case .alerts:
            rows = faultRows(for: s, dtcs: []).filter { !$0.text.hasPrefix("Fault codes") }
        }
        return Array((rows + [CarPlayRow(text: "Last updated \(clock(s.updated))", detail: nil)]).prefix(maxListItems))
    }

    static func detailTitle(_ id: CarPlayGridID) -> String {
        switch id {
        case .coolant: "Coolant"
        case .voltage: "Battery"
        case .rpm: "RPM"
        case .engine: "Engine"
        case .alerts: "Alerts"
        }
    }

    // MARK: CarPlay templates

    static func root(for snapshot: VehicleSnapshot, profile: EngineProfile) -> CPTabBarTemplate {
        root(for: snapshot, profile: profile, dtcs: nil, scale: 2, onSelect: nil)
    }

    static func root(for snapshot: VehicleSnapshot, profile: EngineProfile, dtcs: [DTC]?, scale: CGFloat,
                     onSelect: (@MainActor @Sendable (CarPlayGridID) -> Void)?) -> CPTabBarTemplate {
        let engine = CPGridTemplate(title: "Engine",
                                    gridButtons: gridButtons(for: snapshot, profile: profile, scale: scale,
                                                             onSelect: onSelect))
        engine.userInfo = engineTag
        engine.tabTitle = "Engine"
        engine.tabImage = tabImage("gauge.with.dots.needle.33percent")

        let status = CPListTemplate(title: "Status",
                                    sections: statusSections(for: snapshot, profile: profile, scale: scale))
        status.userInfo = statusTag
        status.tabTitle = "Status"
        status.tabImage = tabImage("list.bullet")

        let faults = CPListTemplate(title: "Faults", sections: faultSections(for: snapshot, dtcs: dtcs))
        faults.userInfo = faultsTag
        faults.tabTitle = "Faults"
        faults.tabImage = tabImage("exclamationmark.triangle")

        let tabs: [CPTemplate] = [engine, status, faults]
        return CPTabBarTemplate(templates: Array(tabs.prefix(4))) // CarPlay allows at most 4 tabs; maximumTabCount needs iOS 18.4+
    }

    static func gridButtons(for s: VehicleSnapshot, profile: EngineProfile, scale: CGFloat,
                            onSelect: (@MainActor @Sendable (CarPlayGridID) -> Void)?) -> [CPGridButton] {
        gridItems(for: s, profile: profile).map { item in
            let image = CarPlayGaugeRenderer.image(label: detailTitle(item.id), valueText: item.imageText,
                                                   fraction: item.fraction, tint: item.tint,
                                                   size: gridImageSize, scale: scale)
            let id = item.id
            return CPGridButton(titleVariants: item.titles, image: image) { _ in
                MainActor.assumeIsolated { onSelect?(id) }
            }
        }
    }

    static func statusSections(for s: VehicleSnapshot, profile: EngineProfile, scale: CGFloat) -> [CPListSection] {
        var items: [any CPListTemplateItem] = [imageRow(for: s, profile: profile, scale: scale)]
        let rowImageSize = CarPlayGaugeRenderer.clamp(CGSize(width: 40, height: 40), to: CPListItem.maximumImageSize)
        let coolant = s.reading(coolantKey)
        let voltage = s.reading(voltageKey)
        for (index, row) in statusRows(for: s, profile: profile).enumerated() {
            let item = CPListItem(text: row.text, detailText: row.detail)
            // Mini gauges next to the two numeric rows (index 1 coolant, 2 battery).
            if index == 1 {
                item.setImage(CarPlayGaugeRenderer.image(
                    label: "Coolant", valueText: numberText(coolant, decimals: 0),
                    fraction: fraction(coolant, in: coolantRange),
                    tint: .init(level: level(for: coolantKey, in: s), hasValue: coolant.status == .fresh),
                    size: rowImageSize, scale: scale))
            } else if index == 2 {
                item.setImage(CarPlayGaugeRenderer.image(
                    label: "Battery", valueText: numberText(voltage, decimals: 1),
                    fraction: fraction(voltage, in: voltageRange),
                    tint: .init(level: level(for: voltageKey, in: s), hasValue: voltage.status == .fresh),
                    size: rowImageSize, scale: scale))
            }
            items.append(item)
        }
        return [CPListSection(items: Array(items.prefix(maxListItems)))]
    }

    static func imageRow(for s: VehicleSnapshot, profile: EngineProfile, scale: CGFloat) -> CPListImageRowItem {
        let size = CarPlayGaugeRenderer.clamp(CGSize(width: 120, height: 120), to: CPListImageRowItem.maximumImageSize)
        let gaugeIDs: Set<CarPlayGridID> = [.coolant, .voltage, .rpm]
        let images = gridItems(for: s, profile: profile)
            .filter { gaugeIDs.contains($0.id) }
            .map { item in
                CarPlayGaugeRenderer.image(label: detailTitle(item.id), valueText: item.imageText,
                                           fraction: item.fraction, tint: item.tint, size: size, scale: scale)
            }
        return CPListImageRowItem(text: "Gauges", images: images)
    }

    static func faultSections(for s: VehicleSnapshot, dtcs: [DTC]?, consultMode: Bool = false) -> [CPListSection] {
        [CPListSection(items: faultRows(for: s, dtcs: dtcs, consultMode: consultMode).map { CPListItem(text: $0.text, detailText: $0.detail) })]
    }

    static func detailTemplate(_ id: CarPlayGridID, for s: VehicleSnapshot, profile: EngineProfile) -> CPListTemplate {
        let t = CPListTemplate(title: detailTitle(id), sections: detailSections(id, for: s, profile: profile))
        t.userInfo = detailTag
        return t
    }

    static func detailSections(_ id: CarPlayGridID, for s: VehicleSnapshot, profile: EngineProfile) -> [CPListSection] {
        [CPListSection(items: detailRows(id, for: s, profile: profile).map {
            CPListItem(text: $0.text, detailText: $0.detail)
        })]
    }

    static func tabImage(_ symbol: String) -> UIImage? {
        UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: tabSymbolPointSize))
    }
}
#endif
