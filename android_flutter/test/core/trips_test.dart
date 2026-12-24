// `trips_test.dart`. Port of TripTests.swift (trip recorder).
import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/trips.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

extension on TripRecorder {
  /// Applies [value] at [seconds] with the engine running, unless [engine] says otherwise.
  TripEvent? feed(
    MetricKey key,
    double value,
    double seconds, {
    EngineStatus engine = EngineStatus.running,
  }) =>
      apply(sample(key, value, seconds), engine: engine, now: at(seconds));

  TripEvent? tickAt(double seconds, EngineStatus engine) => tick(engine: engine, now: at(seconds));

  /// An rpm sample (800) every second, 0 to [last].
  void run({required int upTo}) {
    for (int i = 0; i <= upTo; i++) {
      feed(rpmKey, 800, i.toDouble());
    }
  }

  Trip end(double seconds) => forceEnd(now: at(seconds)) ?? fail('no trip to end');
}

Trip _ended(TripEvent? event) => event is TripEnded ? event.trip : fail('expected TripEnded, got $event');

void main() {
  test('startsAfterTenSecondsRunning', () {
    final TripRecorder r = TripRecorder();
    for (int i = 0; i < 10; i++) {
      expect(r.feed(rpmKey, 800, i.toDouble()), isNull);
    }
    expect(r.currentTrip, isNull);
    expect(r.feed(rpmKey, 800, 10), isA<TripStarted>());
    expect(r.currentTrip, isNotNull);
    expect(r.currentTrip?.start, at(0));
  });

  test('shortRunNeverStartsATrip', () {
    final TripRecorder r = TripRecorder()..run(upTo: 5);
    expect(r.tickAt(6, EngineStatus.off), isNull);
    expect(r.tickAt(100, EngineStatus.off), isNull);
    expect(r.currentTrip, isNull);
    expect(r.forceEnd(now: at(101)), isNull);
  });

  test('runningTimerRestartsAfterAnInterruption', () {
    final TripRecorder r = TripRecorder()
      ..run(upTo: 6)
      ..tickAt(7, EngineStatus.off);
    for (int i = 8; i <= 16; i++) {
      expect(r.feed(rpmKey, 800, i.toDouble()), isNull);
    }
    expect(r.feed(rpmKey, 800, 18), isA<TripStarted>());
  });

  test('endsSixtySecondsAfterEngineStopsAtTheStopTime', () {
    final TripRecorder r = TripRecorder()..run(upTo: 20);
    expect(r.tickAt(21, EngineStatus.off), isNull);
    // A sample while the engine is off never becomes part of the trip.
    expect(r.feed(rpmKey, 0, 22, engine: EngineStatus.off), isNull);
    expect(r.tickAt(80, EngineStatus.off), isNull);
    final Trip trip = _ended(r.tickAt(81, EngineStatus.off));
    expect(trip.start, at(0));
    expect(trip.end, at(21));
    expect(trip.rows, hasLength(21));
    expect(trip.rows.last.date, at(20));
    expect(trip.summary.duration, const Duration(seconds: 21));
    expect(trip.summary.maxRPM, 800.0);
    expect(r.currentTrip, isNull);
  });

  test('endsWhenDisconnectedAndNoSamplesArrive', () {
    final TripRecorder r = TripRecorder()..run(upTo: 15);
    expect(r.tickAt(16, EngineStatus.unknown), isNull);
    expect(r.tickAt(76, EngineStatus.unknown), isA<TripEnded>());
  });

  test('stopShorterThanSixtySecondsKeepsTheTrip', () {
    final TripRecorder r = TripRecorder()..run(upTo: 20);
    final String? id = r.currentTrip?.id;
    expect(id, isNotNull);
    r.tickAt(21, EngineStatus.off);
    expect(r.tickAt(50, EngineStatus.off), isNull);
    expect(r.feed(rpmKey, 800, 55), isNull);
    expect(r.tickAt(60, EngineStatus.off), isNull);
    expect(r.tickAt(119, EngineStatus.off), isNull);
    final Trip trip = _ended(r.tickAt(120, EngineStatus.off));
    expect(trip.id, id);
    expect(trip.end, at(60));
    expect(trip.rows, hasLength(22));
    expect(trip.rows.last.date, at(55));
  });

  test('rowsAreOnePerSecondWithTheLastValue', () {
    final TripRecorder r = TripRecorder()
      ..feed(rpmKey, 700, 0.2)
      ..feed(rpmKey, 800, 0.7)
      ..feed(speedKey, 10, 0.8);
    for (int i = 1; i <= 20; i++) {
      r.feed(rpmKey, 900, i.toDouble());
    }
    final Trip trip = r.end(20);
    expect(trip.rows, hasLength(21));
    expect(trip.rows[0].date, at(0));
    expect(trip.rows[0].values[rpmKey], 800.0);
    expect(trip.rows[0].values[speedKey], 10.0);
    expect(trip.rows[1].date, at(1));
    expect(trip.rows[1].values[speedKey], isNull);
    for (int i = 1; i < trip.rows.length; i++) {
      expect(trip.rows[i].date.isAfter(trip.rows[i - 1].date), isTrue);
    }
  });

  test('summaryMaxAndMin', () {
    final TripRecorder r = TripRecorder();
    for (int i = 0; i <= 12; i++) {
      final double t = i.toDouble();
      r
        ..feed(rpmKey, 800 + 100 * t, t)
        ..feed(coolantKey, 80 + t, t)
        ..feed(voltageKey, i == 5 ? 13.8 : 14.2, t);
    }
    final Trip trip = r.end(12);
    expect(trip.summary.maxRPM, 2000.0);
    expect(trip.summary.maxCoolant, 92.0);
    expect(trip.summary.minVoltage, 13.8);
    expect(trip.summary.duration, const Duration(seconds: 12));
    expect(trip.end, at(12));
  });

  test('distanceIntegratesSpeed', () {
    final TripRecorder r = TripRecorder();
    for (int i = 0; i <= 20; i++) {
      r.feed(speedKey, 36, i.toDouble());
    }
    expect(r.end(20).summary.distanceKm, closeTo(0.2, 1e-9));
  });

  test('distanceTrapezoidAcrossAFiveSecondGap', () {
    final TripRecorder r = TripRecorder();
    for (int i = 0; i <= 12; i++) {
      r.feed(rpmKey, 800, i.toDouble());
      if (i == 6) r.feed(speedKey, 0, 6);
      if (i == 11) r.feed(speedKey, 36, 11);
    }
    expect(r.end(12).summary.distanceKm, closeTo(0.025, 1e-9));
  });

  test('gapsOverFiveSecondsAreNotIntegrated', () {
    final TripRecorder r = TripRecorder();
    for (int i = 0; i <= 12; i++) {
      r.feed(rpmKey, 800, i.toDouble());
      if (i == 1 || i == 8) r.feed(speedKey, 36, i.toDouble());
    }
    expect(r.end(12).summary.distanceKm, isNull);
  });

  test('noSpeedMeansNoDistanceAndNoInventedSummary', () {
    final TripSummary summary = (TripRecorder()..run(upTo: 12)).end(12).summary;
    expect(summary.distanceKm, isNull);
    expect(summary.maxCoolant, isNull);
    expect(summary.minVoltage, isNull);
  });

  test('forceEndFinishesAndResets', () {
    final TripRecorder r = TripRecorder()..run(upTo: 12);
    expect(r.end(13).end, at(13));
    expect(r.currentTrip, isNull);
    expect(r.forceEnd(now: at(14)), isNull);
    // A new trip needs another ten seconds.
    expect(r.feed(rpmKey, 800, 20), isNull);
    expect(r.feed(rpmKey, 800, 30), isA<TripStarted>());
  });

  test('nonFiniteSamplesAreIgnored', () {
    final TripRecorder r = TripRecorder()
      ..run(upTo: 12)
      ..feed(rpmKey, double.nan, 12.5)
      ..feed(speedKey, double.infinity, 12.6);
    final Trip trip = r.end(13);
    expect(trip.rows, hasLength(13));
    for (final TripRow row in trip.rows) {
      expect(row.values.values.every((double v) => v.isFinite), isTrue);
    }
    expect(trip.summary.distanceKm, isNull);
  });
}
