// motion_source.dart. Gravity from the gravity sensor, or from the accelerometer on a phone without
// one. The native side of the gravity sensor is GravityChannel.kt.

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

class GravityMotionSource implements MotionSource {
  /// [native] gives x, y, z in m/s2 and an error when the phone has no gravity sensor.
  GravityMotionSource({
    Stream<Object?>? native,
    Stream<Vector3> Function()? accelerometer,
  })  : _native = native ??
            const EventChannel('patrolhud/gravity/events')
                .receiveBroadcastStream(),
        _accelerometer = accelerometer ?? _rawAccelerometer {
    _samples = StreamController<Vector3>.broadcast(
      onListen: _start,
      onCancel: _stop,
    );
  }

  static const double _g = 9.80665;

  final Stream<Object?> _native;
  final Stream<Vector3> Function() _accelerometer;
  late final StreamController<Vector3> _samples;
  StreamSubscription<Object?>? _source;
  bool _hasNoGravitySensor = false;

  /// True when the first sample arrives in time. A phone without the sensors gives an error.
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

  @override
  Stream<Vector3> get gravity => _samples.stream;

  void _start() {
    if (_hasNoGravitySensor) {
      _useAccelerometer();
      return;
    }
    _source = _native.listen(
      (event) {
        if (event is! List<Object?> || event.length < 3) return;
        final x = event[0];
        final y = event[1];
        final z = event[2];
        if (x is num && y is num && z is num) {
          _samples.add(_down(x.toDouble(), y.toDouble(), z.toDouble()));
        }
      },
      onError: (Object _) {
        if (_hasNoGravitySensor) return;
        _hasNoGravitySensor = true;
        _stop();
        if (_samples.hasListener) _useAccelerometer();
      },
    );
  }

  void _useAccelerometer() {
    _source = _accelerometer().listen(_samples.add, onError: _samples.addError);
  }

  void _stop() {
    final old = _source;
    _source = null;
    if (old != null) unawaited(old.cancel().catchError((Object _) {}));
  }

  /// Android measures the push upwards, so the sign is turned to point down.
  static Vector3 _down(double x, double y, double z) =>
      Vector3(-x / _g, -y / _g, -z / _g);

  static Stream<Vector3> _rawAccelerometer() => accelerometerEventStream(
        samplingPeriod: const Duration(milliseconds: 33),
      ).map((AccelerometerEvent e) => _down(e.x, e.y, e.z));
}
