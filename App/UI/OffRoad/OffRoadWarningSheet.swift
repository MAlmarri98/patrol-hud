// OffRoadWarningSheet.swift. Optional tilt warning, off by default. The angles are the user's own choice.
import SwiftUI
import VehicleState

struct OffRoadWarningSheet: View {
    @Bindable var sensors: PhoneSensors
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hudPalette) private var palette

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Warn at an angle", isOn: $sensors.warning.enabled).tint(palette.accent)
                    if sensors.warning.enabled {
                        stepper("Roll", value: $sensors.warning.roll)
                        stepper("Pitch", value: $sensors.warning.pitch)
                    }
                } footer: {
                    HUDListFooter("You choose this number. It is not your vehicle's safe limit.")
                }
                .hudRow()
            }
            .hudList()
            .navigationTitle("Warning angle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func stepper(_ title: String, value: Binding<Double>) -> some View {
        Stepper(value: value, in: TiltWarning.range, step: TiltWarning.step) {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                Text("\(Int(value.wrappedValue))\u{00B0}").monospacedDigit().foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(value.wrappedValue)) degrees")
    }
}
