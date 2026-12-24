import 'package:app/app/services/location_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;

geo.Position position({double heading = 90, double accuracy = 0}) =>
    geo.Position(
      latitude: 25,
      longitude: 55,
      timestamp: DateTime.utc(2026),
      accuracy: 5,
      altitude: 10,
      altitudeAccuracy: 3,
      heading: heading,
      headingAccuracy: accuracy,
      speed: 20,
      speedAccuracy: accuracy,
    );

void main() {
  group('phoneLocationOf', () {
    test('before API 26 speed and course need no accuracy', () {
      final fix = phoneLocationOf(position(), sdk: 25);
      expect(fix.speedMps, 20);
      expect(fix.speedAccuracy, 0);
      expect(fix.courseDegrees, 90);
      expect(fix.courseAccuracy, 0);
    });

    test('before API 26 a course of 0 without accuracy is no course', () {
      final fix = phoneLocationOf(position(heading: 0), sdk: 25);
      expect(fix.courseDegrees, -1);
      expect(fix.speedMps, 20);
    });

    test('from API 26, or when unknown, accuracy 0 makes them invalid', () {
      for (final sdk in <int>[0, 26, 34]) {
        final fix = phoneLocationOf(position(), sdk: sdk);
        expect(fix.speedMps, -1, reason: 'sdk $sdk');
        expect(fix.courseDegrees, -1, reason: 'sdk $sdk');
      }
      final known = phoneLocationOf(position(accuracy: 0.5), sdk: 34);
      expect(known.speedMps, 20);
      expect(known.courseDegrees, 90);
    });
  });
}
