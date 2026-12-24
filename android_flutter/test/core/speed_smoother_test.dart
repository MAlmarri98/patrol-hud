import 'dart:math' as math;

import 'package:app/core/vehicle/speed_fusion.dart';
import 'package:app/core/vehicle/speed_smoother.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Shown = ({double t, int v});
typedef Drive = ({List<Shown> shown, SpeedSmoother s});

final DateTime t0 = DateTime.utc(2001, 1, 12, 13, 46, 40);
const double period = 0.25;

DateTime at(double seconds) => addSeconds(t0, seconds);

List<int> distinct(List<int> v) {
  final List<int> out = <int>[];
  for (final int x in v) {
    if (out.isEmpty || out.last != x) out.add(x);
  }
  return out;
}

List<int> range(int from, int to) =>
    <int>[for (int i = from; i <= to; i++) i];

List<double> repeat(double v, int count) => List<double>.filled(count, v);

/// Feeds one sample per period and returns the rounded number at 60 fps, plus [tail] seconds without data.
List<int> run(List<double> samples, {double tail = 0}) {
  final SpeedSmoother s = SpeedSmoother();
  final List<int> out = <int>[];
  final int frames = ((samples.length * period + tail) * 60).truncate();
  int next = 0;
  for (int f = 0; f < frames; f++) {
    final double t = f / 60;
    while (next < samples.length && next * period <= t) {
      s.add(samples[next], at: at(next * period));
      next += 1;
    }
    final double? v = s.value(at: at(t));
    if (v != null) out.add(v.round());
  }
  return out;
}

/// Drives a true speed through a 2 km/h car sensor at 4 Hz and, when given, GPS at 1 Hz.
Drive drive(
  double seconds, {
  bool truncating = false,
  required double Function(double) car,
  (double, double)? Function(double)? gps,
  double Function(double)? rpm,
  double Function(double)? throttle,
}) {
  final SpeedSmoother s = SpeedSmoother();
  final List<Shown> out = <Shown>[];
  final int ticks = (seconds * 60).truncate();
  for (int tick = 0; tick < ticks; tick++) {
    final double t = tick / 60;
    final DateTime now = at(t);
    if (tick % 60 == 30 && gps != null) {
      final (double, double)? g = gps(math.max(t - GPSSpeedTrack.latency, 0));
      if (g != null) s.addGPS(kmh: g.$1, speedAccuracy: g.$2, at: now);
    }
    if (tick % 15 == 0) {
      if (rpm != null) s.addRPM(rpm(t), at: now);
      if (throttle != null) s.addThrottle(throttle(t), at: now);
      final double half = car(t) / 2;
      s.add((truncating ? half.floorToDouble() : half.roundToDouble()) * 2,
          at: now);
    }
    final double? v = s.value(at: now);
    if (v != null) out.add((t: t, v: v.round()));
  }
  return (shown: out, s: s);
}

List<int> numbers(List<Shown> d, {double from = 0}) => distinct(
    <int>[for (final Shown e in d) if (e.t >= from) e.v]);

/// Steady 80, then +0.8 km/h per second from t = 20.
double slowRise(double t) => t < 20 ? 80 : 80 + (t - 20) * 0.8;

/// Rising to 90, then one step back from t = 5 after the foot comes off at t = 4.5.
double lift(double t) => t < 4 ? 82 + t * 2 : (t < 5 ? 90 : 88);

double firstTime(List<Shown> d, {required int below, required double after}) {
  for (final Shown e in d) {
    if (e.t > after && e.v < below) return e.t;
  }
  return double.infinity;
}

void main() {
  test('emptyIsNil', () {
    expect(SpeedSmoother().value(at: t0), isNull);
  });

  test('risingPassesThroughEveryNumber', () {
    expect(distinct(run(<double>[60, 62, 64, 66, 68, 70, 70, 70, 70, 70])),
        range(60, 70));
  });

  test('fallingPassesThroughEveryNumber', () {
    expect(distinct(run(<double>[70, 68, 66, 64, 62, 60, 60, 60, 60, 60])),
        range(60, 70).reversed.toList());
  });

  test('slowRiseIsPacedAndMonotonic', () {
    expect(
        distinct(run(
            <double>[60, 60, 62, 62, 64, 64, 66, 66, 68, 68, 68, 68])),
        range(60, 68));
  });

  test('steadyNeverMoves', () {
    expect(distinct(run(repeat(100, 40), tail: 1)), <int>[100]);
  });

  test('ditherDoesNotFlicker', () {
    final List<double> samples =
        List<double>.generate(80, (int i) => i.isEven ? 100 : 102);
    expect(distinct(run(samples)), <int>[100, 101, 102]);
    final List<double> uneven =
        List<double>.generate(80, (int i) => (i ~/ 3).isEven ? 100 : 102);
    expect(distinct(run(uneven)), <int>[100, 101, 102]);
  });

  test('sustainedOneStepReversalIsShown', () {
    expect(run(<double>[58, 60, 62, ...repeat(60, 8)]).last, 60);
  });

  test('brakingAfterAccelerationIsShownWithinOneMoreSample', () {
    expect(run(<double>[58, 60, 62, 60, 56]).last, 56);
  });

  test('respondsOnTheFirstStepFromSteady', () {
    final SpeedSmoother s = SpeedSmoother();
    for (int i = 0; i <= 20; i++) {
      s.add(60, at: at(i * period));
    }
    final DateTime step = at(21 * period);
    s.add(62, at: step);
    expect(s.value(at: addSeconds(step, 0.1)) ?? 0, greaterThan(60.5));
    expect(s.value(at: addSeconds(step, 0.3)), 62);
    expect(s.trend(at: step), Trend.rising);
    expect(s.trend(at: addSeconds(step, 1.5)), Trend.steady);
  });

  test('stopsAtExactlyZeroAndNeverNegative', () {
    final SpeedSmoother s = SpeedSmoother();
    final List<double> samples = <double>[24, 18, 12, 6, 2, 0];
    for (int i = 0; i < samples.length; i++) {
      s.add(samples[i], at: at(i * period));
    }
    final DateTime stop = at(5 * period);
    double lowest = double.infinity;
    for (int f = 0; f < 120; f++) {
      lowest = math.min(lowest, s.value(at: addSeconds(stop, f / 60)) ?? -1);
    }
    expect(lowest, 0);
    expect(s.value(at: addSeconds(stop, 0.25)), 0);
    s.add(-4, at: addSeconds(stop, period));
    expect(s.value(at: addSeconds(stop, 1)), 0);
  });

  test('neverPassesTheLastSample', () {
    final List<int> shown = run(
        <double>[0, 4, 8, 12, 18, 24, 30, 30, 30, 30, 30], tail: 1);
    expect(shown.reduce(math.max), 30);
    final List<int> low =
        run(<double>[90, 80, 70, 60, 50, 50, 50, 50], tail: 1);
    expect(low.reduce(math.min), 50);
  });

  test('extrapolationIsLimitedAndFreezesWithoutData', () {
    final SpeedSmoother s = SpeedSmoother();
    for (int i = 0; i <= 6; i++) {
      s.add(40.0 + i * 6, at: at(i * period));
    }
    final DateTime last = at(6 * period);
    double highest = 0;
    for (int f = 0; f < 600; f++) {
      highest = math.max(highest, s.value(at: addSeconds(last, f / 60)) ?? 0);
    }
    expect(highest, greaterThan(76));
    expect(highest, lessThanOrEqualTo(76 + SpeedSmoother.maxLeadKmh));
    expect(s.value(at: addSeconds(last, 60)), 76);
    expect(s.trend(at: addSeconds(last, 60)), Trend.steady);
  });

  test('resumesAtTheRealValueAfterAGap', () {
    final SpeedSmoother s = SpeedSmoother();
    s.add(100, at: t0);
    s.add(40, at: at(10));
    expect(s.value(at: at(10)), 40);
  });

  test('repeatedAndOldTimestampsAreIgnored', () {
    final SpeedSmoother s = SpeedSmoother();
    s.add(50, at: t0);
    final SpeedSmoother before = s.copy();
    s.add(80, at: t0);
    s.add(80, at: at(-1));
    s.add(double.nan, at: at(1));
    expect(s == before, isTrue);
  });

  test('gpsTimesTheNumbersBetweenCarSteps', () {
    double error(List<Shown> d) {
      final List<double> e = <double>[
        for (final Shown x in d)
          if (x.t > 21) (x.v - slowRise(x.t)).abs(),
      ];
      return e.fold<double>(0, (double a, double b) => a + b) / e.length;
    }

    for (final bool truncating in <bool>[false, true]) {
      final Drive alone = drive(30, truncating: truncating, car: slowRise);
      final Drive fused = drive(30,
          truncating: truncating,
          car: slowRise,
          gps: (double t) => (slowRise(t), 0.2));
      final List<int> shown = numbers(fused.shown);
      expect(shown, range(80, shown.last));
      expect(error(fused.shown), lessThan(error(alone.shown) * 0.9));
    }
  });

  test('gpsDropoutFallsBackToTheCar', () {
    double car(double t) =>
        t < 20 ? 80 : math.min(80 + (t - 20) * 0.8, 81) - 0.1;
    final Drive d = drive(40,
        car: car,
        gps: (double t) => t < 26 ? (math.min(car(t) + 0.1, 81), 0.2) : null);
    expect(d.shown.last.v, 80);
    expect(numbers(d.shown).length, lessThanOrEqualTo(3));
    expect(numbers(drive(40, car: car).shown), <int>[80]);
  });

  test('noisyOrInvalidGPSNeverMovesASteadyNumber', () {
    const List<double> noise = <double>[0, 3, -2, 1, -3, 2, -1, 3, -3, 0, 2];
    for (final double accuracy in <double>[0.9, 5, -1]) {
      final Drive d = drive(60,
          car: (double _) => 100,
          gps: (double t) =>
              (100 + noise[t.truncate() % noise.length], accuracy));
      expect(numbers(d.shown), <int>[100]);
    }
    final Drive invalid =
        drive(20, car: (double _) => 100, gps: (double _) => (-3.6, 0.2));
    expect(numbers(invalid.shown), <int>[100]);
  });

  test('learnsTheScaleAndStaysOnTheCarNumber', () {
    final Drive d =
        drive(60, car: (double _) => 100, gps: (double _) => (105.0, 0.3));
    expect(numbers(d.shown), <int>[100]);
    final double ratio = d.s.gps.ratio;
    expect((ratio - 1.05).abs(), lessThan(0.005));
    final SpeedSmoother kept = d.s.copy();
    kept.reset();
    expect(kept.gps.ratio, ratio);
    final double bounded =
        drive(60, car: (double _) => 100, gps: (double _) => (118.0, 0.3))
            .s
            .gps
            .ratio;
    expect(bounded, lessThanOrEqualTo(1.1));
  });

  test('revvingInNeutralStaysAtZero', () {
    final Drive d = drive(20,
        car: (double _) => 0,
        gps: (double _) => (0.8, 0.3),
        rpm: (double t) => 1500 + 700 * math.sin(t * 2),
        throttle: (double t) => 20 + 20 * math.sin(t * 2));
    expect(numbers(d.shown), <int>[0]);
  });

  test('throttleLiftShowsTheFallSooner', () {
    double pedal(double t) => t < 1 ? 5 : (t < 4.5 ? 40 : 5);
    final double plain =
        firstTime(drive(8, car: lift).shown, below: 90, after: 4.8);
    final double hinted = firstTime(
        drive(8, car: lift, throttle: pedal).shown,
        below: 90,
        after: 4.8);
    expect(plain, greaterThan(5.9));
    expect(hinted, lessThan(plain - 0.4));
    expect(hinted, greaterThanOrEqualTo(5.3));
    expect(numbers(drive(12, car: (double _) => 90, throttle: pedal).shown),
        <int>[90]);
  });

  test('gpsConfirmsAReversal', () {
    double car(double t) =>
        t < 5 ? 80 + t * 2 : math.max(90 - (t - 5) * 1.5, 80);
    final double plain =
        firstTime(drive(12, car: car).shown, below: 89, after: 5);
    final double fused = firstTime(
        drive(12, car: car, gps: (double t) => (car(t), 0.1)).shown,
        below: 89,
        after: 5);
    expect(fused, lessThanOrEqualTo(plain));
  });

  test('gearShiftRPMDropIsNotASlowdown', () {
    double rpm(double t) => t < 4 ? 2400 + t * 150 : 2250 + (t - 4) * 60;
    double car(double t) {
      if (t >= 4.5 && t < 5) return 66;
      return t < 4 ? 60 + t * 2 : 68;
    }

    final List<int> shown = numbers(drive(9, car: car, rpm: rpm).shown);
    expect(shown, List<int>.of(shown)..sort());
    expect(shown.last, 68);
  });

  test('steadyCruiseWithEverySignalDoesNotFlicker', () {
    double truth(double t) => 101 + 0.3 * math.sin(t * 1.3);
    final Drive d = drive(90,
        car: truth,
        gps: (double t) => (truth(t) * 1.03 + 0.2 * math.sin(t * 7), 0.3),
        rpm: (double t) => 2300 + 12 * math.sin(t * 1.3),
        throttle: (double t) => 22 + math.sin(t * 3));
    expect(numbers(d.shown, from: 5).length, 1);
    expect(numbers(drive(90, car: truth).shown, from: 5).length,
        greaterThan(10));
  });

  test('overLimitLatchHoldsThroughDither', () {
    final OverLimitLatch latch = OverLimitLatch();
    expect(latch.update(isOver: false, now: t0), isFalse);
    expect(latch.update(isOver: true, now: t0), isTrue);
    expect(latch.update(isOver: false, now: at(0.5)), isTrue);
    expect(latch.update(isOver: false, now: at(1.1)), isFalse);
  });
}
