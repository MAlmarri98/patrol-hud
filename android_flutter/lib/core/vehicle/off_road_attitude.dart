// off_road_attitude.dart. Port of OffRoadAttitude.swift. Roll and pitch from the gravity vector.
//
// Screen axes: x right, y up, z toward the driver (rear of the car).
// Roll + = right side low. Pitch + = nose up.
import 'dart:math' as math;

import '../interfaces.dart';
import '../pid/core_types.dart';

double _degrees(double radians) => radians * 180 / math.pi;

extension OffRoadVector on Vector3 {
  double dot(Vector3 o) => x * o.x + y * o.y + z * o.z;

  Vector3 cross(Vector3 o) =>
      Vector3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  Vector3 plus(Vector3 o) => Vector3(x + o.x, y + o.y, z + o.z);

  Vector3 minus(Vector3 o) => Vector3(x - o.x, y - o.y, z - o.z);

  Vector3 scaled(double f) => Vector3(x * f, y * f, z * f);

  double get length => math.sqrt(dot(this));

  /// Null when the vector has no usable direction.
  Vector3? get normalised {
    final l = length;
    if (!l.isFinite || l <= 0.1) return null;
    return scaled(1 / l);
  }

  double angleDegreesTo(Vector3 o) =>
      _degrees(math.atan2(cross(o).length, dot(o)));
}

abstract final class OffRoadAttitude {
  /// Phone axes to screen axes.
  static Vector3 screenVector(Vector3 device, MountOrientation orientation) =>
      switch (orientation) {
        MountOrientation.portrait => device,
        MountOrientation.landscapeRight =>
          Vector3(-device.y, device.x, device.z),
        MountOrientation.landscapeLeft =>
          Vector3(device.y, -device.x, device.z),
      };

  /// Screen axes to phone axes, the inverse of [screenVector].
  static Vector3 deviceVector(Vector3 screen, MountOrientation orientation) =>
      switch (orientation) {
        MountOrientation.portrait => screen,
        MountOrientation.landscapeRight =>
          Vector3(screen.y, -screen.x, screen.z),
        MountOrientation.landscapeLeft =>
          Vector3(-screen.y, screen.x, screen.z),
      };

  /// Tilt of the car, from gravity now and gravity on level ground (both in screen axes).
  static Attitude? attitude({
    required Vector3 gravity,
    required Vector3 level,
  }) {
    final g = gravity.normalised;
    final l = level.normalised;
    if (g == null || l == null) return null;
    final up = l.scaled(-1);
    const edge = Vector3(1, 0, 0);
    final horizontal = edge.minus(up.scaled(edge.dot(up)));
    if (horizontal.length < 0.3) return null;
    final right = horizontal.normalised;
    if (right == null) return null;
    final back = right.cross(up);
    final roll = _degrees(math.atan2(g.dot(right), -g.dot(up)));
    final pitch = _degrees(math.asin(g.dot(back).clamp(-1.0, 1.0)));
    return Attitude(roll, pitch);
  }

  /// Level used before the driver has set one: a flat or an upright phone.
  static ({Vector3 level, bool isFlat}) defaultLevel(
    Vector3 gravity, {
    required bool wasFlat,
  }) {
    final isFlat = wasFlat ? gravity.z <= -0.7 : gravity.z < -0.9;
    return (
      level: isFlat ? const Vector3(0, 0, -1) : const Vector3(0, -1, 0),
      isFlat: isFlat,
    );
  }
}

/// Low-pass filter on the direction of gravity, so bumps do not move the display.
class GravityFilter {
  static const double tau = 0.5;
  static const double maxGap = 1;

  Vector3? _value;
  DateTime? _last;
  DateTime? _startedAt;

  Vector3? get value => _value;
  DateTime? get startedAt => _startedAt;

  Vector3 add(Vector3 gravity, DateTime date) {
    final raw = gravity.normalised;
    if (raw == null) return _value ?? gravity;
    final old = _value;
    final last = _last;
    if (old == null || last == null) return _restart(raw, date);
    final dt = date.timeIntervalSince(last);
    if (dt.abs() > maxGap) return _restart(raw, date);
    if (dt <= 0) return old;
    final alpha = 1 - math.exp(-dt / tau);
    final next = old.plus(raw.minus(old).scaled(alpha)).normalised;
    if (next == null) return _restart(raw, date);
    _value = next;
    _last = date;
    return next;
  }

  void reset() {
    _value = null;
    _last = null;
    _startedAt = null;
  }

  Vector3 _restart(Vector3 raw, DateTime date) {
    _value = raw;
    _last = date;
    _startedAt = date;
    return raw;
  }
}

/// Whole degrees that do not flicker between two numbers.
class HeldDegree {
  int? _shown;

  int? show(double? value) {
    if (value == null || !value.isFinite || value.abs() >= 100000) {
      _shown = null;
      return null;
    }
    final shown = _shown;
    if (shown != null && (value - shown).abs() < 0.6 - 1e-9) return shown;
    final next = value.round();
    _shown = next;
    return next;
  }
}

extension TiltMaxAdding on TiltMax {
  TiltMax adding(Attitude a) => TiltMax(
        left: math.max(left, -a.rollDegrees),
        right: math.max(right, a.rollDegrees),
        up: math.max(up, a.pitchDegrees),
        down: math.max(down, -a.pitchDegrees),
      );

  /// The larger of the two, side by side.
  TiltMax merged(TiltMax o) => TiltMax(
        left: math.max(left, o.left),
        right: math.max(right, o.right),
        up: math.max(up, o.up),
        down: math.max(down, o.down),
      );
}
