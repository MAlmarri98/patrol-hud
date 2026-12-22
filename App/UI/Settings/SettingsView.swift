// SettingsView.swift (WP5). Settings root.
import SwiftUI
import PIDDecoding
import VehicleState

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @AppStorage("hud.dim") private var dim: Double = 1.0
    @AppStorage("hud.highContrast") private var highContrast = false
    @State private var showRefuel = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Data source") {
                    NavigationLink {
                        DemoScenarioPicker()
                    } label: {
                        LabeledContent("Mode", value: sourceName)
                    }
                    NavigationLink("Bluetooth adapter") { AdapterPickerView() }
                }
                Section {
                    Picker("Vehicle protocol", selection: Binding(get: { model.settings.vehicleProtocol },
                                                                  set: { var s = model.settings; s.vehicleProtocol = $0; model.settings = s })) {
                        Text("Standard OBD-II").tag(VehicleProtocol.standardOBD2)
                        Text("Nissan Consult II").tag(VehicleProtocol.nissanConsultII)
                        Text(VehicleProtocol.mercedesE63W213.displayName).tag(VehicleProtocol.mercedesE63W213)
                    }
                } footer: {
                    Text("Consult II mode: the normal OBD-II session never starts; use Diagnostics > Nissan Consult II live.")
                }
                Section {
                    NavigationLink("Thresholds") { ThresholdsView() }
                    Stepper("Consecutive samples: \(model.settings.alerts.consecutiveSamples)",
                            value: Binding(get: { model.settings.alerts.consecutiveSamples },
                                           set: { var s = model.settings; s.alerts.consecutiveSamples = $0; model.settings = s }),
                            in: 2...10)
                } header: { Text("Alerts") } footer: {
                    Text("Defaults are generic, not Nissan specifications. Adjust for your vehicle.")
                }
                Section("Display") {
                    Picker("Night mode", selection: Binding(get: { model.settings.nightMode },
                                                            set: { var s = model.settings; s.nightMode = $0; model.settings = s })) {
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
                    Toggle("Keep screen awake while driving", isOn: Binding(get: { model.settings.keepAwake },
                                                                            set: { var s = model.settings; s.keepAwake = $0; model.settings = s }))
                }
                Section {
                    Toggle("Speed limit warning", isOn: Binding(get: { model.settings.speedLimitWarningEnabled },
                                                                set: { var s = model.settings; s.speedLimitWarningEnabled = $0; model.settings = s }))
                    Picker("Tolerance", selection: Binding(get: { model.settings.speedLimitToleranceKmh },
                                                           set: { var s = model.settings; s.speedLimitToleranceKmh = $0; model.settings = s })) {
                        ForEach(AppSettings.speedLimitToleranceOptions, id: \.self) { Text("\($0) km/h").tag($0) }
                    }
                    .disabled(!model.settings.speedLimitWarningEnabled)
                } header: { Text("Speed limit warning") } footer: {
                    Text("Speed limits come from OpenStreetMap and may be missing or wrong. Verify with road signs.\nSpeed limits © OpenStreetMap contributors (ODbL).")
                }
                Section {
                HStack {
                    Text("Fill-up fuel (L)")
                    Spacer()
                    TextField("125", value: Binding(get: { model.settings.fuelCalibrationLiters },
                                                    set: { var s = model.settings; s.fuelCalibrationLiters = max($0, 1); model.settings = s }),
                              format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                }
                HStack {
                    Text("Typical range (km)")
                    Spacer()
                    TextField("620", value: Binding(get: { model.settings.fuelCalibrationKm },
                                                    set: { var s = model.settings; s.fuelCalibrationKm = max($0, 1); model.settings = s }),
                              format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                }
                Button("Reset learning", role: .destructive) { model.resetFuelLearning() }
            } header: {
                Text("Fuel economy calibration")
            } footer: {
                Text("Fuel economy is approximate. It is estimated from injector pulse width (airflow as fallback), then scaled so your long-term average matches this fill-up and the recorded ones below (after 20 km of driving). Reset learning forgets the collected data.")
            }

            Section {
                HStack {
                    Text("Tank capacity (L)")
                    Spacer()
                    TextField("125", value: Binding(get: { model.settings.fuelTankCapacityLiters },
                                                    set: { var s = model.settings; s.fuelTankCapacityLiters = max($0, 1); model.settings = s }),
                              format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                }
                Button("Refuel") { showRefuel = true }
                    .sheet(isPresented: $showRefuel) { RefuelSheet() }
                ForEach(fillUpsNewestFirst) { f in
                    LabeledContent(f.date.formatted(date: .abbreviated, time: .omitted),
                                   value: String(format: "%.1f L / %.0f km = %.1f L/100", f.liters, f.km, f.litersPer100))
                }
                .onDelete { offsets in
                    let ids = Set(offsets.map { fillUpsNewestFirst[$0].id })
                    var s = model.settings
                    s.fillUps.removeAll { ids.contains($0.id) }
                    model.settings = s
                }
            } header: {
                Text("Fuel range and fill-ups")
            } footer: {
                Text("Each full refuel after the first adds a fill-up here (liters added and km since the previous full tank). They are averaged with the calibration fill-up above. Results outside 5 to 50 L/100 km are skipped. Swipe to delete.")
            }

            Section("Vehicle") {
                    NavigationLink { EngineProfileView() } label: {
                        LabeledContent("Engine profile", value: model.settings.engine.name)
                    }
                    NavigationLink("Gauge layout") { GaugeLayoutEditor() }
                    NavigationLink("Custom PIDs") { CustomPIDListView() }
                }
                Section("About") {
                    LabeledContent("App", value: "PATROL HUD")
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ReadingFormatter.placeholder)
                    Text("Read-only OBD-II. Nothing is written to the car. No accounts or analytics. UAE speed limits are built in; the only network use is the optional speed limit lookup outside that data.")
                        .font(.footnote).foregroundStyle(palette.textSecondary)
                    Text("Speed limits © OpenStreetMap contributors (ODbL).")
                        .font(.footnote).foregroundStyle(palette.textSecondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Settings")
        }
    }

    private var fillUpsNewestFirst: [FillUpSample] { model.settings.fillUps.reversed() }

    private var sourceName: String {
        switch model.settings.transport {
        case .demo(let s): "Demo: \(DemoScenarioPicker.title(s))"
        case .bluetooth: "Bluetooth"
        }
    }
}
