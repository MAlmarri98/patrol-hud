// off_road_heading.dart. Port of OffRoadHeading.swift. Heading from the GPS course while driving,
// from the compass while standing.
import '../interfaces.dart';
import '../pid/core_types.dart';

extension OffRoadLocation on PhoneLocation {
  bool _isFresh(DateTime now, double seconds) =>
      now.timeIntervalSince(date).abs() <= seconds;

  double? validSpeedKmh(DateTime now) =>
      speedMps.isFinite &&
              speedMps >= 0 &&
              speedAccuracy >= 0 &&
              _isFresh(now, 3)
          ? speedMps * 3.6
          : null;

  double? validAltitude(DateTime now) =>
      altitudeMeters.isFinite &&
              verticalAccuracy > 0 &&
              verticalAccuracy <= 50 &&
              _isFresh(now, 10)
          ? altitudeMeters
          : null;

  double? validCourse(DateTime now) =>
      courseDegrees.isFinite &&
              courseDegrees >= 0 &&
              courseAccuracy >= 0 &&
              courseAccuracy <= 20 &&
              _isFresh(now, 3)
          ? courseDegrees
          : null;
}

class OffRoadHeading {
  OffRoadHeading();

  static const double _movingAboveKmh = 8;
  static const double _stoppedBelowKmh = 5;
  static const double _compassGoodDegrees = 20;
  static const List<String> _names = <String>[
    'N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW', //
  ];

  bool _isMoving = false;

  OffRoadHeading copy() => OffRoadHeading().._isMoving = _isMoving;

  HeadingResult? resolve({
    required PhoneLocation? location,
    required PhoneCompass? compass,
    required DateTime now,
  }) {
    final speed = location?.validSpeedKmh(now);
    _isMoving = speed != null &&
        speed >= (_isMoving ? _stoppedBelowKmh : _movingAboveKmh);
    final course = location?.validCourse(now);
    if (_isMoving && course != null) {
      return HeadingResult(wrapped(course), HeadingSource.gps);
    }
    if (compass == null ||
        !compass.trueHeading.isFinite ||
        compass.trueHeading < 0 ||
        !(compass.accuracy >= 0)) {
      return null;
    }
    return HeadingResult(
      wrapped(compass.trueHeading),
      HeadingSource.compass,
      isInaccurate: compass.accuracy > _compassGoodDegrees,
    );
  }

  static String cardinal(double degrees) => degrees.isFinite
      ? _names[(wrapped(degrees) / 45).round() % _names.length]
      : '';

  static int wholeDegrees(double degrees) =>
      degrees.isFinite ? wrapped(degrees).round() % 360 : 0;

  /// 0 up to 360.
  static double wrapped(double degrees) {
    final r = degrees.remainder(360);
    return r < 0 ? r + 360 : r;
  }
}
