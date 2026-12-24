// `fuel_tank_test.dart`. Port of FuelTankTests.swift.
import 'dart:convert';

import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:app/core/vehicle/fuel_economy.dart';
import 'package:app/core/vehicle/fuel_tank.dart';
import 'package:app/core/vehicle/trip_store.dart';
import 'package:app/core/vehicle/trips.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

Map<String, Object?> _object(Object? encodable) {
  final Object? json = jsonDecode(jsonEncode(encodable));
  if (json is Map<String, Object?>) return json;
  throw StateError('not a JSON object');
}

/// A tank after one full refuel of [liters] at `at(0)`.
FuelTank _filled({double liters = 125, double? odometerKm, double capacity = 125}) => const FuelTank()
    .refuel(liters: liters, full: true, odometerKm: odometerKm, capacity: capacity, date: at(0))
    .tank;

/// Runs the engine for [seconds], one step per second, then force-ends the trip.
Trip? _trip({required int seconds, required double? liters, required double km}) {
  final TripRecorder r = TripRecorder();
  for (int i = 0; i <= seconds; i++) {
    r.tick(engine: EngineStatus.running, now: at(i.toDouble()));
    if (liters != null) r.addFuel(liters: liters, km: km);
  }
  return r.forceEnd(now: at(seconds.toDouble()));
}

void main() {
  test('freshTankGivesAbout620Km', () {
    const FuelTank empty = FuelTank();
    expect(empty.remainingLiters, isNull);
    expect(empty.rangeKm(litersPer100: 20.16), isNull);
    final ({FuelTank tank, FillUpSample? sample}) r =
        empty.refuel(liters: 125, full: true, capacity: 125, date: at(0));
    expect(r.sample, isNull);
    final double? target = AppSettingsDefaults.defaults.fuelTargetLitersPer100;
    expect(r.tank.rangeKm(litersPer100: target), closeTo(620, 0.01));
  });

  test('remainingFallsWithFuelUsedAndStopsAtZero', () {
    FuelTank tank = _filled().advance(liters: 25, km: 124);
    expect(tank.remainingLiters, closeTo(100, 0.01));
    expect(tank.kmSinceRefuel, closeTo(124, 0.01));
    expect(tank.rangeKm(litersPer100: 125.0 / 620 * 100), closeTo(496, 0.01));
    tank = tank.advance(liters: 500, km: 1);
    expect(tank.remainingLiters, 0.0);
    expect(tank.rangeKm(litersPer100: 20), 0.0);
  });

  test('partialRefuelAddsAndIsCapped', () {
    FuelTank tank = _filled(liters: 100);
    expect(tank.remainingLiters, 125.0);
    tank = tank
        .advance(liters: 50, km: 250)
        .refuel(liters: 20, full: false, capacity: 125, date: at(1))
        .tank;
    expect(tank.remainingLiters, closeTo(95, 0.01));
    expect(tank.kmSinceRefuel, 0.0);
    tank = tank.refuel(liters: 80, full: false, capacity: 125, date: at(2)).tank;
    expect(tank.remainingLiters, 125.0);
  });

  test('fullRefuelSamplePrefersOdometerAndUpdatesTarget', () {
    final FillUpSample? made = _filled(odometerKm: 100000)
        .advance(liters: 90, km: 400)
        .refuel(liters: 100, full: true, odometerKm: 100500, capacity: 125, date: at(1))
        .sample;
    if (made == null) fail('expected a sample');
    expect(made.km, 500.0);
    expect(made.liters, 100.0);
    final AppSettings s = AppSettingsDefaults.defaults;
    expect(
      s.copyWith(fillUps: <FillUpSample>[made]).fuelTargetLitersPer100,
      closeTo(225.0 / 1120 * 100, 0.01),
    );
    expect(
      s.copyWith(fillUps: const <FillUpSample>[]).fuelTargetLitersPer100,
      closeTo(125.0 / 620 * 100, 0.01),
    );
  });

  test('sampleUsesAppKmWithoutBothOdometersAndIncludesPartials', () {
    final ({FuelTank tank, FillUpSample? sample}) partial = _filled()
        .advance(liters: 60, km: 300)
        .refuel(liters: 40, full: false, odometerKm: 5, capacity: 125, date: at(1));
    expect(partial.sample, isNull);
    final FillUpSample? made = partial.tank
        .advance(liters: 40, km: 200)
        .refuel(liters: 60, full: true, odometerKm: 100500, capacity: 125, date: at(2))
        .sample;
    expect(made?.km, closeTo(500, 0.01));
    expect(made?.liters, 100.0);
  });

  test('implausibleSampleIsDropped', () {
    final ({FuelTank tank, FillUpSample? sample}) backwards = _filled(odometerKm: 100000)
        .refuel(liters: 100, full: true, odometerKm: 90000, capacity: 125, date: at(1));
    expect(backwards.sample, isNull);
    final ({FuelTank tank, FillUpSample? sample}) noDistance =
        backwards.tank.refuel(liters: 100, full: true, capacity: 125, date: at(2));
    expect(noDistance.sample, isNull);
    expect(noDistance.tank.remainingLiters, 125.0);
  });

  test('settingsRoundTripAndOlderFiles', () {
    final AppSettings s = AppSettingsDefaults.defaults.copyWith(
      fuelTankCapacityLiters: 140,
      fuelTank: _filled(odometerKm: 100000, capacity: 140).advance(liters: 10, km: 50),
      fillUps: <FillUpSample>[FillUpSample(id: 'fill-1', date: at(0), liters: 100, km: 500)],
    );
    final Map<String, Object?> json = _object(AppSettingsCodec.toJson(s));
    final AppSettings back = AppSettingsCodec.fromJson(json);
    expect(back, s);
    expect(back.fuelTank.remainingLiters, closeTo(130, 0.01));

    for (final String key in <String>['fuelTankCapacityLiters', 'fuelTank', 'fillUps']) {
      expect(json.containsKey(key), isTrue, reason: key);
      json.remove(key);
    }
    final AppSettings old = AppSettingsCodec.fromJson(json);
    expect(old.fuelTankCapacityLiters, 125.0);
    expect(old.fuelTank, const FuelTank());
    expect(old.fillUps, isEmpty);
  });

  test('trackerStepsReportFuelAndDistance', () {
    final FuelTracker f = FuelTracker()..advance(maf: 20, speed: 72, now: at(0), target: null);
    expect(f.lastStep, const FuelStep());
    f.advance(maf: 20, speed: 72, now: at(0.5), target: null);
    expect(f.lastStep.km, closeTo(0.01, 1e-9));
    expect(f.lastStep.liters, closeTo(f.usedLiters, 1e-12));
    f.advance(maf: null, speed: 72, now: at(1), target: null); // Distance still counts without airflow.
    expect(f.lastStep.km, closeTo(0.01, 1e-9));
    expect(f.lastStep.liters, isNull);
  });

  test('tripStoresFuelAndAverage', () {
    final Trip? made = _trip(seconds: 99, liters: 0.01, km: 0.05);
    if (made == null) fail('expected a trip');
    expect(made.summary.fuelLiters, closeTo(1, 1e-6)); // Warm-up included.
    expect(made.summary.avgLitersPer100, closeTo(20, 1e-6));
    expect(TripCodec.fromJson(_object(TripCodec.toJson(made))).summary, made.summary);

    final Trip? still = _trip(seconds: 99, liters: 0.001, km: 0);
    expect(still?.summary.fuelLiters, isNotNull);
    expect(still?.summary.avgLitersPer100, isNull);
    final Trip? noFuel = _trip(seconds: 99, liters: null, km: 0);
    expect(noFuel, isNotNull);
    expect(noFuel?.summary.fuelLiters, isNull);
  });

  test('fuelOfAnAbortedWarmUpIsDropped', () {
    final TripRecorder r = TripRecorder()
      ..tick(engine: EngineStatus.running, now: at(0))
      ..addFuel(liters: 5, km: 1)
      ..tick(engine: EngineStatus.off, now: at(1))
      ..addFuel(liters: 5, km: 1);
    for (int i = 2; i <= 20; i++) {
      r.tick(engine: EngineStatus.running, now: at(i.toDouble()));
    }
    r.addFuel(liters: 0.5, km: 1);
    expect(r.forceEnd(now: at(20))?.summary.fuelLiters, 0.5);
  });

  test('olderTripSummaryDecodes', () {
    final Trip trip = Trip(
      id: 'old',
      start: at(0),
      end: at(60),
      summary: const TripSummary(
        duration: Duration(seconds: 60),
        distanceKm: 3,
        fuelLiters: 1,
        avgLitersPer100: 20,
      ),
    );
    final Map<String, Object?> json = _object(TripCodec.toJson(trip));
    final Object? summary = json['summary'];
    if (summary is! Map<String, Object?>) fail('summary missing');
    summary
      ..remove('fuelLiters')
      ..remove('avgLitersPer100');
    final TripSummary old = TripCodec.fromJson(json).summary;
    expect(old.distanceKm, 3.0);
    expect(old.fuelLiters, isNull);
    expect(old.avgLitersPer100, isNull);
  });
}
