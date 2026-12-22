// DemoScenarioPicker.swift (WP5). Choose Bluetooth or a simulated scenario.
import SwiftUI
import PIDDecoding
import VehicleState

struct DemoScenarioPicker: View {
    @Environment(AppModel.self) private var model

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
                HUDSelectRow(title: "Bluetooth adapter (real car)", isSelected: model.settings.transport == .bluetooth) {
                    set(.bluetooth)
                }
            }
            .hudRow()
            Section {
                ForEach(Scenario.allCases, id: \.self) { s in
                    HUDSelectRow(title: Self.title(s), isSelected: model.settings.transport == .demo(s)) { set(.demo(s)) }
                }
            } header: { HUDListHeader("Demo scenarios") } footer: {
                HUDListFooter("Demo uses a simulated adapter. Values are not from a real car and the dashboard shows a DEMO chip.")
            }
            .hudRow()
        }
        .hudList()
        .navigationTitle("Data source")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func set(_ t: TransportChoice) {
        var s = model.settings
        s.transport = t
        model.settings = s
    }
}
