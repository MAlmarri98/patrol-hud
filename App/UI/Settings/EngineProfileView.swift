// EngineProfileView.swift (WP5). Gauge scale and RPM bands for the engine fitted.
import SwiftUI
import PIDDecoding
import VehicleState

struct EngineProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    private func binding(_ kp: WritableKeyPath<EngineProfile, Double>) -> Binding<Double> {
        Binding(get: { model.settings.engine[keyPath: kp] },
                set: { var s = model.settings; s.engine[keyPath: kp] = $0; model.settings = s })
    }

    var body: some View {
        Form {
            Section {
                presetButton(.petrol48); presetButton(.petrol45); presetButton(.diesel30)
            } header: { HUDListHeader("Presets") } footer: {
                HUDListFooter("Presets are approximate starting points, not manufacturer specifications. Set the values to suit your engine.")
            }
            .hudRow()
            Section {
                stepper("Gauge maximum", binding(\.gaugeMaxRPM), 3000...9000)
                stepper("Redline starts at", binding(\.redlineRPM), 2000...9000)
            } header: { HUDListHeader("Scale (rpm)") }
            .hudRow()
            Section {
                stepper("Idle band up to", binding(\.idleMaxRPM), 500...2000)
                stepper("High band from", binding(\.highMinRPM), 1500...8000)
            } header: { HUDListHeader("RPM bands (CarPlay)") } footer: {
                HUDListFooter("Used to label RPM as idle, cruise or high.")
            }
            .hudRow()
        }
        .hudList()
        .navigationTitle("Engine profile")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func presetButton(_ p: EngineProfile) -> some View {
        HUDSelectRow(title: p.name, isSelected: model.settings.engine == p) {
            var s = model.settings; s.engine = p; model.settings = s
        }
    }

    private func stepper(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        Stepper(value: value, in: range, step: 100) {
            LabeledContent {
                Text(String(format: "%.0f", value.wrappedValue)).monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            } label: {
                Text(title)
            }
        }
    }
}
