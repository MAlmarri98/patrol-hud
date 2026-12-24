// Port of AccelerationTests.swift (12 tests).
import 'dart:io';
import 'dart:math' as math;

import 'package:app/core/elm/poll_scheduler.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/acceleration_run_store.dart';
import 'package:app/core/vehicle/acceleration_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

void _add(
  AccelerationTest test,
  double t,
  double kmh, [
  AccelerationSource source = AccelerationSource.car,
]) =>
    test.add(AccelerationPoint(time: at(t), kmh: kmh, source: source));

/// Standing until 1 s, then constant acceleration.
void _drive(
  AccelerationTest test, {
  required double kmhPerSecond,
  required double until,
  double? step,
}) {
  for (int i = 0; i <= (until * 10).round(); i++) {
    final double t = i / 10;
    double v = math.max(0.0, (t - 1) * kmhPerSecond);
    if (step != null) v = (v / step).floorToDouble() * step;
    _add(test, t, v);
  }
}

void main() {
  test('a standing run fills everything', () {
    final AccelerationTest run = AccelerationTest(now: at(-1));
    _add(run, -0.1, 0);
    expect(run.phase, AccelerationPhase.ready);
    _drive(run, kmhPerSecond: 10, until: 22);
    final double quarter = math.sqrt(2 * 402.336 / (10 / 3.6));
    expect(run.phase, AccelerationPhase.finished);
    expect(run.results.zeroTo100, closeTo(10, 0.02));
    expect(run.results.zeroTo200, closeTo(20, 0.02));
    expect(run.results.hundredTo200, closeTo(10, 0.02));
    expect(run.results.quarterMile, closeTo(quarter, 0.02));
    expect(run.results.trapSpeedKmh, closeTo(quarter * 10, 0.3));
  });

  test('quantised car speed', () {
    final AccelerationTest run = AccelerationTest(now: at(0));
    _drive(run, kmhPerSecond: 12, until: 19, step: 2);
    expect(run.results.zeroTo100, closeTo(100 / 12, 0.2));
    expect(run.results.hundredTo200, closeTo(100 / 12, 0.15));
    expect(run.results.quarterMile,
        closeTo(math.sqrt(2 * 402.336 / (12 / 3.6)), 0.25));
  });

  test('1 Hz GPS', () {
    final AccelerationTest run = AccelerationTest(now: at(0));
    for (int i = 0; i <= 25; i++) {
      final double t = i + 0.4;
      _add(run, t, math.max(0.0, (t - 1) * 9), AccelerationSource.gps);
    }
    expect(run.source, AccelerationSource.gps);
    expect(run.results.zeroTo100, closeTo(100 / 9, 0.05));
    expect(run.results.zeroTo200, closeTo(200 / 9, 0.05));
  });

  test('a rolling start times 100-200 only', () {
    final AccelerationTest run = AccelerationTest(now: at(0));
    for (int i = 0; i <= 100; i++) {
      _add(run, i / 10, 85 + i * 1.25);
    }
    expect(run.phase, AccelerationPhase.finished);
    expect(run.results.hundredTo200, closeTo(8, 0.02));
    expect(run.results.zeroTo100, isNull);
    expect(run.results.zeroTo200, isNull);
    expect(run.results.quarterMile, isNull);
  });

  test('starting above 100 waits', () {
    final AccelerationTest run = AccelerationTest(now: at(0));
    for (int i = 0; i < 20; i++) {
      _add(run, i / 10, 120);
    }
    expect(run.phase, AccelerationPhase.armed);
  });

  test('lifting ends the run', () {
    final AccelerationTest early = AccelerationTest(now: at(0));
    _drive(early, kmhPerSecond: 10, until: 7);
    expect(early.phase, AccelerationPhase.running);
    _add(early, 7.5, 45);
    expect(early.phase, AccelerationPhase.cancelled);
    expect(early.cancelReason, AccelerationCancelReason.slowedDown);

    final AccelerationTest late_ = AccelerationTest(now: at(0));
    _drive(late_, kmhPerSecond: 10, until: 12);
    _add(late_, 12.5, 95);
    expect(late_.phase, AccelerationPhase.finished);
    expect(late_.results.zeroTo100, isNotNull);
    expect(late_.results.zeroTo200, isNull);
  });

  test('creeping is not a launch', () {
    final AccelerationTest run = AccelerationTest(now: at(0));
    for (int i = 0; i <= 50; i++) {
      _add(run, i / 10, i < 5 ? 0 : 4);
    }
    expect(run.phase, AccelerationPhase.armed);
    _add(run, 5.2, 0);
    expect(run.phase, AccelerationPhase.ready);
  });

  test('lost signal, timeouts and cancel', () {
    final AccelerationTest lost = AccelerationTest(now: at(0));
    _drive(lost, kmhPerSecond: 10, until: 6);
    lost.tick(now: at(9));
    expect(lost.phase, AccelerationPhase.cancelled);
    expect(lost.cancelReason, AccelerationCancelReason.signalLost);

    final AccelerationTest idle = AccelerationTest(now: at(0))
      ..tick(now: at(181));
    expect(idle.phase, AccelerationPhase.cancelled);
    expect(idle.cancelReason, AccelerationCancelReason.timeout);

    final AccelerationTest user = AccelerationTest(now: at(0))..cancel();
    expect(user.phase, AccelerationPhase.cancelled);
    expect(user.cancelReason, AccelerationCancelReason.user);

    final AccelerationTest partial = AccelerationTest(now: at(0));
    _drive(partial, kmhPerSecond: 10, until: 12);
    partial.cancel();
    expect(partial.phase, AccelerationPhase.finished);
  });

  test('falls back to the car when GPS is lost', () {
    final AccelerationTest run = AccelerationTest(now: at(0));
    for (int i = 0; i <= 220; i++) {
      final double t = i / 10;
      final double v = math.max(0.0, (t - 1) * 10);
      if (i % 10 == 0 && t < 8) _add(run, t, v, AccelerationSource.gps);
      if (i == 50) expect(run.source, AccelerationSource.gps);
      _add(run, t, v);
      run.tick(now: at(t));
    }
    expect(run.source, AccelerationSource.car);
    expect(run.phase, AccelerationPhase.finished);
    expect(run.results.zeroTo200, closeTo(20, 0.02));
  });

  test('GPS quality gate', () {
    bool good(double speed, double horizontal, double accuracy) =>
        AccelerationTest.gpsIsGood(
          speed: speed,
          horizontalAccuracy: horizontal,
          speedAccuracy: accuracy,
        );
    expect(good(10, 5, 0.3), isTrue);
    expect(good(-1, 5, 0.3), isFalse);
    expect(good(10, 5, -1), isFalse);
    expect(good(10, 40, 0.3), isFalse);
  });

  test('runs persist, newest first', () async {
    final Directory folder = Directory.systemTemp.createTempSync('runs');
    addTearDown(() => folder.deleteSync(recursive: true));
    final AccelerationRun older = AccelerationRun(
      id: 'old',
      date: at(0),
      results: const AccelerationResults(zeroTo100: 8.4),
      source: AccelerationSource.car,
    );
    final AccelerationRun newer = AccelerationRun(
      id: 'new',
      date: at(60),
      results: const AccelerationResults(hundredTo200: 15),
      source: AccelerationSource.gps,
    );
    final FileAccelerationRunStore first =
        FileAccelerationRunStore(directory: folder.path);
    await first.save(older);
    await first.save(newer);
    File('${folder.path}/run-bad.json').writeAsStringSync('junk');

    final FileAccelerationRunStore second =
        FileAccelerationRunStore(directory: folder.path);
    expect(await second.list(), <AccelerationRun>[newer, older]);
    await second.delete('new');
    await second.delete('new');
    expect(await second.list(), <AccelerationRun>[older]);
  });

  test('poll focus', () {
    final PollScheduler scheduler = PollScheduler(items: const <PollItem>[
      PollItem(key: rpmKey, command: '010C', pollClass: PollClass.fast),
      PollItem(key: coolantKey, command: '0105', pollClass: PollClass.slow),
      PollItem(key: speedKey, command: '010D', pollClass: PollClass.fast),
    ]);
    double clock = 0;
    List<MetricKey> order(int count, double step) {
      final List<MetricKey> keys = <MetricKey>[];
      for (int i = 0; i < count; i++) {
        final PollItem? item = scheduler.next(now: at(clock));
        if (item == null) break;
        keys.add(item.key);
        scheduler.didComplete(item, at: at(clock));
        clock += step;
      }
      return keys;
    }

    scheduler.focus = speedKey;
    final List<MetricKey> focused = order(160, 0.125);
    expect(
      <int>[
        for (int i = 0; i < focused.length; i++)
          if (focused[i] == coolantKey) i,
      ],
      <int>[0, 40, 80, 120],
    );
    expect(focused.where((MetricKey k) => k == speedKey).length, 156);

    scheduler.focus = null;
    expect(order(6, 1).toSet().length, 3);
    scheduler.focus = const StandardMetric(MetricID.maf);
    expect(order(6, 1).toSet().length, 3);
    scheduler
      ..remove(coolantKey)
      ..focus = speedKey;
    expect(order(12, 1).toSet(), <MetricKey>{speedKey});
  });
}
