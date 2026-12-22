// GaugePickerSheet.swift (DESIGN 17.5). Sheet wrapper around GaugeLayoutEditor; reads AppModel from the environment.
import SwiftUI
import VehicleState

struct GaugePickerSheet: View {
    /// Adds the second dashboard page if needed and shows it.
    var onOpenPage: () -> Void = {}
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            GaugeLayoutEditor()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Button(model.extraPage == nil ? "Add a second page" : "Go to My page",
                           systemImage: "plus.rectangle.on.rectangle", action: onOpenPage)
                        .buttonStyle(HUDSecondaryButtonStyle(fillsWidth: true))
                        .hudPinnedBar()
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
