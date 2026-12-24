// acceleration_gps.dart. GPS speed for the acceleration test, on only while a test is active
// (Swift: AccelerationGPS.swift).

import 'dart:async';

import '../../core/interfaces.dart';
import '../../core/vehicle/acceleration_test.dart';

class AccelerationGps {
  AccelerationGps({required this.location});

  final LocationSource location;
  StreamSubscription<PhoneLocation>? _subscription;
  int _generation = 0;

  /// Delivers only fixes that pass the accuracy gate. Without permission nothing arrives and the
  /// car speed is used.
  Future<void> start(void Function(AccelerationPoint point) onPoint) async {
    stop();
    final generation = _generation;
    var permission = await location.permission();
    if (generation != _generation) return;
    if (permission == LocationPermission.notAsked) {
      permission = await location.request();
    }
    if (generation != _generation || permission != LocationPermission.granted) {
      return;
    }
    _subscription = location.fixes.listen(
      (PhoneLocation fix) {
        if (!AccelerationTest.gpsIsGood(
          speed: fix.speedMps,
          horizontalAccuracy: fix.horizontalAccuracy,
          speedAccuracy: fix.speedAccuracy,
        )) {
          return;
        }
        onPoint(
          AccelerationPoint(
            time: fix.date,
            kmh: fix.speedMps * 3.6,
            source: AccelerationSource.gps,
          ),
        );
      },
      onError: (Object _) {},
    );
  }

  /// Safe at any time, also while [start] is still asking.
  void stop() {
    _generation += 1;
    final old = _subscription;
    _subscription = null;
    if (old != null) unawaited(old.cancel());
  }
}
