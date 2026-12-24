import 'package:app/app/services/acceleration_gps.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/acceleration_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/drain.dart';
import '../support/fake_services.dart';
import '../support/vehicle_support_b.dart';

void main() {
  PhoneLocation fix({double speedAccuracy = 0.5}) => PhoneLocation(
        date: t0,
        horizontalAccuracy: 5,
        speedMps: 10,
        speedAccuracy: speedAccuracy,
      );

  test('only good fixes arrive, in km/h', () async {
    final location = FakeLocationSource();
    final gps = AccelerationGps(location: location);
    final points = <AccelerationPoint>[];
    await gps.start(points.add);
    location.events
      ..add(fix(speedAccuracy: -1))
      ..add(fix());
    await drain();
    expect(location.requestCount, 1);
    expect(points, hasLength(1));
    expect(points.single.kmh, closeTo(36, 1e-9));
    expect(points.single.time, t0);
    expect(points.single.source, AccelerationSource.gps);
    gps.stop();
    expect(location.events.hasListener, isFalse);
  });

  test('no permission, no GPS', () async {
    final location = FakeLocationSource()..current = LocationPermission.denied;
    await AccelerationGps(location: location).start((_) {});
    expect(location.requestCount, 0);
    expect(location.events.hasListener, isFalse);
  });

  test('a stop during the question wins', () async {
    final location = FakeLocationSource();
    final gps = AccelerationGps(location: location);
    final start = gps.start((_) {});
    gps.stop();
    await start;
    expect(location.events.hasListener, isFalse);
  });
}
