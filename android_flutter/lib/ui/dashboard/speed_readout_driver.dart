import '../../core/elm/consult_ii_metrics.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../../core/vehicle/speed_smoother.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// The big speed number: smoothed between readings, and red while over the limit.
class SpeedReadoutDriver {
  final SpeedSmoother _smoother = SpeedSmoother();
  final OverLimitLatch _latch = OverLimitLatch();

  static const int _consultThrottle = 0x120F;

  String text(
    Reading reading, {
    required VehicleSnapshot snapshot,
    required GPSSpeedFix? gps,
    required DateTime now,
  }) {
    final value = reading.value;
    final date = reading.date;
    if (reading.status != ReadingStatus.fresh || value == null || date == null) {
      _smoother.reset();
      return ReadingFormatter.string(reading, decimals: 0);
    }
    if (gps != null) {
      _smoother.addGPS(
          kmh: gps.kmh, speedAccuracy: gps.speedAccuracy, at: gps.date);
    }
    final rpm = snapshot.standard(MetricID.rpm);
    final rpmValue = rpm.value;
    final rpmDate = rpm.date;
    if (rpm.status == ReadingStatus.fresh &&
        rpmValue != null &&
        rpmDate != null) {
      _smoother.addRPM(rpmValue, at: rpmDate);
    }
    final throttleKeys = <MetricKey?>[
      const StandardMetric(MetricID.throttle),
      ConsultIIMetrics.key(_consultThrottle),
    ];
    for (final key in throttleKeys) {
      if (key == null) continue;
      final throttle = snapshot.reading(key);
      final v = throttle.value;
      final d = throttle.date;
      if (throttle.status == ReadingStatus.fresh && v != null && d != null) {
        _smoother.addThrottle(v, at: d);
        break;
      }
    }
    _smoother.add(value, at: date);
    return ReadingFormatter.number(_smoother.value(at: now) ?? value,
            decimals: 0) ??
        ReadingFormatter.placeholder;
  }

  Color color(
    Reading reading, {
    required bool isOver,
    required DateTime now,
    required HUDPalette palette,
  }) {
    final over = _latch.update(isOver: isOver, now: now);
    if (reading.status != ReadingStatus.fresh) return palette.stale;
    return over ? palette.crit : palette.textPrimary;
  }
}
