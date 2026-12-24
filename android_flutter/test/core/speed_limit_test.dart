// Port of SpeedLimitTests.swift.
import 'dart:convert';

import 'package:app/core/interfaces.dart';
import 'package:app/core/speedlimit/speed_limit.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

const GeoPoint _p = GeoPoint(lat: 25, lon: 55);

const SpeedLimitWay _eastWest = SpeedLimitWay(
  id: 1,
  maxspeedKmh: 60,
  geometry: <GeoPoint>[
    GeoPoint(lat: 25.0001, lon: 54.999),
    GeoPoint(lat: 25.0001, lon: 55.001),
  ],
);

const SpeedLimitWay _northSouth = SpeedLimitWay(
  id: 2,
  maxspeedKmh: 120,
  geometry: <GeoPoint>[
    GeoPoint(lat: 24.999, lon: 55.0002),
    GeoPoint(lat: 25.001, lon: 55.0002),
  ],
);

double? _limit(List<SpeedLimitWay> ways, double? course) =>
    SpeedLimitResolver.limit(ways: ways, at: _p, courseDegrees: course);

DateTime _at(double seconds) => DateTime.fromMillisecondsSinceEpoch(
      (seconds * 1000).round(),
      isUtc: true,
    );

void main() {
  test('parseMaxspeed', () {
    expect(SpeedLimitParser.parseMaxspeed('100'), 100);
    expect(SpeedLimitParser.parseMaxspeed(' 100 km/h '), 100);
    expect(SpeedLimitParser.parseMaxspeed('60 mph'), 97);
    expect(SpeedLimitParser.parseMaxspeed('30mph'), 48);
    for (final String raw in <String>[
      'none',
      'signals',
      'walk',
      'variable',
      '',
      'abc',
      '50;70',
      '-5',
      '0',
      '50 knots',
    ]) {
      expect(SpeedLimitParser.parseMaxspeed(raw), isNull, reason: raw);
    }
  });

  group('alert', () {
    bool update(SpeedLimitAlert alert, double? speed, {double? limit = 100}) =>
        alert.update(
          speedKmh: speed,
          limitKmh: limit,
          toleranceKmh: 5,
          enabled: true,
        );

    test('toleranceBoundaryIsStrict', () {
      final SpeedLimitAlert alert = SpeedLimitAlert(requiredConsecutive: 1);
      expect(update(alert, 105), isFalse);
      expect(update(alert, 105.1), isTrue);
    });

    test('debounceBothDirections', () {
      final SpeedLimitAlert alert = SpeedLimitAlert();
      expect(update(alert, 120), isFalse);
      expect(update(alert, 120), isTrue);
      expect(update(alert, 90), isTrue);
      expect(update(alert, 120), isTrue);
      expect(update(alert, 90), isTrue);
      expect(update(alert, 90), isFalse);
    });

    test('resetOnNilOrDisabled', () {
      final SpeedLimitAlert alert = SpeedLimitAlert();
      void makeOver() {
        update(alert, 120);
        expect(update(alert, 120), isTrue);
      }

      makeOver();
      expect(update(alert, null), isFalse);
      makeOver();
      expect(update(alert, 120, limit: null), isFalse);
      makeOver();
      expect(
        alert.update(
          speedKmh: 120,
          limitKmh: 100,
          toleranceKmh: 5,
          enabled: false,
        ),
        isFalse,
      );
      expect(update(alert, 120), isFalse);
    });
  });

  group('resolver', () {
    const List<SpeedLimitWay> both = <SpeedLimitWay>[_eastWest, _northSouth];

    test('nearestWayWithoutCourse', () {
      expect(_limit(both, null), 60);
      expect(_limit(both, -1), 60);
    });

    test('coursePreference', () {
      expect(_limit(both, 0), 120);
      expect(_limit(both, 180), 120);
      expect(_limit(both, 90), 60);
      expect(_limit(both, 270), 60);
    });

    test('courseFallsBackToNearest', () {
      expect(_limit(const <SpeedLimitWay>[_eastWest], 0), 60);
    });

    test('cutoffAndNilLimitSkipped', () {
      const SpeedLimitWay far = SpeedLimitWay(
        id: 3,
        maxspeedKmh: 80,
        geometry: <GeoPoint>[
          GeoPoint(lat: 25.001, lon: 54.999),
          GeoPoint(lat: 25.001, lon: 55.001),
        ],
      );
      final SpeedLimitWay noLimit =
          SpeedLimitWay(id: 4, geometry: _eastWest.geometry);
      expect(_limit(const <SpeedLimitWay>[far], null), isNull);
      expect(_limit(<SpeedLimitWay>[noLimit, far], null), isNull);
      expect(_limit(<SpeedLimitWay>[noLimit, _northSouth], null), 120);
      expect(
        SpeedLimitResolver.limit(
          ways: const <SpeedLimitWay>[far],
          at: _p,
          courseDegrees: null,
          maxDistanceMeters: 200,
        ),
        80,
      );
    });
  });

  test('parseOverpassJSON', () {
    const String json = '{"elements":['
        '{"type":"way","id":123,"tags":{"highway":"primary","maxspeed":"80"},'
        '"geometry":[{"lat":25.0,"lon":55.0},{"lat":25.1,"lon":55.1}]},'
        '{"type":"way","id":124,"tags":{"maxspeed":"signals"},'
        '"geometry":[{"lat":25.0,"lon":55.0},{"lat":25.1,"lon":55.1}]},'
        '{"type":"node","id":5,"lat":25.0,"lon":55.0},'
        '{"type":"way","id":125,"tags":{"maxspeed":"50"}}]}';
    final List<SpeedLimitWay> ways = OverpassCodec.parseWays(utf8.encode(json));
    expect(ways.map((SpeedLimitWay w) => w.id), <int>[123, 124]);
    expect(ways.first.maxspeedKmh, 80);
    expect(ways.first.geometry, hasLength(2));
    expect(ways.last.maxspeedKmh, isNull);
    for (final String bad in <String>['garbage', '', '{"elements":5}']) {
      expect(OverpassCodec.parseWays(utf8.encode(bad)), isEmpty);
    }
  });

  test('queryBodyAndBBox', () {
    final String body = OverpassCodec.queryBody(
      minLat: 1,
      minLon: 2,
      maxLat: 3,
      maxLon: 4,
    );
    expect(body, startsWith('data='));
    expect(body, isNot(contains(' ')));
    expect(body, isNot(contains('[')));
    expect(
      Uri.decodeComponent(body.substring(5)),
      '[out:json][timeout:15];way["highway"]["maxspeed"](1.0,2.0,3.0,4.0);'
      'out tags geom;',
    );

    final GeoBox equator = OverpassCodec.bbox(
      around: const GeoPoint(lat: 0, lon: 10),
      radiusMeters: 1000,
    );
    expect((equator.maxLat - equator.minLat) * 111320, closeTo(2000, 1));
    expect((equator.maxLon - equator.minLon) * 111320, closeTo(2000, 1));
    final GeoBox north = OverpassCodec.bbox(
      around: const GeoPoint(lat: 60, lon: 10),
      radiusMeters: 1000,
    );
    expect(
      north.maxLon - north.minLon,
      greaterThan((north.maxLat - north.minLat) * 1.9),
    );
  });

  test('cacheCoverage', () {
    final SpeedLimitAreaCache cache = SpeedLimitAreaCache();
    expect(cache.covers(_p, marginMeters: 100), isFalse);
    cache.store(
      ways: const <SpeedLimitWay>[_eastWest],
      bbox: OverpassCodec.bbox(around: _p, radiusMeters: 1000),
    );
    GeoPoint north(double meters) =>
        GeoPoint(lat: _p.lat + meters / 111320, lon: _p.lon);
    expect(cache.covers(_p, marginMeters: 100), isTrue);
    expect(cache.covers(north(800), marginMeters: 100), isTrue);
    expect(cache.covers(north(950), marginMeters: 100), isFalse);
    expect(
      cache.covers(const GeoPoint(lat: 26, lon: 55), marginMeters: 100),
      isFalse,
    );
  });

  test('throttleBackoff', () {
    final RequestThrottle throttle = RequestThrottle();
    const double t0 = 1000;
    expect(throttle.canRequest(_at(t0)), isTrue);
    throttle.recordFailure(_at(t0));
    expect(throttle.canRequest(_at(t0 + 9)), isFalse);
    expect(throttle.canRequest(_at(t0 + 10)), isTrue);
    throttle.recordFailure(_at(t0 + 10));
    expect(throttle.canRequest(_at(t0 + 29)), isFalse);
    expect(throttle.canRequest(_at(t0 + 30)), isTrue);
    double last = t0 + 30;
    for (int i = 0; i < 10; i++) {
      last += 1;
      throttle.recordFailure(_at(last));
    }
    expect(throttle.canRequest(_at(last + 299)), isFalse);
    expect(throttle.canRequest(_at(last + 300)), isTrue);
    throttle.recordSuccess(_at(last));
    expect(throttle.canRequest(_at(last + 9)), isFalse);
    expect(throttle.canRequest(_at(last + 10)), isTrue);
    throttle.recordFailure(_at(last));
    expect(throttle.canRequest(_at(last + 10)), isTrue);
  });

  group('settings', () {
    Map<String, Object?> stored(AppSettings settings) =>
        jsonDecode(jsonEncode(AppSettingsCodec.toJson(settings)))
            as Map<String, Object?>;

    test('settingsDefaultsAndRoundTrip', () {
      final AppSettings defaults = AppSettingsDefaults.defaults;
      expect(defaults.speedLimitWarningEnabled, isTrue);
      expect(defaults.speedLimitToleranceKmh, 5);
      expect(
        AppSettings.speedLimitToleranceOptions,
        <int>[5, 10, 15, 20, 25],
      );
      final AppSettings changed = defaults.copyWith(
        speedLimitWarningEnabled: false,
        speedLimitToleranceKmh: 20,
      );
      expect(AppSettingsCodec.fromJson(stored(changed)), changed);
    });

    test('oldFileWithoutKeysLoads', () {
      final Map<String, Object?> json = stored(AppSettingsDefaults.defaults)
        ..remove('speedLimitWarningEnabled')
        ..remove('speedLimitToleranceKmh');
      final AppSettings loaded = AppSettingsCodec.fromJson(json);
      expect(loaded.speedLimitWarningEnabled, isTrue);
      expect(loaded.speedLimitToleranceKmh, 5);
    });

    test('invalidToleranceClamps', () {
      const Map<int, int> cases = <int, int>{
        0: 5,
        7: 5,
        8: 10,
        22: 20,
        23: 25,
        99: 25,
        -3: 5,
      };
      for (final MapEntry<int, int> entry in cases.entries) {
        final Map<String, Object?> json = stored(AppSettingsDefaults.defaults)
          ..['speedLimitToleranceKmh'] = entry.key;
        expect(
          AppSettingsCodec.fromJson(json).speedLimitToleranceKmh,
          entry.value,
          reason: '${entry.key}',
        );
      }
    });
  });
}
