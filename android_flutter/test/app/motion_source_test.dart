import 'dart:async';

import 'package:app/app/services/motion_source.dart';
import 'package:app/core/interfaces.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/drain.dart';

void main() {
  group('GravityMotionSource', () {
    test('uses the gravity sensor, in g and pointing down', () async {
      final native = StreamController<Object?>.broadcast();
      var fallbacks = 0;
      final source = GravityMotionSource(
        native: native.stream,
        accelerometer: () {
          fallbacks += 1;
          return const Stream<Vector3>.empty();
        },
      );
      final seen = <Vector3>[];
      final sub = source.gravity.listen(seen.add);
      native.add(<double>[0, 9.80665, -9.80665]);
      await drain();
      expect(seen.single.y, closeTo(-1, 1e-9));
      expect(seen.single.z, closeTo(1, 1e-9));
      expect(fallbacks, 0);
      await sub.cancel();
      expect(native.hasListener, isFalse);
      await native.close();
    });

    test('falls back to the accelerometer without a gravity sensor', () async {
      final accelerometer = StreamController<Vector3>.broadcast();
      final source = GravityMotionSource(
        native: Stream<Object?>.error(PlatformException(code: 'no_gravity')),
        accelerometer: () => accelerometer.stream,
      );
      final seen = <Vector3>[];
      final errors = <Object>[];
      final sub = source.gravity.listen(seen.add, onError: errors.add);
      await drain();
      accelerometer.add(const Vector3(0, -1, 0));
      await drain();
      expect(seen.single.y, -1);
      expect(errors, isEmpty);
      await sub.cancel();
      expect(accelerometer.hasListener, isFalse);
      await accelerometer.close();
    });

    test('is not available when both sensors are missing', () async {
      final source = GravityMotionSource(
        native: Stream<Object?>.error(PlatformException(code: 'no_gravity')),
        accelerometer: () =>
            Stream<Vector3>.error(PlatformException(code: 'no_sensor')),
      );
      expect(await source.isAvailable(), isFalse);
    });
  });
}
