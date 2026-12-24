import 'package:app/core/vehicle/hero_collapse.dart';
import 'package:flutter_test/flutter_test.dart';

double p(double offset, double baseline, double distance) =>
    HeroCollapse.progress(
        offset: offset, baseline: baseline, distance: distance);

bool header(double progress, bool was) =>
    HeroCollapse.headerVisible(progress: progress, wasVisible: was);

void main() {
  test('offsetAtBaselineIsZero', () {
    expect(p(0, 0, 200), 0);
    expect(p(-59, -59, 200), 0);
  });
  test('overscrollIsZero', () => expect(p(-80, -59, 200), 0));
  test('zeroOrNegativeDistanceIsZero', () {
    expect(p(500, 0, 0), 0);
    expect(p(500, 0, -10), 0);
  });
  test('pastThresholdClampsToOne', () {
    expect(p(100, 0, 200), 0.5);
    expect(p(900, 0, 200), 1);
  });
  test('nanIsZero', () {
    expect(p(double.nan, 0, 200), 0);
    expect(p(50, double.nan, 200), 0);
    expect(p(50, 0, double.nan), 0);
    expect(p(double.infinity, 0, 200), 0);
  });
  test('distanceHasFloor', () {
    expect(HeroCollapse.distance(heroSize: 0), 120);
    expect(HeroCollapse.distance(heroSize: double.nan), 120);
    expect(HeroCollapse.distance(heroSize: 400), 240);
  });
  test('baselineNeverExceedsObservedOffset', () {
    final double b =
        HeroCollapse.baseline(current: null, offset: -59, restingOffset: 0);
    expect(b, -59);
    expect(p(-59, b, 200), 0);
    expect(HeroCollapse.baseline(current: -59, offset: 100, restingOffset: 0),
        -59);
  });
  test('headerHiddenAtTopAndOverscroll', () {
    expect(header(0, false), isFalse);
    expect(header(0, true), isFalse);
    expect(header(p(-90, -59, 200), true), isFalse);
  });
  test('headerShownOncePastThresholdBeforeFullCollapse', () {
    expect(header(0.5, false), isTrue);
    expect(header(0.8, false), isTrue);
    expect(header(1, false), isTrue);
  });
  test('headerHysteresisBetweenThresholds', () {
    expect(header(0.4, false), isFalse);
    expect(header(0.4, true), isTrue);
    expect(header(0.3, true), isFalse);
    bool v = false;
    final List<bool> seq = <bool>[];
    for (int i = 0; i <= 10; i++) {
      v = header(i / 10, v);
      seq.add(v);
    }
    for (int i = 10; i >= 0; i--) {
      v = header(i / 10, v);
      seq.add(v);
    }
    expect(seq.first, isFalse);
    expect(seq.last, isFalse);
    expect(seq.contains(true), isTrue);
  });
  test('headerNonFiniteHidden', () {
    expect(header(double.nan, true), isFalse);
    expect(header(double.infinity, true), isFalse);
  });
  test('scrollDownThenBackToTopIsExactlyZero', () {
    double base = HeroCollapse.baseline(
        current: null, offset: -59, restingOffset: -59);
    for (final double off in <double>[-40, 0, 150, 300, 150, 0, -59]) {
      base = HeroCollapse.baseline(
          current: base, offset: off, restingOffset: -59);
    }
    expect(base, -59);
    final double q = p(-59, base, 240);
    expect(q, 0);
    expect(HeroCollapse.heroBlur(progress: q), 0);
    expect(HeroCollapse.heroOpacity(progress: q), 1);
    expect(HeroCollapse.heroScale(progress: q), 1);
  });
  test('bounceOverscrollDoesNotSinkBaseline', () {
    double base = HeroCollapse.baseline(
        current: null, offset: -59, restingOffset: -59);
    for (final double off in <double>[-59, 100, -59, -95, -110, -80, -59]) {
      base = HeroCollapse.baseline(
          current: base, offset: off, restingOffset: -59);
      expect(base, -59);
    }
    expect(p(-59, base, 240), 0);
    expect(p(-110, base, 240), 0);
  });
  test('tinyProgressSnapsToZero', () {
    expect(p(3, 0, 240), 0);
    expect(p(24, 0, 240), 0.1);
    expect(HeroCollapse.heroBlur(progress: 0.01), 0);
    expect(HeroCollapse.heroOpacity(progress: 0.01), 1);
    expect(HeroCollapse.heroScale(progress: double.nan), 1);
    expect(HeroCollapse.heroBlur(progress: 1), 6);
  });
}
