// off_road_demo.dart. Port of OffRoadDemo.swift. SIMULATED phone sensor values for demo mode.
// Never mixed with real sensors.
import 'dart:math' as math;

import '../interfaces.dart';
import '../pid/core_types.dart';
import 'off_road_attitude.dart';

abstract final class OffRoadDemo {
  static const double cycleSeconds = 60;

  /// Gravity in phone axes at [t] seconds, as an upright phone would feel it.
  static Vector3 gravity(
    double t, {
    MountOrientation orientation = MountOrientation.portrait,
  }) {
    final a = attitude(t);
    final r = a.rollDegrees * math.pi / 180;
    final p = a.pitchDegrees * math.pi / 180;
    return OffRoadAttitude.deviceVector(
      Vector3(
        math.sin(r) * math.cos(p),
        -math.cos(r) * math.cos(p),
        math.sin(p),
      ),
      orientation,
    );
  }

  static Attitude attitude(double t) {
    final d = _drive(t);
    return Attitude(
      d * (14 * math.sin(t / 2.7) + 6 * math.sin(t / 1.3)),
      d * (11 * math.sin(t / 3.9 + 1) + 5 * math.sin(t / 1.7)),
    );
  }

  static PhoneLocation location(DateTime date, {required DateTime start}) {
    final t = date.timeIntervalSince(start);
    return PhoneLocation(
      date: date,
      speedMps: _drive(t) * (16 + 5 * math.sin(t / 6)) / 3.6,
      speedAccuracy: 0.5,
      courseDegrees: _direction(t),
      courseAccuracy: 5,
      altitudeMeters: 420 + 35 * math.sin(t / 90),
      verticalAccuracy: 6,
    );
  }

  static PhoneCompass compass(DateTime date, {required DateTime start}) =>
      PhoneCompass(
        date: date,
        trueHeading: _direction(date.timeIntervalSince(start)),
        accuracy: 10,
      );

  static double _direction(double t) => 245 + 40 * math.sin(t / 40);

  /// 0 standing, 1 driving. Each cycle starts with 12 s of standing.
  static double _drive(double t) {
    final s = t - (t / cycleSeconds).floorToDouble() * cycleSeconds;
    final ramp =
        math.min((s - 12) / 6, (cycleSeconds - s) / 6).clamp(0.0, 1.0);
    return ramp * ramp * (3 - 2 * ramp);
  }
}
