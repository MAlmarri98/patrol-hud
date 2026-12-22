// LandscapeMainPage.swift (DESIGN 16.2, 16.3). Page 1 sideways: the dial at full height between two columns,
// each with a side gauge and its tiles. Only the tiles scroll. The top 50 pt of a column belong to its corner.
import SwiftUI
import PIDDecoding
import VehicleState

struct LandscapeMainPage<Hero: View>: View {
    var fit: LandscapeFit
    var layout: GaugeLayout
    var message: LandscapeMessage?
    var onMute: () -> Void
    var onSelect: (MetricKey) -> Void
    var onLongPress: () -> Void
    @ViewBuilder var hero: Hero

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tiles = fit.tiles(layout.strip)
        HStack(alignment: .top, spacing: LandscapeFit.heroGap) {
            column(key: layout.left, gaugeHeight: fit.leadingGaugeHeight, tiles: tiles.leading,
                   tileHeight: fit.leading.tileHeight, message: message)
                .hudAnimation(.banner, value: message?.id)
            hero
                .frame(width: fit.hero, height: fit.hero)
                .frame(height: fit.usableHeight)
                .accessibilitySortPriority(1)
            column(key: layout.right, gaugeHeight: fit.trailingGaugeHeight, tiles: tiles.trailing,
                   tileHeight: fit.trailing.tileHeight, message: nil)
        }
        .frame(width: fit.usableWidth, height: fit.usableHeight)
        .padding(.top, fit.topMargin)
        .padding(.leading, fit.leadingMargin)
        .padding(.trailing, fit.trailingMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func column(key: MetricKey, gaugeHeight: Double, tiles: [MetricKey], tileHeight: Double,
                        message: LandscapeMessage?) -> some View {
        VStack(spacing: LandscapeFit.gap) {
            SideGauge(key: key, style: .compactCard(fit, height: gaugeHeight), sweepDelay: 0.15,
                      onSelect: onSelect, onLongPress: onLongPress)
                .frame(height: gaugeHeight)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilitySortPriority(0.5)
                .overlay(alignment: .bottom) {
                    // Without tiles the gauge fills the column, so the message lies on it.
                    if tiles.isEmpty { slot(message) }
                }
            if !tiles.isEmpty {
                slot(message)
                LandscapeTiles(fit: fit, keys: tiles, tileHeight: tileHeight,
                               onSelect: onSelect, onLongPress: onLongPress)
            }
        }
        .padding(.top, LandscapeFit.cornerHeight + LandscapeFit.gap)
        .frame(width: fit.column, height: fit.usableHeight, alignment: .top)
    }

    @ViewBuilder
    private func slot(_ message: LandscapeMessage?) -> some View {
        if let message {
            LandscapeMessageSlot(message: message, onMute: onMute)
                .fixedSize(horizontal: false, vertical: true)
                .transition(HUDMotion.bannerTransition(reduceMotion: reduceMotion))
                .accessibilitySortPriority(8)
        }
    }
}

/// The tiles of one column. They scroll only when they do not fit; a fade at the bottom shows there is more.
private struct LandscapeTiles: View {
    var fit: LandscapeFit
    var keys: [MetricKey]
    var tileHeight: Double
    var onSelect: (MetricKey) -> Void
    var onLongPress: () -> Void

    @State private var hasMore = false

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: LandscapeFit.gap) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    SideGauge(key: key, style: .compactTile(fit, height: tileHeight), sweepDelay: 0.3,
                              onSelect: onSelect, onLongPress: onLongPress)
                        .frame(height: tileHeight)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { g in
            g.contentSize.height - g.contentOffset.y - g.containerSize.height > 1
        } action: { _, more in
            hasMore = more
        }
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .black.opacity(hasMore ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16)
            }
        }
    }
}
