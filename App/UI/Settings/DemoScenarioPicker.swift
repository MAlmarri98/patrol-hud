// DemoScenarioPicker.swift (WP5). Choose Bluetooth or a simulated scenario.
import SwiftUI
import PIDDecoding
import VehicleState

struct DemoScenarioPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    static func title(_ s: Scenario) -> String {
        switch s {
        case .coldStart: "Cold start"
        case .idle: "Idle"
        case .driving: "Driving"
        case .overheating: "Overheating"
        case .lowVoltage: "Low voltage"
        case .disconnection: "Disconnection"
        }
    }

    var body: some View {
        List {
            Section {
                row("Bluetooth adapter (real car)", selected: model.settings.transport == .bluetooth) {
                    set(.bluetooth)
                }
            }
            Section {
                ForEach(Scenario.allCases, id: \.self) { s in
                    row(Self.title(s), selected: model.settings.transport == .demo(s)) { set(.demo(s)) }
                }
            } header: { Text("Demo scenarios") } footer: {
                Text("Demo uses a simulated adapter. Values are not from a real car and the dashboard shows a DEMO chip.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.bg)
        .navigationTitle("Data source")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(palette.textPrimary)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(palette.accent) }
            }
            .frame(minHeight: HUDTheme.minTouch)
        }
        .listRowBackground(palette.surface)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func set(_ t: TransportChoice) {
        var s = model.settings
        s.transport = t
        model.settings = s
    }
}
