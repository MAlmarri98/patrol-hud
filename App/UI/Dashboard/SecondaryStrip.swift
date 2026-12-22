// SecondaryStrip.swift (WP5, DESIGN.md sec. 7). Secondary tiles from the user's layout (up to 6) in an adaptive grid.
import SwiftUI
import PIDDecoding
import ELM327

struct SecondaryStrip: View {
    var keys: [MetricKey]
    /// Maximum columns (3 portrait, 2 landscape). Accessibility Dynamic Type drops to 2, then 1.
    var columns: Int = 3
    var regular: Bool = false
    var onSelect: (MetricKey) -> Void = { _ in }
    var onLongPress: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let cols = HUDTheme.columns(max(columns, 1), for: typeSize)
        let grid = Array(repeating: GridItem(.flexible(), spacing: HUDTheme.gap, alignment: .top), count: cols)
        let fuelKey = ConsultIIMetrics.fuelEconomy.key
        let rangeKey = ConsultIIMetrics.fuelRange.key
        VStack(spacing: HUDTheme.gap) {
            LazyVGrid(columns: grid, spacing: HUDTheme.gap) {
                ForEach(keys.filter { $0 != fuelKey && $0 != rangeKey }, id: \.self) { key in
                    SideGauge(key: key, style: .tile, sweepDelay: 0.3, regular: regular,
                              onSelect: onSelect, onLongPress: onLongPress)
                }
            }
            if keys.contains(fuelKey) { FuelEconomyCard() }
            if keys.contains(rangeKey) { FuelRangeCard() }
        }
    }
}
