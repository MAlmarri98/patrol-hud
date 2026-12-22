// LandscapeFitTests.swift. Sizes of the sideways Dashboard: the check values of DESIGN 16.2 and PLAN 12.6.
import Testing
@testable import VehicleState

@Suite struct LandscapeFitTests {
    struct Screen: Sendable {
        var width, height, lead, trail, bottom: Double
    }

    struct Row: Sendable {
        var screen: Screen
        var w, h, d, c, k, g, s, t: Double
        var speed, side, tile: Double
        var columns: Int
        var card, value: Double
        var scrolls = false
    }

    static let rows: [Row] = [
        Row(screen: Screen(width: 568, height: 320, lead: 0, trail: 0, bottom: 0),
            w: 552, h: 312, d: 296, c: 120, k: 162, g: 94, s: 89, t: 50, speed: 79, side: 26, tile: 26,
            columns: 2, card: 127, value: 40),
        Row(screen: Screen(width: 667, height: 375, lead: 0, trail: 0, bottom: 0),
            w: 651, h: 367, d: 367, c: 134, k: 198, g: 120, s: 117, t: 59, speed: 99, side: 35, tile: 32,
            columns: 2, card: 154, value: 49),
        Row(screen: Screen(width: 693, height: 320, lead: 47, trail: 34, bottom: 21),
            w: 604, h: 295, d: 295, c: 146, k: 188, g: 94, s: 89, t: 50, speed: 79, side: 26, tile: 26,
            columns: 2, card: 118, value: 37, scrolls: true),
        Row(screen: Screen(width: 844, height: 390, lead: 47, trail: 34, bottom: 21),
            w: 755, h: 365, d: 365, c: 187, k: 250, g: 142, s: 141, t: 51, speed: 98, side: 42, tile: 30,
            columns: 3, card: 153, value: 48),
        Row(screen: Screen(width: 844, height: 390, lead: 47, trail: 47, bottom: 21),
            w: 742, h: 365, d: 365, c: 180, k: 243, g: 142, s: 141, t: 51, speed: 98, side: 42, tile: 30,
            columns: 3, card: 153, value: 48),
        Row(screen: Screen(width: 852, height: 393, lead: 59, trail: 59, bottom: 21),
            w: 726, h: 368, d: 368, c: 171, k: 235, g: 143, s: 142, t: 52, speed: 99, side: 42, tile: 31,
            columns: 3, card: 155, value: 49),
        Row(screen: Screen(width: 956, height: 440, lead: 62, trail: 62, bottom: 21),
            w: 824, h: 415, d: 415, c: 196, k: 275, g: 165, s: 166, t: 60, speed: 112, side: 49, tile: 36,
            columns: 3, card: 178, value: 56),
    ]

    /// Every iPhone size on iOS 18 and later, with typical insets.
    static let phones: [Screen] = [
        Screen(width: 568, height: 320, lead: 0, trail: 0, bottom: 0),      // SE, zoomed
        Screen(width: 667, height: 375, lead: 0, trail: 0, bottom: 0),      // SE
        Screen(width: 812, height: 375, lead: 50, trail: 50, bottom: 21),   // 11 Pro, 12 and 13 mini
        Screen(width: 844, height: 390, lead: 47, trail: 47, bottom: 21),   // 12 to 14, 16e
        Screen(width: 852, height: 393, lead: 59, trail: 59, bottom: 21),   // 14 Pro to 16, Dynamic Island
        Screen(width: 874, height: 402, lead: 62, trail: 62, bottom: 21),   // 16 Pro, 17
        Screen(width: 896, height: 414, lead: 48, trail: 48, bottom: 21),   // XR, 11, 11 Pro Max
        Screen(width: 912, height: 420, lead: 62, trail: 62, bottom: 21),   // Air
        Screen(width: 926, height: 428, lead: 47, trail: 47, bottom: 21),   // 12 to 14 Pro Max, Plus
        Screen(width: 932, height: 430, lead: 59, trail: 59, bottom: 21),   // 14 Pro Max to 16 Plus
        Screen(width: 956, height: 440, lead: 62, trail: 62, bottom: 21),   // 16 and 17 Pro Max
    ]

    static func fit(_ s: Screen, tiles: Int = 6, largeText: Bool = false) -> LandscapeFit {
        LandscapeFit(safeWidth: s.width - s.lead - s.trail, safeHeight: s.height - s.bottom,
                     leadingInset: s.lead, trailingInset: s.trail, bottomInset: s.bottom,
                     tileCount: tiles, largeText: largeText)
    }

    static let phone844 = Screen(width: 844, height: 390, lead: 47, trail: 34, bottom: 21)

    private func checkInvariants(_ f: LandscapeFit) {
        let used = 2 * f.column + f.hero + 16
        #expect(used <= f.usableWidth && f.usableWidth - used <= 1)
        #expect(f.hero <= f.usableHeight)
        #expect(f.column >= 120)
        #expect(f.leadingGaugeHeight >= 94 && f.trailingGaugeHeight >= 94)
        #expect(f.gaugeArc <= f.column - 16)
        for (column, gauge) in [(f.leading, f.leadingGaugeHeight), (f.trailing, f.trailingGaugeHeight)] {
            guard column.tileCount > 0 else { continue }
            #expect(column.tileHeight >= 50)
            let tiles = Double(column.tileCount) * column.tileHeight + 6 * Double(column.tileCount - 1)
            #expect((50 + gauge + 6 + tiles <= f.usableHeight) == !column.scrolls())
        }
    }

    @Test(arguments: rows) func exactValues(_ r: Row) {
        let f = Self.fit(r.screen)
        #expect(f.usableWidth == r.w)
        #expect(f.usableHeight == r.h)
        #expect(f.hero == r.d)
        #expect(f.column == r.c)
        #expect(f.corner == r.k)
        #expect(f.leadingGaugeHeight == r.g)
        #expect(f.trailingGaugeHeight == r.g)
        #expect(f.gaugeArc == r.s)
        #expect(f.leading.tileHeight == r.t)
        #expect(f.trailing == f.leading)
        #expect(f.leading.tileCount == 3)
        #expect(f.speedSize == r.speed)
        #expect(f.sideValueSize == r.side)
        #expect(f.tileValueSize == r.tile)
        #expect(f.pageTwoColumns == r.columns)
        #expect(f.pageTwoCardHeight == r.card)
        #expect(f.pageTwoValueSize == r.value)
        #expect(f.leading.scrolls() == r.scrolls)
        #expect(f.trailing.scrolls() == r.scrolls)
        checkInvariants(f)
    }

    @Test(arguments: phones) func everyPhoneShowsSixTiles(_ s: Screen) {
        let f = Self.fit(s)
        #expect(!f.leading.scrolls() && !f.trailing.scrolls())
        for n in 0...10 { checkInvariants(Self.fit(s, tiles: n)) }
        // The trailing corner always holds what it promises.
        for pages in 1...2 {
            let corner = f.trailingCorner(pages: pages)
            let items = (pages == 2 ? 3 : 2) + (corner.showsCustomise ? 1 : 0)
            let width = Double(items) * 44 + Double(items - 1) * 6 + (corner.stopHasText ? 44 : 0)
            #expect(width <= f.corner)
        }
    }

    @Test func otherTypeAndMarginsAt844() {
        let f = Self.fit(Self.phone844)
        #expect([f.leadingMargin, f.trailingMargin, f.topMargin, f.bottomMargin] == [4, 4, 4, 0])
        #expect([f.speedUnitSize, f.rpmSize, f.numeralSize] == [23, 31, 18])
        #expect([f.sideUnitSize, f.sideLabelSize, f.tileUnitSize, f.tileLabelSize] == [18, 14, 15, 14])
        #expect(f.tileIsOneRow)
        #expect(f.pageTwoCardWidth == 246)
        let small = Self.fit(Self.phones[0])
        #expect([small.leadingMargin, small.trailingMargin, small.topMargin, small.bottomMargin] == [8, 8, 4, 4])
        #expect([small.sideUnitSize, small.sideLabelSize, small.tileUnitSize, small.tileLabelSize] == [13, 12, 12, 12])
        #expect(!small.tileIsOneRow)
        #expect(small.pageTwoCardWidth == 272)
    }

    @Test func fourTilesFitAt693() {
        let f = Self.fit(Self.rows[2].screen, tiles: 4)
        #expect(f.leading.tileHeight == 51 && f.trailing.tileHeight == 51)
        #expect(!f.leading.scrolls() && !f.trailing.scrolls())
    }

    @Test(arguments: [phone844, rows[2].screen]) func notchSideChangesNothing(_ s: Screen) {
        let swapped = Screen(width: s.width, height: s.height, lead: s.trail, trail: s.lead, bottom: s.bottom)
        for n in 0...9 { #expect(Self.fit(s, tiles: n) == Self.fit(swapped, tiles: n)) }
    }

    @Test func eachMarginFollowsItsOwnInset() {
        let f = Self.fit(Screen(width: 844, height: 390, lead: 47, trail: 0, bottom: 21))
        let m = Self.fit(Screen(width: 844, height: 390, lead: 0, trail: 47, bottom: 21))
        #expect(f.leadingMargin == 4 && f.trailingMargin == 8)
        #expect(m.leadingMargin == 8 && m.trailingMargin == 4)
        #expect(f.hero == m.hero && f.column == m.column && f.corner == m.corner && f.leading == m.leading)
    }

    @Test func tileCounts() {
        func f(_ n: Int) -> LandscapeFit { Self.fit(Self.phone844, tiles: n) }
        let none = f(0)
        #expect(none.leadingGaugeHeight == 315 && none.trailingGaugeHeight == 315 && none.gaugeArc == 171)
        #expect(none.leading.tileHeight == 0 && none.trailing.tileHeight == 0)
        #expect(!none.leading.scrolls() && !none.trailing.scrolls())

        let one = f(1)
        #expect(one.leadingGaugeHeight == 169 && one.trailingGaugeHeight == 315)
        #expect(one.leading.tileHeight == 140 && one.trailing.tileCount == 0)
        #expect(one.gaugeArc == LandscapeFit.arc(width: one.column, height: 169))

        let two = f(2)
        #expect(two.leadingGaugeHeight == 169 && two.trailingGaugeHeight == 169)
        #expect(two.leading.tileHeight == 140 && two.trailing.tileHeight == 140)

        #expect(f(3).leading.tileHeight == 67 && f(3).trailing.tileHeight == 140)
        #expect(f(5).leading.tileHeight == 51 && f(5).trailing.tileHeight == 80)
        #expect(f(7).leading.tileCount == 4 && f(7).trailing.tileCount == 3)
        #expect(f(7).leading.scrolls() && !f(7).trailing.scrolls())
        #expect(f(9).leading.scrolls() && f(9).trailing.scrolls())
    }

    /// Gauge, gap and message take exactly the gauge's own height, so a message never moves or hides a tile.
    @Test(arguments: phones + rows.map(\.screen)) func messageLeavesTheTilesAlone(_ s: Screen) {
        for n in 0...8 {
            let f = Self.fit(s, tiles: n)
            let plain = f.leadingGauge(hasMessage: false)
            let g = f.leadingGauge(hasMessage: true)
            #expect(plain.height == f.leadingGaugeHeight && plain.showsArc)
            #expect(g.height + LandscapeFit.gap + LandscapeFit.messageHeight == f.leadingGaugeHeight)
            #expect(g.height >= 44)
            if g.showsArc { #expect(g.height >= f.gaugeArc * 0.92 + 11) }
            // The value stays readable, and real tiles keep their type size.
            #expect(n == 0 || g.showsArc || f.tileValueSize(height: g.height) >= 20)
            #expect(f.tileValueSize(height: f.leading.tileHeight) == f.tileValueSize)
        }
    }

    @Test func messageShrinksTheGaugeAt844() {
        let six = Self.fit(Self.phone844).leadingGauge(hasMessage: true)
        #expect(six.height == 92 && !six.showsArc)
        let none = Self.fit(Self.phone844, tiles: 0).leadingGauge(hasMessage: true)
        #expect(none.height == 265 && none.showsArc)
    }

    @Test func trailingCorner() {
        func corner(_ width: Double, _ pages: Int) -> [Bool] {
            let row = Self.rows.first { $0.screen.width == width }!
            let c = Self.fit(row.screen).trailingCorner(pages: pages)
            return [c.stopHasText, c.showsCustomise]
        }
        for w in [844.0, 956] { #expect(corner(w, 2) == [true, true]) }
        for w in [667.0, 852] { #expect(corner(w, 2) == [false, true]) }
        for w in [568.0, 693] { #expect(corner(w, 2) == [false, false]) }
        for w in [844.0, 667, 693] { #expect(corner(w, 1) == [true, true]) }
        #expect(corner(568, 1) == [false, true])
    }

    @Test func largeText() {
        let f = Self.fit(Self.phone844, largeText: true)
        #expect(f.leadingGaugeHeight == 142)
        #expect(f.leading.tileHeight == 80 && f.trailing.tileHeight == 80)
        #expect(f.leading.scrolls() && f.trailing.scrolls())
        #expect(!f.tileIsOneRow)
        #expect(f.pageTwoColumns == 1 && f.pageTwoCardWidth == 755)
    }

    @Test func tilesAlternate() {
        let split = Self.fit(Self.phone844, tiles: 5).tiles([1, 2, 3, 4, 5])
        #expect(split.leading == [1, 3, 5] && split.trailing == [2, 4])
        let empty = Self.fit(Self.phone844, tiles: 0).tiles([Int]())
        #expect(empty.leading.isEmpty && empty.trailing.isEmpty)
    }

    @Test func degenerateSizesAreNeverNegative() {
        for (w, h) in [(0.0, 0.0), (100, 50), (300, 100), (50, 900), (.infinity, .infinity), (.nan, .nan)] {
            for n in [-1, 0, 1, 6, 20] {
                for large in [false, true] {
                    let f = LandscapeFit(safeWidth: w, safeHeight: h, leadingInset: 0, trailingInset: 0,
                                         bottomInset: 0, tileCount: n, largeText: large)
                    let sizes = [f.usableWidth, f.usableHeight, f.hero, f.column, f.corner, f.gaugeArc,
                                 f.leadingGaugeHeight, f.trailingGaugeHeight,
                                 f.leading.tileHeight, f.leading.tileArea, f.trailing.tileHeight, f.trailing.tileArea,
                                 f.speedSize, f.speedUnitSize, f.rpmSize, f.numeralSize,
                                 f.sideValueSize, f.sideUnitSize, f.tileValueSize,
                                 f.pageTwoCardWidth, f.pageTwoCardHeight, f.pageTwoValueSize]
                    #expect(sizes.allSatisfy { $0 >= 0 && $0.isFinite })
                }
            }
        }
        #expect(LandscapeFit.arc(width: 0, height: 0) == 0)
    }
}
