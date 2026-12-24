// fuel_tank.dart. Port of FuelTank.swift. Approximate tank level and range, counted from the last refuel
// the user entered. The data types are in interfaces.dart; `FuelTank` is immutable, so every change returns
// a new tank.
//   - Remaining liters = liters after that refuel minus the calibrated fuel used since (never below 0).
//   - Range = remaining / long-run L/100 km x 100. The ECU fuel level is never read.
//   - Every full refuel after the first one yields a fill-up sample (liters added and km since the previous
//     full) that feeds the calibration target in `AppSettings`.

import 'dart:math' as math;

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';

abstract final class FuelTankRules {
  static const double defaultCapacityLiters = 125;

  /// Averages outside this are entry mistakes or mostly unrecorded driving; they never reach the calibration.
  static const double minPlausibleLitersPer100 = 5;
  static const double maxPlausibleLitersPer100 = 50;
}

extension FillUpSamplePlausibility on FillUpSample {
  bool get isPlausible =>
      liters.isFinite &&
      km.isFinite &&
      liters > 0 &&
      km > 0 &&
      litersPer100 >= FuelTankRules.minPlausibleLitersPer100 &&
      litersPer100 <= FuelTankRules.maxPlausibleLitersPer100;
}

extension FuelTankLogic on FuelTank {
  double? rangeKm({required double? litersPer100}) {
    final double? left = remainingLiters;
    if (left == null || litersPer100 == null || !litersPer100.isFinite || litersPer100 <= 0) return null;
    return left / litersPer100 * 100;
  }

  /// Adds calibrated fuel and distance from one tracker step.
  FuelTank advance({required double liters, required double km}) => FuelTank(
        km: km.isFinite && km > 0 ? this.km + km : this.km,
        litersAtRefuel: litersAtRefuel,
        usedSinceRefuel: liters.isFinite && liters > 0 ? usedSinceRefuel + liters : usedSinceRefuel,
        lastRefuel: lastRefuel,
        lastFull: lastFull,
        partialLitersSinceFull: partialLitersSinceFull,
      );

  /// Records a refuel. Full: the tank is at [capacity]. Partial: remaining + liters, at most [capacity]
  /// (with no earlier refuel only the added liters are known). `sample` is the fill-up sample of a full
  /// refuel that follows another full one, or null when there is no plausible one. Ignored when [liters] is
  /// not positive.
  ({FuelTank tank, FillUpSample? sample}) refuel({
    required double liters,
    required bool full,
    double? odometerKm,
    required double capacity,
    required DateTime date,
  }) {
    if (!liters.isFinite || liters <= 0) return (tank: this, sample: null);
    final double? odometer = odometerKm != null && odometerKm.isFinite && odometerKm > 0 ? odometerKm : null;
    final RefuelRecord record = RefuelRecord(
      id: newUuid(),
      date: date,
      liters: liters,
      isFull: full,
      odometerKm: odometer,
      appKm: km,
    );
    if (!full) {
      final FuelTank partial = FuelTank(
        km: km,
        litersAtRefuel: math.min(capacity, (remainingLiters ?? 0.0) + liters),
        lastRefuel: record,
        lastFull: lastFull,
        partialLitersSinceFull: partialLitersSinceFull + liters,
      );
      return (tank: partial, sample: null);
    }
    final FuelTank filled = FuelTank(
      km: km,
      litersAtRefuel: capacity,
      lastRefuel: record,
      lastFull: record,
    );
    final RefuelRecord? previous = lastFull;
    if (previous == null) return (tank: filled, sample: null);
    final double? before = previous.odometerKm;
    final FillUpSample sample = FillUpSample(
      id: newUuid(),
      date: date,
      liters: liters + partialLitersSinceFull,
      km: odometer != null && before != null ? odometer - before : km - previous.appKm,
    );
    return (tank: filled, sample: sample.isPlausible ? sample : null);
  }
}
