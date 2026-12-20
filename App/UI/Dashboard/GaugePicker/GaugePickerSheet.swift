// GaugePickerSheet.swift (DESIGN 17.5). Sheet wrapper around GaugeLayoutEditor; reads AppModel from the environment.
import SwiftUI

struct GaugePickerSheet: View {
    var body: some View {
        NavigationStack { GaugeLayoutEditor() }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }
}
