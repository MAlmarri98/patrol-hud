// GaugeLayoutEditor.swift (WP5, DESIGN 17.5). Gauge picker content: flank cards, reorderable tiles with toggles,
// available / custom / unsupported sections. Every change is written to model.settings.layout immediately.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct GaugeLayoutEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hudPalette) private var palette
    @State private var confirmReset = false

    var body: some View {
        let settings = model.settings
        // Consult II mode offers ONLY the values this car provides (ConsultLayout.pickerKeys); unconfirmed ones
        // say "(unconfirmed)" in their name. OBD-only metrics are not listed. The session polls what the layout uses.
        let consult = settings.usesConsultSession
        let consultKeys: [MetricKey]? = consult ? ConsultLayout.pickerKeys : nil
        let sections = GaugePickerLogic.sections(supported: consult ? ConsultIIMetrics.supported : model.diagnostics.supported,
                                                 customPIDs: consult ? [] : settings.session.customPIDs,
                                                 layout: settings.layout,
                                                 consultKeys: consultKeys)
        List {
            Section {
                flankPicker("Left card", selection: settings.layout.left) { apply(GaugePickerLogic.settingLeft($0, in: model.settings.layout)) }
                flankPicker("Right card", selection: settings.layout.right) { apply(GaugePickerLogic.settingRight($0, in: model.settings.layout)) }
            } header: { header("Flank cards") }

            Section {
                if sections.onDashboard.isEmpty {
                    Text("No secondary gauges. Turn some on below.")
                        .font(.footnote).foregroundStyle(palette.textSecondary)
                        .listRowBackground(palette.surface)
                }
                ForEach(sections.onDashboard) { row in gaugeRow(row, isOn: true) }
                    .onMove { from, to in apply(GaugePickerLogic.moving(model.settings.layout, from: from, to: to)) }
            } header: {
                header("On dashboard", detail: "\(sections.onDashboard.count) of \(GaugePickerLogic.maxStrip)")
            } footer: {
                if sections.isFull { Text("Remove a gauge to add another (6 max)") }
            }

            if !sections.available.isEmpty {
                Section {
                    ForEach(sections.available) { row in gaugeRow(row, isOn: false) }
                } header: { header("Available") } footer: {
                    if !sections.capabilitiesKnown { Text("Vehicle capabilities load after connecting") }
                }
            } else if !sections.capabilitiesKnown {
                Section {} footer: { Text("Vehicle capabilities load after connecting") }
            }

            if !sections.custom.isEmpty {
                Section {
                    ForEach(sections.custom) { row in gaugeRow(row, isOn: false) }
                } header: { header(consult ? "Consult II values" : "Custom PIDs") }
            }

            if !sections.unsupported.isEmpty {
                Section {
                    ForEach(sections.unsupported) { row in gaugeRow(row, isOn: false) }
                } header: { header("Not supported by this vehicle") }
            }

            Section {
                Button("Reset to default layout", role: .destructive) { confirmReset = true }
                    .listRowBackground(palette.surface)
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .background(palette.bg)
        .navigationTitle("Gauges")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .confirmationDialog("Reset the gauge layout?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset layout", role: .destructive) { apply(model.settings.usesConsultSession ? ConsultLayout.default : GaugeLayout.default) }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Rows

    private func header(_ title: String, detail: String? = nil) -> some View {
        HUDSectionHeader(title, detail: detail).textCase(nil)
    }

    @ViewBuilder
    private func gaugeRow(_ row: GaugePickerRow, isOn: Bool) -> some View {
        let info = MetricInfo.info(for: row.key, settings: model.settings)
        let toggle = Binding<Bool>(
            get: { isOn },
            set: { on in
                let layout = model.settings.layout
                apply(on ? GaugePickerLogic.adding(row.key, to: layout) : GaugePickerLogic.removing(row.key, from: layout))
            })
        Toggle(isOn: toggle) {
            HStack(spacing: 12) {
                Image(systemName: Self.symbol(for: row.key))
                    .foregroundStyle(row.isSupported ? palette.accent : palette.stale)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.name)
                        .foregroundStyle(row.isSupported ? palette.textPrimary : palette.stale)
                    if !row.isSupported {
                        Text("Not supported by this vehicle").font(.caption).foregroundStyle(palette.stale)
                    } else if !info.unit.isEmpty {
                        GaugeRowValue(info: info)
                    }
                }
            }
        }
        .disabled(!isOn && (!row.isSupported || !row.isToggleEnabled)) // tiles already on can always be removed
        .frame(minHeight: HUDTheme.minTouch)
        .listRowBackground(palette.surface)
        .listRowSeparatorTint(palette.hairline)
        .accessibilityElement(children: .combine)
        .accessibilityHint(row.isSupported ? "" : "Not supported by this vehicle, dimmed")
    }

    private func flankPicker(_ title: String, selection: MetricKey, set: @escaping (MetricKey) -> Void) -> some View {
        let consult = model.settings.usesConsultSession
        let supported = consult ? ConsultIIMetrics.supported : model.diagnostics.supported
        let options: [MetricKey] = GaugePickerLogic.flankOptions(consultKeys: consult ? ConsultLayout.pickerKeys : nil,
                                                                 customPIDs: model.settings.session.customPIDs,
                                                                 selection: selection)
        return Picker(title, selection: Binding(get: { selection }, set: set)) {
            ForEach(options, id: \.self) { key in
                let info = MetricInfo.info(for: key, settings: model.settings)
                let ok = GaugePickerLogic.isSupported(key, supported: supported)
                Text(ok || key == selection ? info.name : "\(info.name) (not supported)").tag(key)
            }
        }
        .listRowBackground(palette.surface)
        .listRowSeparatorTint(palette.hairline)
    }

    private static func symbol(for key: MetricKey) -> String {
        guard case .standard(let id) = key else { return "waveform.path.ecg" }
        switch id {
        case .rpm, .boost: return "gauge.with.dots.needle.67percent"
        case .coolant: return "thermometer.medium"
        case .speed: return "speedometer"
        case .voltage: return "minus.plus.batteryblock"
        case .load: return "engine.combustion"
        case .throttle: return "pedal.accelerator"
        case .intakeTemp, .maf: return "wind"
        case .timing: return "timer"
        case .stft1, .ltft1: return "fuelpump"
        case .oilTemp: return "oilcan"
        case .baro: return "barometer"
        }
    }

    private func apply(_ layout: GaugeLayout) {
        guard layout != model.settings.layout else { return }
        var s = model.settings
        s.layout = layout
        model.settings = s
    }
}

/// Current value under a gauge name; the unit alone when there is no fresh sample.
/// Its own view, so live samples redraw this text and not the whole list.
private struct GaugeRowValue: View {
    var info: MetricInfo
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    var body: some View {
        let reading = model.snapshot.reading(info.key)
        let text = info.text(reading)
        let isLive = reading.status == .fresh && text != ReadingFormatter.placeholder
        Text(isLive ? "\(text) \(info.unit)" : info.unit)
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(palette.textSecondary)
            .accessibilityLabel(info.unit)
    }
}
