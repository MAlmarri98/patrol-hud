// Port of SpeedLimitStatusTests.swift.
import 'dart:convert';
import 'dart:math' as math;

import 'package:app/core/interfaces.dart';
import 'package:app/core/speedlimit/speed_limit.dart';
import 'package:app/core/speedlimit/speed_limit_status.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _at(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

const GeoPoint _origin = GeoPoint(lat: 25, lon: 55);

/// A north-south road [east] metres east of the origin.
SpeedLimitWay _way(
  int id,
  double east,
  double? limit,
  String highway, [
  String? name,
]) {
  final double lon =
      55 + east / (111320 * math.cos(25 * math.pi / 180));
  return SpeedLimitWay(
    id: id,
    maxspeedKmh: limit,
    geometry: <GeoPoint>[
      GeoPoint(lat: 24.99, lon: lon),
      GeoPoint(lat: 25.01, lon: lon),
    ],
    name: name,
    highway: highway,
  );
}

SpeedLimitResolution _resolution(List<SpeedLimitWay> ways) =>
    SpeedLimitResolver.resolution(
      ways: ways,
      at: _origin,
      courseDegrees: null,
    );

void main() {
  test('inactiveAndDemo', () {
    final String text = SpeedLimitStatusFormatter.copyText(
      const SpeedLimitStatus(
        inactiveReason: SpeedLimitInactiveReason.noSession,
        isDemo: true,
      ),
      _at(100),
    );
    expect(text, contains('Lookup: Inactive (no session running)'));
    expect(text, contains('Demo mode'));
    expect(text, contains('Last GPS fix: none'));
    expect(text, contains('Current limit: unknown'));
  });

  test('fullStatus', () {
    final SpeedLimitStatus status = SpeedLimitStatus(
      lookupActive: true,
      permission: LocationPermission.granted,
      fixAccuracyMeters: 8,
      fixDate: _at(997),
      courseDegrees: 90,
      requestDate: _at(980),
      requestOutcome:
          const OverpassOutcome(OverpassOutcomeKind.http, number: 429),
      nextRetryDate: _at(1040),
      nearest: const SpeedLimitNearestRoad(
        highway: 'primary',
        distanceMeters: 12,
        withinMatchDistance: true,
      ),
      limitKmh: 70,
      isOver: true,
    );
    final String text = SpeedLimitStatusFormatter.copyText(status, _at(1000));
    for (final String part in <String>[
      'accuracy 8 m, age 3 s, course 90 deg',
      'HTTP 429, 20 s ago, throttled, next retry in 40 s',
      'Nearest road: primary',
      '12 m, within 30 m match',
      'maxspeed tag: none',
      'Current limit: 70 km/h',
      'Over limit: Yes',
    ]) {
      expect(text, contains(part));
    }
  });

  test('parseCapturesTagsAndNearest', () {
    const String json = '{"elements":[{"type":"way","id":1,"tags":'
        '{"highway":"primary","name":"Jumeirah St","maxspeed":"70"},'
        '"geometry":[{"lat":25.0,"lon":55.0},{"lat":25.001,"lon":55.0}]}]}';
    final List<SpeedLimitWay> ways = OverpassCodec.parseWays(utf8.encode(json));
    expect(ways.single.name, 'Jumeirah St');
    expect(ways.single.highway, 'primary');
    expect(ways.single.rawMaxspeed, '70');
    final ({SpeedLimitWay way, double distanceMeters})? nearest =
        SpeedLimitResolver.nearest(
      ways: ways,
      at: const GeoPoint(lat: 25.0005, lon: 55.0001),
    );
    expect(nearest?.way.id, 1);
    expect(nearest?.distanceMeters, inInclusiveRange(9, 13));
  });

  group('fallback', () {
    test('exactMatchWinsOverFallback', () {
      final SpeedLimitResult? result = _resolution(<SpeedLimitWay>[
        _way(1, 10, 80, 'residential'),
        _way(2, 60, 100, 'primary'),
      ]).result;
      expect(result?.limitKmh, 80);
      expect(result?.isApproximate, isFalse);
    });

    test('fallbackPicksNearestMainRoad', () {
      final SpeedLimitResult? result = _resolution(<SpeedLimitWay>[
        _way(1, 120, 80, 'secondary', 'Far'),
        _way(2, 60, 70, 'primary_link', 'Near'),
        _way(3, 40, 30, 'residential'),
      ]).result;
      expect(result?.limitKmh, 70);
      expect(result?.isApproximate, isTrue);
      expect(result?.wayName, 'Near');
      expect(result?.distanceMeters, closeTo(60, 1));
    });

    test('residentialAndMissingLimitIgnored', () {
      expect(
        _resolution(<SpeedLimitWay>[
          _way(1, 50, 40, 'residential'),
          _way(2, 60, null, 'primary'),
        ]).result,
        isNull,
      );
    });

    test('nothingBeyondFallbackDistance', () {
      expect(
        _resolution(<SpeedLimitWay>[_way(1, 350, 100, 'motorway')]).result,
        isNull,
      );
    });

    test('oldLimitUnchangedForFallbackRoads', () {
      expect(
        SpeedLimitResolver.limit(
          ways: <SpeedLimitWay>[_way(1, 60, 70, 'primary')],
          at: _origin,
          courseDegrees: null,
        ),
        isNull,
      );
    });

    test('lowLimitReplacedByNearbyMainRoad', () {
      final SpeedLimitResolution found = _resolution(<SpeedLimitWay>[
        _way(1, 10, 40, 'residential', 'Side St'),
        _way(2, 100, 70, 'primary', 'Main'),
      ]);
      expect(found.result?.limitKmh, 70);
      expect(found.result?.isApproximate, isTrue);
      expect(found.result?.wayName, 'Main');
      expect(found.ignored?.name, 'Side St');
      expect(found.ignored?.limitKmh, 40);
    });

    test('lowLimitWithoutMainRoadShowsNothing', () {
      final List<SpeedLimitWay> ways = <SpeedLimitWay>[
        _way(1, 10, 40, 'residential'),
        _way(2, 100, 50, 'primary'),
      ];
      final SpeedLimitResolution found = _resolution(ways);
      expect(found.result, isNull);
      expect(found.ignored?.limitKmh, 40);
      expect(
        SpeedLimitResolver.resolve(
          ways: ways,
          at: _origin,
          courseDegrees: null,
        ),
        isNull,
      );
    });

    test('lowLimitReplacedByMainRoad225mAway', () {
      final SpeedLimitResult? result = _resolution(<SpeedLimitWay>[
        _way(1, 10, 40, 'residential'),
        _way(2, 225, 70, 'primary'),
      ]).result;
      expect(result?.limitKmh, 70);
      expect(result?.isApproximate, isTrue);
      expect(SpeedLimitResolver.fallbackRadiusMeters, 300);
      expect(
        SpeedLimitResolver.areaCacheMarginMeters,
        greaterThan(SpeedLimitResolver.fallbackRadiusMeters),
      );
    });

    test('sixtyAndEightyUsedDirectly', () {
      for (final double limit in <double>[60, 80]) {
        final SpeedLimitResolution found = _resolution(
          <SpeedLimitWay>[_way(1, 10, limit, 'residential')],
        );
        expect(found.result?.limitKmh, limit);
        expect(found.result?.isApproximate, isFalse);
        expect(found.ignored, isNull);
      }
    });

    test('formatterShowsIgnoredRoad', () {
      final String text = SpeedLimitStatusFormatter.copyText(
        const SpeedLimitStatus(
          ignoredRoad: SpeedLimitIgnoredRoad(
            name: 'Side St',
            limitKmh: 40,
            distanceMeters: 10,
          ),
        ),
        _at(100),
      );
      expect(
        text,
        contains('Ignored road: Side St 40 km/h ignored (<60)'),
      );
      expect(
        text,
        contains('Current limit: none (no main road in range)'),
      );
    });

    test('formatterShowsApproximateLine', () {
      String text({required bool approximate}) =>
          SpeedLimitStatusFormatter.copyText(
            SpeedLimitStatus(
              limitKmh: 70,
              limitIsApproximate: approximate,
              limitWayName: 'Jumeirah St',
              limitDistanceMeters: 62,
            ),
            _at(100),
          );
      expect(
        text(approximate: true),
        contains('approximate: nearest main road Jumeirah St, 62 m'),
      );
      expect(text(approximate: false), isNot(contains('approximate')));
    });
  });
}
