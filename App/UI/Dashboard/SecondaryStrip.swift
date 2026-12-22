// SecondaryStrip.swift (WP5, DESIGN.md sec. 17.3). Secondary tiles from the user's layout (up to 6) in an adaptive grid.
import SwiftUI
import PIDDecoding
import ELM327

struct SecondaryStrip: View {
    var keys: [MetricKey]
    /// Maximum columns (3 portrait, 2 landscape). Adaptive grid never goes below 104 pt per tile.
    var columns: Int = 3
    var regular: Bool = false
    var onSelect: (MetricKey) -> Void = { _ in }
    var onLongPress: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let cols = columnCount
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

    /// Accessibility Dynamic Type drops one column (3 -> 2 -> 1).
    private var columnCount: Int {
        var c = max(columns, 1)
        if typeSize >= .accessibility3 { c = 1 }
        else if typeSize >= .accessibility1 { c = min(c, 2) }
        return c
    }
}
