// `fuel_economy_test.dart`. Port of FuelEconomyTests.swift.
import 'dart:convert';

import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:app/core/vehicle/fuel_economy.dart';
import 'package:app/core/vehicle/layout_repair.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

const MetricKey _maf = StandardMetric(MetricID.maf);
const double _target = 125.0 / 620 * 100;
final MetricKey _hpKey = ConsultIIMetrics.horsepower.key;

Map<String, Object?> _jsonOf(AppSettings s) {
  final Object? json = jsonDecode(jsonEncode(AppSettingsCodec.toJson(s)));
  if (json is Map<String, Object?>) return json;
  throw StateError('not a JSON object');
}

/// Half-second steps over [km]: [speed] km/h, [pw] ms, [rpm], [maf] g/s. Returns the end time.
DateTime _drive(
  FuelTracker tracker, {
  required double km,
  required double speed,
  required double pw,
  required double rpm,
  required double maf,
  required DateTime from,
}) {
  final int steps = (km / speed * 3600 / 0.5).toInt();
  DateTime d = from;
  for (int i = 0; i < steps; i++) {
    d = d.addingTimeInterval(0.5);
    tracker.advance(maf: maf, speed: speed, rpm: rpm, pulseMs: pw, now: d, target: _target);
  }
  return d;
}

/// Cruise, town, then a coast with the fuel cut.
DateTime _mixedDrive(FuelTracker tracker, DateTime from) {
  DateTime d = _drive(tracker, km: 4, speed: 100, pw: 4, rpm: 2500, maf: 40, from: from);
  d = _drive(tracker, km: 2, speed: 50, pw: 3, rpm: 1800, maf: 20, from: d);
  return _drive(tracker, km: 1, speed: 80, pw: 0, rpm: 2200, maf: 8, from: d);
}

/// The Consult default layout as saved before the HP tile existed.
GaugeLayout _layoutWithMAF() {
  final GaugeLayout l = ConsultLayout.standard;
  return l.copyWith(strip: <MetricKey>[for (final MetricKey k in l.strip) k == _hpKey ? _maf : k]);
}

void main() {
  test('hpFromMAF', () {
    expect(HorsepowerEstimator.hpPerGramPerSecond, 1.25);
    expect(HorsepowerEstimator.hp(mafGramsPerSecond: 80), closeTo(100, 1e-9));
    expect(HorsepowerEstimator.hp(mafGramsPerSecond: -5), 0.0);
    expect(HorsepowerEstimator.hp(mafGramsPerSecond: double.nan), isNull);
  });

  test('fuelRateFormula', () {
    // 14.7 g/s of air = 1 g/s fuel = 3600 g/h / 745 g/L.
    expect(FuelEconomy.rawLitersPerHour(mafGramsPerSecond: 14.7), closeTo(3600.0 / 745.0, 1e-9));
    expect(FuelEconomy.rawLitersPerHour(mafGramsPerSecond: -1), 0.0);
    expect(FuelEconomy.targetLitersPer100(liters: 125, km: 620), closeTo(20.1613, 0.001));
    expect(FuelEconomy.targetLitersPer100(liters: 0, km: 620), isNull);
  });

  test('factorIsOneUnderTwentyKm', () {
    const FuelTotals t = FuelTotals(rawLiters: 5, km: 19.9);
    expect(FuelEconomy.calibrationFactor(totals: t, targetLitersPer100: 20.16), 1.0);
    expect(FuelEconomy.calibrationFactor(totals: const FuelTotals(), targetLitersPer100: 20.16), 1.0);
  });

  test('factorMakesAverageMatchTarget', () {
    const FuelTotals t = FuelTotals(rawLiters: 30, km: 200);
    final double f = FuelEconomy.calibrationFactor(totals: t, targetLitersPer100: _target);
    expect(t.rawLiters / t.km * 100 * f, closeTo(_target, 1e-9));
  });

  test('displayModeBySpeed', () {
    expect(
      FuelEconomy.display(litersPerHour: 10, speedKmh: 100),
      const FuelDisplay(FuelDisplayUnit.litersPer100, 10),
    );
    const FuelDisplay perHour = FuelDisplay(FuelDisplayUnit.litersPerHour, 10);
    expect(FuelEconomy.display(litersPerHour: 10, speedKmh: 5), perHour);
    expect(FuelEconomy.display(litersPerHour: 10, speedKmh: null), perHour);
  });

  test('injectorFormula', () {
    // 3 ms x 3000 rpm / 2 x 6 cylinders = 27000 injector-ms per minute.
    expect(FuelEconomy.injectorMsPerMinute(pulseMs: 3, rpm: 3000), closeTo(27000, 1e-9));
    expect(FuelEconomy.litersPerHour(k: 1e-5, injectorMsPerMinute: 27000), closeTo(16.2, 1e-9));
  });

  test('learningConvergesToTarget', () {
    final FuelTracker tr = FuelTracker();
    DateTime d = t0;
    for (int i = 0; i < 12; i++) {
      d = _mixedDrive(tr, d);
    }
    final double usedBefore = tr.usedLiters;
    final double kmBefore = tr.totals.injectorKm;
    expect(kmBefore, greaterThan(FuelEconomy.minCalibrationKm));
    for (int i = 0; i < 10; i++) {
      d = _mixedDrive(tr, d);
    }
    final double average = (tr.usedLiters - usedBefore) / (tr.totals.injectorKm - kmBefore) * 100;
    expect(average, closeTo(_target, 0.4));
    final double k = FuelEconomy.learnedK(totals: tr.totals, targetLitersPer100: _target) ?? 0;
    expect(tr.totals.injectorMs * k / tr.totals.injectorKm * 100, closeTo(_target, 1e-6));
    expect(tr.method, FuelMethod.injector);
  });

  test('fuelCutGivesZero', () {
    expect(FuelEconomy.isFuelCut(pulseMs: 0.1, rpm: 800, speedKmh: 0), isTrue);
    expect(FuelEconomy.isFuelCut(pulseMs: 0.5, rpm: 2000, speedKmh: 60), isTrue);
    expect(FuelEconomy.isFuelCut(pulseMs: 0.5, rpm: 800, speedKmh: 0), isFalse);
    final FuelTracker tr = FuelTracker();
    final DateTime d = _drive(tr, km: 1, speed: 80, pw: 3, rpm: 2000, maf: 20, from: t0);
    _drive(tr, km: 0.5, speed: 80, pw: 0, rpm: 2500, maf: 10, from: d);
    expect(tr.smoothedLitersPerHour ?? 1, lessThan(0.01));
    expect(tr.instantLitersPer100 ?? 1, lessThan(0.01));
  });

  test('mafFallbackWithTrims', () {
    final FuelTracker tr = FuelTracker()
      ..advance(maf: 14.7, speed: 50, rpm: 2000, stft: 5, ltft: 5, now: t0, target: null);
    expect(tr.method, FuelMethod.maf);
    expect(tr.smoothedLitersPerHour, closeTo(3600.0 / 745 * 1.10, 1e-9));
  });

  test('noPulseWidthFallsBackToMAF', () {
    final FuelTracker tr = FuelTracker();
    for (int i = 0; i < 20; i++) {
      tr.advance(maf: 20, speed: 60, rpm: 2000, now: at(i * 0.5), target: _target);
    }
    expect(tr.method, FuelMethod.maf);
    expect(tr.smoothedLitersPerHour, isNotNull);
    expect(tr.totals.injectorMs, 0.0);
  });

  test('seedMatchesMAFBeforeTwentyKm', () {
    final FuelTracker tr = FuelTracker();
    _drive(tr, km: 2, speed: 90, pw: 3.5, rpm: 2400, maf: 30, from: t0);
    expect(tr.totals.injectorKm, lessThan(FuelEconomy.minCalibrationKm));
    expect(tr.method, FuelMethod.injector);
    expect(tr.smoothedLitersPerHour, closeTo(30 * 3600 / (14.7 * 745), 1e-6));
    expect(FuelEconomy.learnedK(totals: tr.totals, targetLitersPer100: _target), isNull);
  });

  test('fuelUsedIntegrates', () {
    final FuelTracker tr = FuelTracker();
    const double maf = 10 * 14.7 * 745 / 3600; // 10 L/h
    for (int i = 0; i <= 720; i++) {
      tr.advance(maf: maf, speed: null, now: at(i * 0.5), target: null);
    }
    expect(tr.usedLiters, closeTo(1, 1e-6));
  });

  test('persistenceRoundTrip', () {
    final FuelTracker tr = FuelTracker();
    _drive(tr, km: 3, speed: 90, pw: 3.5, rpm: 2400, maf: 30, from: t0);
    final AppSettings s = AppSettingsDefaults.defaults.copyWith(fuelTotals: tr.totals);
    final AppSettings back = AppSettingsCodec.fromJson(_jsonOf(s));
    expect(back.fuelTotals, tr.totals);
    expect(back.fuelTotals.injectorMs, greaterThan(0));
    expect(back.fuelTotals.seedMs, greaterThan(0));
    // Old totals (two keys only) still decode.
    final Object? old = jsonDecode('{"rawLiters":1,"km":2}');
    expect(FuelTotalsCodec.fromJson(old), const FuelTotals(rawLiters: 1, km: 2));
  });

  test('trackerAccumulatesAndResets', () {
    final FuelTracker tr = FuelTracker();
    for (int i = 0; i <= 1800; i++) {
      tr.advance(maf: 29.4, speed: 100, now: at(i * 2.0), target: null);
    }
    expect(tr.totals.km, closeTo(100, 0.1));
    expect(tr.totals.rawLiters / tr.totals.km * 100, closeTo(9.66, 0.05));
    expect(tr.display(), isNotNull);
    expect(tr.history, isNotEmpty);
    final DateTime oldest = at(3600 - FuelTracker.window);
    expect(tr.history.every((FuelPoint p) => !p.date.isBefore(oldest)), isTrue);
    tr.resetLearning();
    expect(tr.totals, const FuelTotals());
    tr.resetTrip();
    expect(tr.tripAverage, isNull);
    expect(tr.history, isEmpty);
  });

  test('stationaryShowsLitersPerHour', () {
    final FuelTracker tr = FuelTracker();
    for (int i = 0; i < 10; i++) {
      tr.advance(maf: 3, speed: 0, now: at(i * 0.5), target: null);
    }
    final FuelDisplay? shown = tr.display();
    expect(shown?.unit, FuelDisplayUnit.litersPerHour);
    expect(shown?.value, closeTo(3 * 3600 / (14.7 * 745), 1e-6));
    expect(tr.history, isEmpty);
    expect(tr.totals.km, 0.0);
  });

  test('hpIsSmoothedAndClamped', () {
    final FuelTracker tr = FuelTracker()..advance(maf: 40, speed: null, now: t0, target: null);
    expect(tr.hp, 50.0);
    tr.advance(maf: 80, speed: null, now: at(0.5), target: null);
    expect(tr.hp, allOf(greaterThan(50), lessThan(100)));
    tr.advance(maf: null, speed: null, now: at(1), target: null);
    expect(tr.hp, isNull);
  });

  test('settingsDefaultsAndOldFilesLoad', () {
    final AppSettings s = AppSettingsDefaults.defaults;
    expect(s.fuelCalibrationLiters, 125.0);
    expect(s.fuelCalibrationKm, 620.0);
    expect(s.fuelTargetLitersPer100, closeTo(20.1613, 0.001));
    final Map<String, Object?> json = _jsonOf(s);
    for (final String key in <String>[
      'fuelCalibrationLiters',
      'fuelCalibrationKm',
      'fuelTotals',
      'hpMigrationDone',
    ]) {
      expect(json.containsKey(key), isTrue, reason: key);
      json.remove(key);
    }
    final AppSettings old = AppSettingsCodec.fromJson(json);
    expect(old.fuelCalibrationLiters, 125.0);
    expect(old.fuelTotals, const FuelTotals());
    expect(old.hpMigrationDone, isFalse);
    expect(AppSettingsCodec.fromJson(_jsonOf(s)), s);
  });

  test('injectionPulseFastOnlyWithFuelUI', () {
    for (final MetricKey k in <MetricKey>[
      ConsultIIMetrics.fuelEconomy.key,
      ConsultIIMetrics.instFuel.key,
      ConsultIIMetrics.fuelUsed.key,
      ConsultIIMetrics.fuelRange.key,
    ]) {
      final ({List<int> fast, List<int> slow}) p =
          ConsultIIMetrics.pollPlan(layoutKeys: <MetricKey>[coolantKey, k]);
      expect(p.fast, <int>[0x1201, 0x1102, 0x1206]);
      expect(p.slow, isNot(contains(0x1206)));
    }
    final ({List<int> fast, List<int> slow}) hidden =
        ConsultIIMetrics.pollPlan(layoutKeys: <MetricKey>[_hpKey, coolantKey]);
    expect(hidden.fast, <int>[0x1201, 0x1102]);
    expect(hidden.slow, isNot(contains(0x1206)));
    expect(ConsultIIMetrics.pollPlan(layoutKeys: const <MetricKey>[]).fast, <int>[0x1201, 0x1102]);
  });

  test('pollPlanPullsMAFForDerivedKeys', () {
    List<int> slow(List<MetricKey> keys) => ConsultIIMetrics.pollPlan(layoutKeys: keys).slow;
    expect(slow(<MetricKey>[_hpKey]), <int>[0x1209]);
    expect(slow(<MetricKey>[ConsultIIMetrics.fuelEconomy.key, _hpKey]), <int>[0x1209]);
    expect(slow(<MetricKey>[ConsultIIMetrics.instFuel.key]), <int>[0x1209]);
    expect(slow(<MetricKey>[ConsultIIMetrics.fuelUsed.key]), <int>[0x1209]);
    expect(slow(const <MetricKey>[]), isEmpty);
    expect(ConsultLayout.pickerKeys, containsAll(<MetricKey>[_hpKey, _maf]));
  });

  test('migrationReplacesMAFWithHPOnce', () {
    final AppSettings s = AppSettingsDefaults.defaults.copyWith(
      transport: const BluetoothTransport(),
      vehicleProtocol: VehicleProtocol.nissanConsultII,
      layout: _layoutWithMAF(),
      hpMigrationDone: false,
    );
    final AppSettings loaded = s.reconcilingLayout();
    expect(loaded.hpMigrationDone, isTrue);
    expect(loaded.layout.strip, contains(_hpKey));
    expect(loaded.layout.strip, isNot(contains(_maf)));
    // The user puts MAF back: not migrated again.
    final AppSettings again = loaded.copyWith(
      layout: loaded.layout.copyWith(
        strip: <MetricKey>[for (final MetricKey k in loaded.layout.strip) k == _hpKey ? _maf : k],
      ),
    );
    final AppSettings kept = again.reconcilingLayout(from: loaded);
    expect(kept.layout.strip, contains(_maf));
    expect(kept.reconcilingLayout().layout.strip, contains(_maf));
  });

  test('migrationOfStoredConsultLayoutAndDefault', () {
    expect(ConsultLayout.standard.strip, contains(_hpKey));
    expect(ConsultLayout.standard.strip, isNot(contains(_maf)));
    final AppSettings s = AppSettingsDefaults.defaults.copyWith(
      vehicleProtocol: VehicleProtocol.standardOBD2,
      hpMigrationDone: false,
      protocolLayouts: <VehicleProtocol, GaugeLayout>{VehicleProtocol.nissanConsultII: _layoutWithMAF()},
    );
    final GaugeLayout? stored = s.reconcilingLayout().protocolLayouts[VehicleProtocol.nissanConsultII];
    expect(stored?.strip, contains(_hpKey));
  });
}
