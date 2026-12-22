// LandscapeMainPage.swift (DESIGN 16.2, 16.3). Page 1 sideways: the dial at full height between two columns,
// each with a side gauge and its tiles. A message shrinks the gauge, never the tiles. The top 50 pt of a column belong to its corner.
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
            column(key: layout.left, gauge: fit.leadingGauge(hasMessage: message != nil), tiles: tiles.leading,
                   column: fit.leading, message: message)
                .hudAnimation(.banner, value: message?.id)
            hero
                .frame(width: fit.hero, height: fit.hero)
                .frame(height: fit.usableHeight)
                .accessibilitySortPriority(1)
            column(key: layout.right, gauge: .init(height: fit.trailingGaugeHeight, showsArc: true), tiles: tiles.trailing,
                   column: fit.trailing, message: nil)
        }
        .frame(width: fit.usableWidth, height: fit.usableHeight)
        .padding(.top, fit.topMargin)
        .padding(.leading, fit.leadingMargin)
        .padding(.trailing, fit.trailingMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func column(key: MetricKey, gauge: LandscapeFit.Gauge, tiles: [MetricKey], column: LandscapeFit.Column,
                        message: LandscapeMessage?) -> some View {
        VStack(spacing: LandscapeFit.gap) {
            SideGauge(key: key,
                      style: gauge.showsArc ? .compactCard(fit, height: gauge.height) : .compactTile(fit, height: gauge.height),
                      sweepDelay: 0.15, onSelect: onSelect, onLongPress: onLongPress)
                .frame(height: gauge.height)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilitySortPriority(0.5)
            if let message {
                LandscapeMessageSlot(message: message, onMute: onMute, compact: true)
                    .frame(height: LandscapeFit.messageHeight)
                    .transition(HUDMotion.bannerTransition(reduceMotion: reduceMotion))
                    .accessibilitySortPriority(8)
            }
            if !tiles.isEmpty {
                LandscapeTiles(fit: fit, keys: tiles, column: column, onSelect: onSelect, onLongPress: onLongPress)
            }
        }
        .padding(.top, LandscapeFit.cornerHeight + LandscapeFit.gap)
        .frame(width: fit.column, height: fit.usableHeight, alignment: .top)
    }
}

/// The tiles of one column. A scroll view only when they cannot fit: sideways it may still reserve or blur
/// the place of the hidden tab bar, which would hide the lowest tile.
private struct LandscapeTiles: View {
    var fit: LandscapeFit
    var keys: [MetricKey]
    var column: LandscapeFit.Column
    var onSelect: (MetricKey) -> Void
    var onLongPress: () -> Void

    @Environment(\.hudPalette) private var palette
    @State private var hasMore = false

    var body: some View {
        if column.scrolls() {
            ScrollView(.vertical) { stack }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .contentMargins(.vertical, 0, for: .scrollContent)
                .scrollEdgeEffectHidden(true, for: .all)
                // Cut at the frame, not at a safe area inside it.
                .scrollClipDisabled()
                .clipped()
                .onScrollGeometryChange(for: Bool.self) { g in
                    g.contentSize.height - g.visibleRect.maxY > 1
                } action: { _, more in
                    hasMore = more
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [palette.bg.opacity(0), palette.bg], startPoint: .top, endPoint: .bottom)
                        .frame(height: 16)
                        .opacity(hasMore ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else {
            stack
        }
    }

    private var stack: some View {
        VStack(spacing: LandscapeFit.gap) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                SideGauge(key: key, style: .compactTile(fit, height: column.tileHeight), sweepDelay: 0.3,
                          onSelect: onSelect, onLongPress: onLongPress)
                    .frame(height: column.tileHeight)
            }
        }
    }
}
