import Testing
@testable import VehicleState

@Suite struct HeroCollapseTests {
    @Test func offsetAtBaselineIsZero() {
        #expect(HeroCollapse.progress(offset: 0, baseline: 0, distance: 200) == 0)
        #expect(HeroCollapse.progress(offset: -59, baseline: -59, distance: 200) == 0)
    }
    @Test func overscrollIsZero() {
        #expect(HeroCollapse.progress(offset: -80, baseline: -59, distance: 200) == 0)
    }
    @Test func zeroOrNegativeDistanceIsZero() {
        #expect(HeroCollapse.progress(offset: 500, baseline: 0, distance: 0) == 0)
        #expect(HeroCollapse.progress(offset: 500, baseline: 0, distance: -10) == 0)
    }
    @Test func pastThresholdClampsToOne() {
        #expect(HeroCollapse.progress(offset: 100, baseline: 0, distance: 200) == 0.5)
        #expect(HeroCollapse.progress(offset: 900, baseline: 0, distance: 200) == 1)
    }
    @Test func nanIsZero() {
        #expect(HeroCollapse.progress(offset: .nan, baseline: 0, distance: 200) == 0)
        #expect(HeroCollapse.progress(offset: 50, baseline: .nan, distance: 200) == 0)
        #expect(HeroCollapse.progress(offset: 50, baseline: 0, distance: .nan) == 0)
        #expect(HeroCollapse.progress(offset: .infinity, baseline: 0, distance: 200) == 0)
    }
    @Test func distanceHasFloor() {
        #expect(HeroCollapse.distance(heroSize: 0) == 120)
        #expect(HeroCollapse.distance(heroSize: .nan) == 120)
        #expect(HeroCollapse.distance(heroSize: 400) == 240)
    }
    @Test func baselineNeverExceedsObservedOffset() {
        // Inset reported wrongly as 0 while content actually rests at -59: baseline follows the lower value.
        let b = HeroCollapse.baseline(current: nil, offset: -59, restingOffset: 0)
        #expect(b == -59)
        #expect(HeroCollapse.progress(offset: -59, baseline: b, distance: 200) == 0)
        #expect(HeroCollapse.baseline(current: -59, offset: 100, restingOffset: 0) == -59)
    }
    @Test func headerHiddenAtTopAndOverscroll() {
        #expect(!HeroCollapse.headerVisible(progress: 0, wasVisible: false))
        #expect(!HeroCollapse.headerVisible(progress: 0, wasVisible: true))
        let overscroll = HeroCollapse.progress(offset: -90, baseline: -59, distance: 200)
        #expect(!HeroCollapse.headerVisible(progress: overscroll, wasVisible: true))
    }
    @Test func headerShownOncePastThresholdBeforeFullCollapse() {
        #expect(HeroCollapse.headerVisible(progress: 0.5, wasVisible: false))
        #expect(HeroCollapse.headerVisible(progress: 0.8, wasVisible: false))
        #expect(HeroCollapse.headerVisible(progress: 1, wasVisible: false))
    }
    @Test func headerHysteresisBetweenThresholds() {
        #expect(!HeroCollapse.headerVisible(progress: 0.4, wasVisible: false))
        #expect(HeroCollapse.headerVisible(progress: 0.4, wasVisible: true))
        #expect(!HeroCollapse.headerVisible(progress: 0.3, wasVisible: true))
        // Sweep up then down: no flicker, hides only below hideAt.
        var v = false
        var seq: [Bool] = []
        for p in stride(from: 0.0, through: 1.0, by: 0.1) { v = HeroCollapse.headerVisible(progress: p, wasVisible: v); seq.append(v) }
        for p in stride(from: 1.0, through: 0.0, by: -0.1) { v = HeroCollapse.headerVisible(progress: p, wasVisible: v); seq.append(v) }
        #expect(seq.first == false && seq.last == false)
        #expect(seq.contains(true))
    }
    @Test func headerNonFiniteHidden() {
        #expect(!HeroCollapse.headerVisible(progress: .nan, wasVisible: true))
        #expect(!HeroCollapse.headerVisible(progress: .infinity, wasVisible: true))
    }
    @Test func scrollDownThenBackToTopIsExactlyZero() {
        var base: Double? = nil
        for off in [-59.0, -40, 0, 150, 300, 150, 0, -59] {
            base = HeroCollapse.baseline(current: base, offset: off, restingOffset: -59)
        }
        #expect(base == -59)
        let p = HeroCollapse.progress(offset: -59, baseline: base!, distance: 240)
        #expect(p == 0)
        #expect(HeroCollapse.heroBlur(progress: p) == 0)
        #expect(HeroCollapse.heroOpacity(progress: p) == 1)
        #expect(HeroCollapse.heroScale(progress: p) == 1)
    }
    @Test func bounceOverscrollDoesNotSinkBaseline() {
        var base: Double? = HeroCollapse.baseline(current: nil, offset: -59, restingOffset: -59)
        for off in [-59.0, 100, -59, -95, -110, -80, -59] {
            base = HeroCollapse.baseline(current: base, offset: off, restingOffset: -59)
            #expect(base == -59)
        }
        #expect(HeroCollapse.progress(offset: -59, baseline: base!, distance: 240) == 0)
        #expect(HeroCollapse.progress(offset: -110, baseline: base!, distance: 240) == 0)
    }
    @Test func tinyProgressSnapsToZero() {
        #expect(HeroCollapse.progress(offset: 3, baseline: 0, distance: 240) == 0)
        #expect(HeroCollapse.progress(offset: 24, baseline: 0, distance: 240) == 0.1)
        #expect(HeroCollapse.heroBlur(progress: 0.01) == 0)
        #expect(HeroCollapse.heroOpacity(progress: 0.01) == 1)
        #expect(HeroCollapse.heroScale(progress: .nan) == 1)
        #expect(HeroCollapse.heroBlur(progress: 1) == 6)
    }
}
