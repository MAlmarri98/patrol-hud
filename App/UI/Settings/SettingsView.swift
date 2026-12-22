// SettingsView.swift (WP5). Settings root.
import SwiftUI
import PIDDecoding
import VehicleState

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("hud.dim") private var dim: Double = 1.0
    @AppStorage("hud.highContrast") private var highContrast = false
    @State private var showRefuel = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    dataSourceSection
                    protocolSection
                    alertsSection
                    displaySection
                    speedLimitSection
                    calibrationSection
                    fuelRangeSection
                    vehicleSection
                    aboutSection
                }
                .hudRow()
            }
            .hudList()
            .navigationTitle("Settings")
        }
    }

    /// Reads and writes one stored setting.
    private func setting<V: Sendable>(_ kp: WritableKeyPath<AppSettings, V>) -> Binding<V> {
        Binding(get: { model.settings[keyPath: kp] },
                set: { var s = model.settings; s[keyPath: kp] = $0; model.settings = s })
    }

    /// Same, for amounts that must stay at 1 or more.
    private func amount(_ kp: WritableKeyPath<AppSettings, Double>) -> Binding<Double> {
        Binding(get: { model.settings[keyPath: kp] },
                set: { var s = model.settings; s[keyPath: kp] = max($0, 1); model.settings = s })
    }

    private func amountRow(_ title: String, _ placeholder: String,
                           _ kp: WritableKeyPath<AppSettings, Double>) -> some View {
        HUDFieldRow(title) {
            TextField(placeholder, value: amount(kp), format: .number)
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .accessibilityLabel(title)
        }
    }

    private var dataSourceSection: some View {
        Section {
            NavigationLink {
                DemoScenarioPicker()
            } label: {
                HUDValueRow(title: "Mode", value: sourceName)
            }
            NavigationLink { AdapterPickerView() } label: {
                HUDRowLabel("Bluetooth adapter", systemImage: "dot.radiowaves.left.and.right")
            }
        } header: { HUDListHeader("Data source") }
    }

    private var protocolSection: some View {
        Section {
            Picker("Vehicle protocol", selection: setting(\.vehicleProtocol)) {
                Text("Standard OBD-II").tag(VehicleProtocol.standardOBD2)
                Text("Nissan Consult II").tag(VehicleProtocol.nissanConsultII)
                Text(VehicleProtocol.mercedesE63W213.displayName).tag(VehicleProtocol.mercedesE63W213)
            }
        } footer: {
            HUDListFooter("Consult II mode: the normal OBD-II session never starts; use Diagnostics > Nissan Consult II live.")
        }
    }

    private var alertsSection: some View {
        Section {
            NavigationLink { ThresholdsView() } label: {
                HUDRowLabel("Thresholds", systemImage: "slider.horizontal.3")
            }
            Stepper("Consecutive samples: \(model.settings.alerts.consecutiveSamples)",
                    value: setting(\.alerts.consecutiveSamples), in: 2...10)
        } header: { HUDListHeader("Alerts") } footer: {
            HUDListFooter("Defaults are generic, not Nissan specifications. Adjust for your vehicle.")
        }
    }

    private var displaySection: some View {
        Section {
            Picker("Screen direction", selection: Binding(
                get: { OrientationController.shared.setting.mode },
                set: { OrientationController.shared.choose($0) })) {
                Text("Automatic").tag(DashboardOrientation.Mode.automatic)
                Text("Upright").tag(DashboardOrientation.Mode.upright)
                Text("Sideways").tag(DashboardOrientation.Mode.sideways)
            }
            if model.settings.dashboardOrientation.mode == .sideways {
                Button { OrientationController.shared.turnRound() } label: {
                    HUDRowLabel("Turn the other way round", systemImage: "rotate.right")
                }
            }
            Picker("Night mode", selection: setting(\.nightMode)) {
                Text("Auto").tag(NightMode.auto)
                Text("On").tag(NightMode.on)
                Text("Off").tag(NightMode.off)
            }
            VStack(alignment: .leading) {
                Text("Dimming: \(Int((1 - dim) * 100))%")
                Slider(value: $dim, in: 0.2...1.0)
                    .accessibilityLabel("Brightness")
                    .accessibilityValue("\(Int(dim * 100)) percent")
            }
            Toggle("High contrast", isOn: $highContrast)
            Toggle("Keep screen awake while driving", isOn: setting(\.keepAwake))
        } header: { HUDListHeader("Display") } footer: {
            HUDListFooter("Screen direction applies to the Dashboard. Automatic follows the phone. Upright and Sideways stay fixed, even with rotation lock on. If Automatic does not turn, switch off rotation lock in Control Center.")
        }
    }

    private var speedLimitSection: some View {
        Section {
            Toggle("Speed limit warning", isOn: setting(\.speedLimitWarningEnabled))
            Picker("Tolerance", selection: setting(\.speedLimitToleranceKmh)) {
                ForEach(AppSettings.speedLimitToleranceOptions, id: \.self) { Text("\($0) km/h").tag($0) }
            }
            .disabled(!model.settings.speedLimitWarningEnabled)
        } header: { HUDListHeader("Speed limit warning") } footer: {
            HUDListFooter("Speed limits come from OpenStreetMap and may be missing or wrong. Verify with road signs.\nSpeed limits © OpenStreetMap contributors (ODbL).")
        }
    }

    private var calibrationSection: some View {
        Section {
            amountRow("Fill-up fuel (L)", "125", \.fuelCalibrationLiters)
            amountRow("Typical range (km)", "620", \.fuelCalibrationKm)
            Button(role: .destructive) { model.resetFuelLearning() } label: {
                HUDDestructiveLabel("Reset learning", systemImage: "arrow.counterclockwise")
            }
        } header: { HUDListHeader("Fuel economy calibration") } footer: {
            HUDListFooter("Fuel economy is approximate. It is estimated from injector pulse width (airflow as fallback), then scaled so your long-term average matches this fill-up and the recorded ones below (after 20 km of driving). Reset learning forgets the collected data.")
        }
    }

    private var fuelRangeSection: some View {
        Section {
            amountRow("Tank capacity (L)", "125", \.fuelTankCapacityLiters)
            Button { showRefuel = true } label: { Label("Refuel", systemImage: "fuelpump.fill") }
                .buttonStyle(HUDGlassButtonStyle())
                .sheet(isPresented: $showRefuel) { RefuelSheet() }
            ForEach(fillUpsNewestFirst) { f in
                HUDValueRow(title: f.date.formatted(date: .abbreviated, time: .omitted),
                            value: String(format: "%.1f L / %.0f km = %.1f L/100", f.liters, f.km, f.litersPer100))
                    .accessibilityElement(children: .combine)
            }
            .onDelete { offsets in
                let ids = Set(offsets.map { fillUpsNewestFirst[$0].id })
                var s = model.settings
                s.fillUps.removeAll { ids.contains($0.id) }
                model.settings = s
            }
        } header: { HUDListHeader("Fuel range and fill-ups") } footer: {
            HUDListFooter("Each full refuel after the first adds a fill-up here (liters added and km since the previous full tank). They are averaged with the calibration fill-up above. Results outside 5 to 50 L/100 km are skipped. Swipe to delete.")
        }
    }

    private var vehicleSection: some View {
        Section {
            NavigationLink { EngineProfileView() } label: {
                HUDValueRow(title: "Engine profile", value: model.settings.engine.name)
            }
            NavigationLink { GaugeLayoutEditor() } label: {
                HUDRowLabel("Gauge layout", systemImage: "square.grid.2x2")
            }
            NavigationLink { CustomPIDListView() } label: {
                HUDRowLabel("Custom PIDs", systemImage: "function")
            }
        } header: { HUDListHeader("Vehicle") }
    }

    private var aboutSection: some View {
        Section {
            HUDValueRow(title: "App", value: "PATROL HUD")
                .accessibilityElement(children: .combine)
            HUDValueRow(title: "Version",
                        value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ReadingFormatter.placeholder)
                .accessibilityElement(children: .combine)
            HUDListFooter("Read-only OBD-II. Nothing is written to the car. No accounts or analytics. UAE speed limits are built in; the only network use is the optional speed limit lookup outside that data.")
            HUDListFooter("Speed limits © OpenStreetMap contributors (ODbL).")
        } header: { HUDListHeader("About") }
    }

    private var fillUpsNewestFirst: [FillUpSample] { model.settings.fillUps.reversed() }

    private var sourceName: String {
        switch model.settings.transport {
        case .demo(let s): "Demo: \(DemoScenarioPicker.title(s))"
        case .bluetooth: "Bluetooth"
        }
    }
}
