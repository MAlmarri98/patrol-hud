// SecondaryStrip.swift (WP5). Smaller gauges from the user's layout (up to 6), grid with fixed column count.
import SwiftUI
import PIDDecoding

struct SecondaryStrip: View {
    var keys: [MetricKey]
    var columns: Int = 3
    var onSelect: (MetricKey) -> Void = { _ in }

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: HUDTheme.gap), count: max(columns, 1))
        LazyVGrid(columns: cols, spacing: HUDTheme.gap) {
            ForEach(keys, id: \.self) { key in
                SideGauge(key: key, style: .strip, sweepDelay: 0.3, onSelect: onSelect)
                    .hudCard(padding: 8)
            }
        }
    }
}
