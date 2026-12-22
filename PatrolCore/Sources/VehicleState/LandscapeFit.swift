// LandscapeFit.swift. Sizes of the sideways Dashboard (DESIGN 16.2 and 16.8, PLAN 12.4). Pure arithmetic, no UI.
import Foundation

public struct LandscapeFit: Equatable, Sendable {
    public struct Column: Equatable, Sendable {
        public let tileCount: Int
        /// 0 without tiles.
        public let tileHeight: Double
        /// Visible height below the gauge. A message never takes any of it.
        public let tileArea: Double

        /// False = the tiles are shown in full, without a scroll view.
        public func scrolls() -> Bool {
            guard tileCount > 0 else { return false }
            let tiles = Double(tileCount) * tileHeight + LandscapeFit.gap * Double(tileCount - 1)
            return tiles > tileArea
        }
    }

    /// The leading side gauge. It gives up height to a message, so the tiles below never move.
    public struct Gauge: Equatable, Sendable {
        public let height: Double
        /// False = too low for the arc: drawn like a tile (label, value, scale).
        public let showsArc: Bool

        public init(height: Double, showsArc: Bool) {
            self.height = height
            self.showsArc = showsArc
        }
    }

    public struct TrailingCorner: Equatable, Sendable {
        public let stopHasText, showsCustomise: Bool
    }

    /// Height of the message under the leading side gauge.
    public static let messageHeight = 44.0
    public static let cornerHeight = 44.0, gap = 6.0, heroGap = 8.0, pageTwoTop = 50.0, pageTwoGap = 8.0

    private static let minimumColumn = 120.0, minimumGauge = 94.0, minimumTile = 50.0, largeTextTile = 80.0
    private static let wideColumn = 160.0
    /// Tiles per column that are sized to fit; further ones scroll.
    private static let fittedRows = 3

    public let leadingMargin, trailingMargin, topMargin, bottomMargin: Double
    public let usableWidth, usableHeight: Double
    /// Dial side, side column width and the width a corner may use without touching the dial.
    public let hero, column, corner: Double
    /// Side of the square gauge arc, the same in both columns.
    public let gaugeArc: Double
    public let leadingGaugeHeight, trailingGaugeHeight: Double
    public let leading, trailing: Column
    public let speedSize, speedUnitSize, rpmSize, numeralSize: Double
    public let sideValueSize, sideUnitSize, sideLabelSize: Double
    public let tileValueSize, tileUnitSize, tileLabelSize: Double
    /// Label beside the value; otherwise the label is above it.
    public let tileIsOneRow: Bool
    public let pageTwoColumns: Int
    /// `pageTwoCardWidth` is the width of one grid column.
    public let pageTwoCardWidth, pageTwoCardHeight, pageTwoValueSize: Double

    /// - Parameters:
    ///   - safeWidth: width without the insets; the insets only choose the margins.
    ///   - largeText: accessibility text sizes (accessibility1 and up).
    public init(safeWidth: Double, safeHeight: Double, leadingInset: Double, trailingInset: Double,
                bottomInset: Double, tileCount: Int, largeText: Bool = false) {
        let gap = Self.gap
        leadingMargin = leadingInset >= 16 ? 4 : 8
        trailingMargin = trailingInset >= 16 ? 4 : 8
        topMargin = 4
        bottomMargin = bottomInset >= 16 ? 0 : 4
        let w = safeWidth.isFinite ? max(0, safeWidth - leadingMargin - trailingMargin) : 0
        let h = safeHeight.isFinite ? max(0, safeHeight - topMargin - bottomMargin) : 0
        usableWidth = w
        usableHeight = h

        let d = Self.whole(min(h, w - 2 * Self.heroGap - 2 * Self.minimumColumn))
        let c = Self.whole((w - 2 * Self.heroGap - d) / 2)
        hero = d
        column = c
        // The dial curves away from the corner: extra width is where its edge is 44 pt below its top.
        let radius = d / 2
        let below = max(0, radius - Self.cornerHeight)
        corner = Self.whole(below > 0 ? c + radius - (radius * radius - below * below).squareRoot() : c)

        // Column: corner, gap, gauge, then (gap, tile) per tile. The longer (leading) column sets the sizes.
        let count = max(0, tileCount)
        let leadingCount = (count + 1) / 2
        let trailingCount = count / 2
        let rows = min(leadingCount, Self.fittedRows)
        let fullGauge = max(0, h - Self.cornerHeight - gap)
        var gauge = Self.whole(fullGauge)
        var tile = 0.0
        var tileArea = 0.0
        if rows > 0 {
            let space = max(0, fullGauge - gap)
            let gaps = gap * Double(rows - 1)
            let share = [0.70, 0.55, 0.46][rows - 1]
            gauge = Self.whole(min(space * share, (c - 16) * 0.92 + 12))
            tile = Self.whole((space - gauge - gaps) / Double(rows))
            if tile < Self.minimumTile {
                gauge = Self.whole(min(space, max(Self.minimumGauge, space - Self.minimumTile * Double(rows) - gaps)))
                tile = max(Self.minimumTile, Self.whole((space - gauge - gaps) / Double(rows)))
            }
            if largeText { tile = max(Self.largeTextTile, tile) }
            tileArea = space - gauge
        }
        func makeColumn(_ n: Int) -> Column {
            guard n > 0 else { return Column(tileCount: 0, tileHeight: 0, tileArea: 0) }
            // Fewer tiles than the other column: stretch them to fill the same space.
            let stretched = Self.whole((tileArea - gap * Double(n - 1)) / Double(n))
            return Column(tileCount: n, tileHeight: n <= Self.fittedRows ? max(tile, stretched) : tile,
                          tileArea: tileArea)
        }
        leading = makeColumn(leadingCount)
        trailing = makeColumn(trailingCount)
        leadingGaugeHeight = gauge
        trailingGaugeHeight = trailingCount > 0 ? gauge : Self.whole(fullGauge)
        let s = Self.arc(width: c, height: gauge)
        gaugeArc = s

        speedSize = Self.whole(0.27 * d)
        speedUnitSize = Self.whole(0.065 * d)
        rpmSize = Self.whole(0.085 * d)
        numeralSize = Self.whole(0.05 * d)
        let wide = c >= Self.wideColumn
        sideValueSize = Self.whole(0.30 * s)
        sideUnitSize = Self.whole(max(0.13 * s, 13))
        sideLabelSize = wide ? 14 : 12
        let oneRow = wide && !largeText
        tileIsOneRow = oneRow
        tileValueSize = Self.tileValueSize(height: tile, oneRow: oneRow)
        tileUnitSize = wide ? 15 : 12
        tileLabelSize = wide ? 14 : 12

        let columns = largeText ? 1 : Int(min(max(Self.whole((w + Self.pageTwoGap) / 236), 2), 3))
        pageTwoColumns = columns
        pageTwoCardWidth = Self.whole((w - Self.pageTwoGap * Double(columns - 1)) / Double(columns))
        let card = Self.whole((h - Self.pageTwoTop - Self.pageTwoGap) / 2)
        pageTwoCardHeight = card
        pageTwoValueSize = Self.whole(min(0.32 * card, 56))
    }

    /// What fits in the trailing corner: page (two pages only), Customise, rotate, Start/Stop.
    /// The Start/Stop text goes first, then Customise moves to the Menu.
    public func trailingCorner(pages: Int) -> TrailingCorner {
        let item = Self.cornerHeight
        let icons = pages > 1 ? 4.0 : 3.0
        let iconsOnly = icons * item + (icons - 1) * Self.gap
        return TrailingCorner(stopHasText: iconsOnly + item <= corner, showsCustomise: iconsOnly <= corner)
    }

    public func leadingGauge(hasMessage: Bool) -> Gauge {
        guard hasMessage else { return Gauge(height: leadingGaugeHeight, showsArc: true) }
        let height = max(0, leadingGaugeHeight - Self.messageHeight - Self.gap)
        return Gauge(height: height, showsArc: Self.arc(width: column, height: height) >= gaugeArc)
    }

    /// Value size for one tile. Lower than `tileValueSize` only when the tile is lower than the others.
    public func tileValueSize(height: Double) -> Double {
        min(tileValueSize, Self.tileValueSize(height: height, oneRow: tileIsOneRow))
    }

    private static func tileValueSize(height: Double, oneRow: Bool) -> Double {
        whole(oneRow ? min(0.60 * height, 48) : min(height - 24, 32))
    }

    /// Side of the gauge arc inside a card of this size. Also used by the round gauges of page 2.
    public static func arc(width: Double, height: Double) -> Double {
        whole(min((height - 12) / 0.92, width - 16))
    }

    /// Alternates: first tile leading, second trailing, and so on.
    public func tiles<T>(_ all: [T]) -> (leading: [T], trailing: [T]) {
        var result: (leading: [T], trailing: [T]) = ([], [])
        for (i, tile) in all.enumerated() {
            if i.isMultiple(of: 2) { result.leading.append(tile) } else { result.trailing.append(tile) }
        }
        return result
    }

    /// Rounds down to whole points, never negative. The tolerance absorbs binary error such as 0.3 x 10.
    private static func whole(_ v: Double) -> Double {
        max(0, (v + 1e-9).rounded(.down))
    }
}
