// fuel_economy.dart. Port of FuelEconomy.swift. Pure estimates derived from the Consult MAF reading
// (0x1209, g/s) and vehicle speed (0x1102):
//   - Estimated horsepower (rule of thumb, not a dyno number).
//   - Approximate fuel use (L/h, L/100 km) with a trip average and a rolling history for the graph.
//
// Fuel model. Primary: injector pulse width (Consult 0x1206, ms). TB48DE: 6 cylinders, sequential, one
// injection per cylinder per 2 revs, so injector-ms per minute = PW x RPM/2 x 6. One learned constant k
// (liters per injector-ms) converts it to fuel; nothing about injector flow or dead time is hardcoded.
//   - Learning: the user enters one fill-up (default 125 L over 620 km = 20.16 L/100 km). After
//     `minCalibrationKm` driven with the injector method, k = target * km/100 / total injector-ms, so the
//     long-run average equals it.
//   - Seed (before that distance): k = MAF-method liters / injector-ms over the same samples, so early
//     numbers match the airflow method (L/h = MAF g/s x 3600 / (14.7 x 745)).
//   - Fuel cut (PW ~ 0, or near zero above idle while coasting) is 0 L/h.
//   - No 0x1206: MAF x (1 + (STFT+LTFT)/100) x a learned MAF scale (same fill-up fit).
// Range and tank level live in fuel_tank.dart. The caller must not call `advance` while the estimates are
// not valid (ConsultIIMetrics.estimatesValid): these formulas only fit the TB48DE.

import 'dart:math' as math;

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';

abstract final class HorsepowerEstimator {
  /// Standard petrol rule of thumb: about 1.25 hp per g/s of intake air.
  static const double hpPerGramPerSecond = 1.25;

  static const String label = 'HP (est.)';

  /// Estimated hp from MAF g/s, clamped to >= 0. Null when the reading is not finite.
  static double? hp({required double mafGramsPerSecond}) {
    if (!mafGramsPerSecond.isFinite) return null;
    return math.max(0.0, mafGramsPerSecond * hpPerGramPerSecond);
  }
}

abstract final class FuelEconomy {
  /// Stoichiometric air/fuel ratio for petrol.
  static const double airFuelRatio = 14.7;

  /// Petrol density in grams per liter.
  static const double fuelDensityGramsPerLiter = 745;

  /// Accumulated distance needed before the learned values replace the seed.
  static const double minCalibrationKm = 20;

  /// Below this speed the card shows L/h instead of L/100 km.
  static const double movingSpeedKmh = 5;
  static const double defaultCalibrationLiters = 125;
  static const double defaultCalibrationKm = 620;

  /// TB48DE: 6 cylinders, one injection per cylinder per 2 revolutions.
  static const double cylinders = 6;

  /// Pulse width (ms) below which the injectors are treated as cut.
  static const double cutPulseMs = 0.3;

  /// Near-zero pulse width that counts as fuel cut when RPM is above idle and the car is moving.
  static const double coastPulseMs = 0.8;
  static const double idleRPM = 1100;

  /// Raw fuel rate in L/h = MAF g/s * 3600 / (14.7 * 745).
  static double? rawLitersPerHour({required double mafGramsPerSecond}) {
    if (!mafGramsPerSecond.isFinite) return null;
    return math.max(0.0, mafGramsPerSecond) * 3600 / (airFuelRatio * fuelDensityGramsPerLiter);
  }

  /// Injector-ms per minute = PW x RPM / 2 x cylinders.
  static double injectorMsPerMinute({required double pulseMs, required double rpm}) =>
      math.max(0.0, pulseMs) * math.max(0.0, rpm) / 2 * cylinders;

  static bool isFuelCut({required double pulseMs, required double rpm, required double? speedKmh}) {
    if (pulseMs < cutPulseMs) return true;
    return pulseMs < coastPulseMs && rpm > idleRPM && (speedKmh ?? 0) > movingSpeedKmh;
  }

  /// L/h from injector-ms per minute and k (liters per injector-ms).
  static double litersPerHour({required double k, required double injectorMsPerMinute}) =>
      k * injectorMsPerMinute * 60;

  /// Target consumption in L/100 km from a fill-up (null when either value is not positive).
  static double? targetLitersPer100({required double liters, required double km}) {
    if (!liters.isFinite || !km.isFinite || liters <= 0 || km <= 0) return null;
    return liters / km * 100;
  }

  /// MAF scale: 1.0 until `minCalibrationKm` is accumulated or without a target.
  static double calibrationFactor({required FuelTotals totals, required double? targetLitersPer100}) {
    if (targetLitersPer100 == null || totals.km < minCalibrationKm || totals.rawLiters <= 0) return 1;
    final double rawAverage = totals.rawLiters / totals.km * 100;
    return math.min(5.0, math.max(0.2, targetLitersPer100 / rawAverage));
  }

  /// Learned k (L per injector-ms): null until `minCalibrationKm` was driven with the injector method.
  static double? learnedK({required FuelTotals totals, required double? targetLitersPer100}) {
    if (targetLitersPer100 == null || totals.injectorKm < minCalibrationKm || totals.injectorMs <= 0) {
      return null;
    }
    return targetLitersPer100 * totals.injectorKm / 100 / totals.injectorMs;
  }

  /// Seed k: MAF-method liters per injector-ms over the same samples.
  static double? seedK({required FuelTotals totals}) {
    if (totals.seedMs <= 0 || totals.seedLiters <= 0) return null;
    return totals.seedLiters / totals.seedMs;
  }

  /// k in use: learned when available, else the seed.
  static double? k({required FuelTotals totals, required double? targetLitersPer100}) =>
      learnedK(totals: totals, targetLitersPer100: targetLitersPer100) ?? seedK(totals: totals);

  /// L/100 km when moving faster than 5 km/h, otherwise L/h. [litersPerHour] is already calibrated.
  static FuelDisplay display({required double litersPerHour, required double? speedKmh}) {
    if (speedKmh != null && speedKmh > movingSpeedKmh) {
      return FuelDisplay(FuelDisplayUnit.litersPer100, litersPerHour / speedKmh * 100);
    }
    return FuelDisplay(FuelDisplayUnit.litersPerHour, litersPerHour);
  }
}

/// What one `advance` added: calibrated liters (null without a fuel reading) and km (whenever speed is known).
class FuelStep extends Value {
  const FuelStep({this.liters, this.km = 0});

  final double? liters;
  final double km;

  @override
  List<Object?> get props => <Object?>[liters, km];
}

/// Live state for the fuel card, the fuel tiles and the HP tile. Call `advance` on the app's periodic tick.
class FuelTracker implements FuelView {
  FuelTracker({this.totals = const FuelTotals()});

  /// Rolling graph window in seconds.
  static const double window = 12 * 60;

  /// Smoothing weight per advance (0.5 s ticks, about 1 s time constant).
  static const double alpha = 0.4;
  static const double hpAlpha = 0.3;
  static const double maxStep = 2;
  static const double pointInterval = 2;

  /// Trip average needs at least this distance to be meaningful.
  static const double minTripKm = 0.3;

  /// Persisted totals (the app stores these in `AppSettings`).
  @override
  FuelTotals totals;

  double? _hp;
  double? _smoothed;
  FuelMethod? _method;
  double? _speedKmh;
  List<FuelPoint> _history = const <FuelPoint>[];
  double _usedLiters = 0;
  FuelStep _lastStep = const FuelStep();
  double _tripLiters = 0;
  double _tripKm = 0;
  DateTime? _lastDate;
  DateTime? _lastPointDate;
  DateTime? _lastSpeedDate;

  @override
  double? get hp => _hp;

  /// Smoothed calibrated rate in L/h.
  @override
  double? get smoothedLitersPerHour => _smoothed;

  @override
  FuelMethod? get method => _method;

  @override
  double? get speedKmh => _speedKmh;

  /// A new list whenever it changes, so a view may keep the old one for comparison.
  @override
  List<FuelPoint> get history => _history;

  /// Calibrated liters used since this tracker was created (a new session starts a new tracker).
  @override
  double get usedLiters => _usedLiters;

  FuelStep get lastStep => _lastStep;

  @override
  double get tripLiters => _tripLiters;

  @override
  double get tripKm => _tripKm;

  /// Feeds one set of fresh readings. [maf] g/s, [speed] km/h, [rpm], [pulseMs] (Consult 0x1206), trims in %.
  /// Any may be null. Totals are accumulated only when the pieces needed for each ratio are present.
  void advance({
    required double? maf,
    required double? speed,
    double? rpm,
    double? pulseMs,
    double? stft,
    double? ltft,
    required DateTime now,
    required double? target,
  }) {
    _speedKmh = speed;
    final double? goodSpeed = _finite(speed);
    double stepKm = 0;
    if (goodSpeed != null) {
      final DateTime? last = _lastSpeedDate;
      if (last != null) {
        final double dt = now.timeIntervalSince(last);
        if (dt > 0 && dt <= maxStep) stepKm = math.max(0.0, goodSpeed) * dt / 3600;
      }
      _lastSpeedDate = now;
    } else {
      _lastSpeedDate = null;
    }
    _lastStep = FuelStep(km: stepKm);

    final double? goodMaf = _finite(maf);
    final double? rawHP = goodMaf == null ? null : HorsepowerEstimator.hp(mafGramsPerSecond: goodMaf);
    if (rawHP != null) {
      final double? old = _hp;
      _hp = math.max(0.0, old == null ? rawHP : old + hpAlpha * (rawHP - old));
    } else {
      _hp = null;
    }

    final double trim = math.min(50.0, math.max(-50.0, (_finite(stft) ?? 0.0) + (_finite(ltft) ?? 0.0)));
    final double? rawLph = goodMaf == null ? null : FuelEconomy.rawLitersPerHour(mafGramsPerSecond: goodMaf);
    final double? mafLph = rawLph == null ? null : rawLph * (1 + trim / 100);
    double? msPerMin;
    bool cut = false;
    final double? pulse = _finite(pulseMs);
    final double? revs = _finite(rpm);
    if (pulse != null && revs != null) {
      cut = FuelEconomy.isFuelCut(pulseMs: pulse, rpm: revs, speedKmh: speed);
      msPerMin = cut ? 0.0 : FuelEconomy.injectorMsPerMinute(pulseMs: pulse, rpm: revs);
    }
    if (mafLph == null && msPerMin == null) {
      _smoothed = null;
      _method = null;
      _lastDate = null;
      return;
    }

    final DateTime? previous = _lastDate;
    _lastDate = now;
    final double elapsed = previous == null ? 0.0 : now.timeIntervalSince(previous);
    final double? step = elapsed > 0 && elapsed <= maxStep ? elapsed : null;
    if (step != null) _accumulate(step, mafLph: mafLph, msPerMin: msPerMin, cut: cut, speed: goodSpeed);

    // Instant calibrated rate.
    final double lph;
    final double? k = FuelEconomy.k(totals: totals, targetLitersPer100: target);
    if (msPerMin != null && k != null) {
      lph = FuelEconomy.litersPerHour(k: k, injectorMsPerMinute: msPerMin);
      _method = FuelMethod.injector;
    } else if (mafLph != null) {
      lph = mafLph * FuelEconomy.calibrationFactor(totals: totals, targetLitersPer100: target);
      _method = FuelMethod.maf;
    } else {
      _smoothed = null;
      _method = null;
      return;
    }
    final double? before = _smoothed;
    final double rate = before == null ? lph : before + alpha * (lph - before);
    _smoothed = rate;

    if (step == null) return;
    final double liters = lph * step / 3600;
    _usedLiters += liters;
    _lastStep = FuelStep(liters: liters, km: stepKm);
    if (goodSpeed == null) return;
    _tripLiters += liters;
    _tripKm += math.max(0.0, goodSpeed) * step / 3600;
    _addPoint(now, speed: goodSpeed, rate: rate);
  }

  void _accumulate(
    double dt, {
    required double? mafLph,
    required double? msPerMin,
    required bool cut,
    required double? speed,
  }) {
    double rawLiters = totals.rawLiters;
    double km = totals.km;
    double injectorMs = totals.injectorMs;
    double injectorKm = totals.injectorKm;
    double seedLiters = totals.seedLiters;
    double seedMs = totals.seedMs;
    if (speed != null) {
      final double driven = math.max(0.0, speed) * dt / 3600;
      if (mafLph != null) {
        rawLiters += mafLph * dt / 3600;
        km += driven;
      }
      if (msPerMin != null) {
        injectorMs += msPerMin * dt / 60;
        injectorKm += driven;
      }
    }
    if (msPerMin != null && !cut && mafLph != null) {
      seedLiters += mafLph * dt / 3600;
      seedMs += msPerMin * dt / 60;
    }
    totals = FuelTotals(
      rawLiters: rawLiters,
      km: km,
      injectorMs: injectorMs,
      injectorKm: injectorKm,
      seedLiters: seedLiters,
      seedMs: seedMs,
    );
  }

  void _addPoint(DateTime now, {required double speed, required double rate}) {
    final DateTime cutoff = now.addingTimeInterval(-window);
    final DateTime? last = _lastPointDate;
    final bool due = last == null || now.timeIntervalSince(last) >= pointInterval;
    final bool add = speed > FuelEconomy.movingSpeedKmh && due;
    final bool trim = _history.isNotEmpty && _history.first.date.isBefore(cutoff);
    if (!add && !trim) return;
    if (add) _lastPointDate = now;
    _history = <FuelPoint>[
      for (final FuelPoint p in _history)
        if (!p.date.isBefore(cutoff)) p,
      if (add) FuelPoint(now, rate / speed * 100),
    ];
  }

  /// What the card shows right now (L/100 km while moving, else L/h).
  @override
  FuelDisplay? display() {
    final double? rate = _smoothed;
    return rate == null ? null : FuelEconomy.display(litersPerHour: rate, speedKmh: _speedKmh);
  }

  /// Smoothed instant L/100 km, only while moving.
  @override
  double? get instantLitersPer100 {
    final FuelDisplay? shown = display();
    return shown != null && shown.unit == FuelDisplayUnit.litersPer100 ? shown.value : null;
  }

  /// Trip average in L/100 km, null before `minTripKm`.
  @override
  double? get tripAverage => _tripKm >= minTripKm ? _tripLiters / _tripKm * 100 : null;

  /// k in use (liters per injector-ms), null until a seed exists.
  double? currentK({required double? target}) => FuelEconomy.k(totals: totals, targetLitersPer100: target);

  /// Calibrated vs raw factor of the method in use (injector: learned k / seed k; MAF: MAF scale).
  @override
  double calibrationVsRaw(double? target) {
    if (_method == FuelMethod.injector) {
      final double? learned = FuelEconomy.learnedK(totals: totals, targetLitersPer100: target);
      final double? seed = FuelEconomy.seedK(totals: totals);
      if (learned != null && seed != null) return learned / seed;
    }
    if (_method == FuelMethod.maf) {
      return FuelEconomy.calibrationFactor(totals: totals, targetLitersPer100: target);
    }
    return 1;
  }

  /// Starts a new trip average and an empty graph (totals and fuel used are kept).
  void resetTrip() {
    _tripLiters = 0;
    _tripKm = 0;
    _history = const <FuelPoint>[];
    _lastDate = null;
    _lastPointDate = null;
  }

  /// "Reset learning": clears the accumulated totals.
  void resetLearning() => totals = const FuelTotals();

  static double? _finite(double? v) => v != null && v.isFinite ? v : null;
}
