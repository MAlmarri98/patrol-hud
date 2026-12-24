// motion_source.dart. Gravity from the accelerometer.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/interfaces.dart';

class InactiveMotionSource implements MotionSource {
  const InactiveMotionSource();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Stream<Vector3> get gravity => const Stream<Vector3>.empty();
}

class AccelerometerMotionSource implements MotionSource {
  const AccelerometerMotionSource();

  static const double _g = 9.80665;

  /// True when the first sample arrives in time. A phone without the sensor gives an error.
  @override
  Future<bool> isAvailable() async {
    try {
      await gravity.first.timeout(const Duration(seconds: 2));
      return true;
    } on TimeoutException {
      return false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } on StateError {
      return false;
    }
  }

  /// Android measures the push upwards, so the sign is turned to point down.
  @override
  Stream<Vector3> get gravity => accelerometerEventStream(
        samplingPeriod: const Duration(milliseconds: 33),
      ).map(
        (AccelerometerEvent e) => Vector3(-e.x / _g, -e.y / _g, -e.z / _g),
      );
}
