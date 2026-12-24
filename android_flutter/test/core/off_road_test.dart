// off_road_test.dart. Port of the Swift off-road tests (OffRoadTests.swift).
import 'dart:convert';
import 'dart:math' as math;

import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/off_road_attitude.dart';
import 'package:app/core/vehicle/off_road_demo.dart';
import 'package:app/core/vehicle/off_road_engine.dart';
import 'package:app/core/vehicle/off_road_heading.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

const Vector3 upright = Vector3(0, -1, 0);
const Vector3 flat = Vector3(0, 0, -1);

double rad(double degrees) => degrees * math.pi / 180;

/// Gravity in screen axes for a car tilt, with the phone leaned back by [lean] degrees.
Vector3 screen({double roll = 0, double pitch = 0, double lean = 0}) {
  final r = rad(roll);
  final p = rad(pitch);
  final c = math.cos(rad(lean));
  final s = math.sin(rad(lean));
  final down = math.cos(r) * math.cos(p);
  final back = math.sin(p);
  return Vector3(
    math.sin(r) * math.cos(p),
    -down * c - back * s,
    back * c - down * s,
  );
}

/// 30 samples per second.
void feed(OffRoadEngine engine, Vector3 g, double from, double seconds) {
  final count = (seconds * 30).round();
  for (var i = 0; i <= count; i++) {
    engine.addGravity(g, at(from + i / 30));
  }
}

PhoneLocation fix({
  double t = 0,
  double kmh = 0,
  double speedAccuracy = 1,
  double course = 90,
  double courseAccuracy = 5,
  double altitude = 100,
  double vertical = 5,
}) =>
    PhoneLocation(
      date: at(t),
      speedMps: kmh / 3.6,
      speedAccuracy: speedAccuracy,
      courseDegrees: course,
      courseAccuracy: courseAccuracy,
      altitudeMeters: altitude,
      verticalAccuracy: vertical,
    );

void expectVector(Vector3 actual, Vector3 expected) {
  expect(actual.x, closeTo(expected.x, 1e-9));
  expect(actual.y, closeTo(expected.y, 1e-9));
  expect(actual.z, closeTo(expected.z, 1e-9));
}

void expectTilt(
  Attitude? actual,
  double roll,
  double pitch, [
  double tolerance = 0.1,
]) {
  expect(actual, isNotNull);
  if (actual == null) return;
  expect(actual.rollDegrees, closeTo(roll, tolerance));
  expect(actual.pitchDegrees, closeTo(pitch, tolerance));
}

double rollOf(Vector3 g) =>
    OffRoadAttitude.attitude(gravity: g, level: upright)?.rollDegrees ??
    double.nan;

void main() {
  group('attitude', () {
    test('screen axes', () {
      expectVector(
        OffRoadAttitude.screenVector(upright, MountOrientation.portrait),
        upright,
      );
      expectVector(
        OffRoadAttitude.screenVector(
          const Vector3(-1, 0, 0),
          MountOrientation.landscapeRight,
        ),
        upright,
      );
      expectVector(
        OffRoadAttitude.screenVector(
          const Vector3(1, 0, 0),
          MountOrientation.landscapeLeft,
        ),
        upright,
      );
      for (final o in MountOrientation.values) {
        const v = Vector3(0.1, 0.2, 0.3);
        expectVector(
          OffRoadAttitude.screenVector(OffRoadAttitude.deviceVector(v, o), o),
          v,
        );
        expect(OffRoadAttitude.screenVector(flat, o).z, -1);
      }
    });

    test('signs with an upright phone', () {
      void check(MountOrientation o, Vector3 g, double roll, double pitch) {
        expectTilt(
          OffRoadAttitude.attitude(
            gravity: OffRoadAttitude.screenVector(g, o),
            level: upright,
          ),
          roll,
          pitch,
        );
      }

      const p = MountOrientation.portrait;
      const right = MountOrientation.landscapeRight;
      const left = MountOrientation.landscapeLeft;
      check(p, const Vector3(0.5, -0.866, 0), 30, 0);
      check(p, const Vector3(0, -0.866, 0.5), 0, 30);
      check(right, const Vector3(-0.866, -0.5, 0), 30, 0);
      check(right, const Vector3(-0.866, 0, 0.5), 0, 30);
      check(left, const Vector3(0.866, 0.5, 0), 30, 0);
      check(left, const Vector3(0.866, 0, 0.5), 0, 30);
    });

    test('signs with a flat phone', () {
      expectTilt(
        OffRoadAttitude.attitude(
          gravity: const Vector3(0.5, 0, -0.866),
          level: flat,
        ),
        30,
        0,
      );
      expectTilt(
        OffRoadAttitude.attitude(
          gravity: const Vector3(0, -0.5, -0.866),
          level: flat,
        ),
        0,
        30,
      );
    });

    test('a leaned mount does not change the angles', () {
      const tilts = <(double, double)>[
        (0, 0),
        (30, 0),
        (-30, 0),
        (0, 25),
        (0, -25),
        (20, 15),
      ];
      for (final lean in <double>[0, 20, 45, 90]) {
        for (final (roll, pitch) in tilts) {
          expectTilt(
            OffRoadAttitude.attitude(
              gravity: screen(roll: roll, pitch: pitch, lean: lean),
              level: screen(lean: lean),
            ),
            roll,
            pitch,
          );
        }
      }
    });

    test('an undefined attitude is null', () {
      expect(
        OffRoadAttitude.attitude(
          gravity: upright,
          level: const Vector3(1, 0, 0),
        ),
        isNull,
      );
      expect(
        OffRoadAttitude.attitude(
          gravity: const Vector3(0, 0, 0),
          level: upright,
        ),
        isNull,
      );
      expect(
        OffRoadAttitude.attitude(
          gravity: const Vector3(double.nan, 0, 0),
          level: upright,
        ),
        isNull,
      );
    });

    test('default level has hysteresis', () {
      bool isFlat(double z, bool was) =>
          OffRoadAttitude.defaultLevel(Vector3(0, 0, z), wasFlat: was).isFlat;
      expect(isFlat(-0.85, false), isFalse);
      expect(isFlat(-0.95, false), isTrue);
      expect(isFlat(-0.75, true), isTrue);
      expect(isFlat(-0.65, true), isFalse);
      expect(OffRoadAttitude.defaultLevel(flat, wasFlat: false).level, flat);
      expect(
        OffRoadAttitude.defaultLevel(upright, wasFlat: true).level,
        upright,
      );
    });
  });

  group('filter', () {
    test('ignores bumps and follows a real tilt', () {
      final bumps = GravityFilter();
      var peak = 0.0;
      for (var i = 0; i <= 120; i++) {
        final isBump = i >= 30 && i <= 32;
        final v = bumps.add(screen(roll: isBump ? 10 : 0), at(i / 30));
        peak = math.max(peak, rollOf(v));
      }
      expect(peak, greaterThan(0));
      expect(peak, lessThan(2));

      final step = GravityFilter();
      var value = step.add(upright, at(0));
      for (var i = 1; i <= 36; i++) {
        value = step.add(screen(roll: 10), at(i / 30));
      }
      expect(rollOf(value), greaterThan(9));
      expect(rollOf(value), lessThan(10));
    });

    test('restarts after a gap', () {
      final filter = GravityFilter();
      filter.add(upright, at(0));
      expect(rollOf(filter.add(screen(roll: 10), at(0.9))), lessThan(9));
      expect(
        rollOf(filter.add(screen(roll: 20), at(2))),
        closeTo(20, 1e-6),
      );
      filter.reset();
      expect(
        rollOf(filter.add(screen(roll: -5), at(2.01))),
        closeTo(-5, 1e-6),
      );
    });

    test('held degree does not flicker', () {
      final held = HeldDegree();
      expect(held.show(5.2), 5);
      expect(held.show(5.59), 5);
      expect(held.show(4.41), 5);
      expect(held.show(5.6), 6);
      expect(held.show(5.5), 6);
      expect(held.show(null), isNull);
      expect(held.show(5.4), 5);
      expect(held.show(double.nan), isNull);
    });
  });

  group('engine', () {
    test('one level per orientation', () {
      final engine = OffRoadEngine();
      final leaned = screen(lean: 20);
      feed(engine, leaned, 0, 2);
      final before = engine.readings(at(2));
      expect(before.level, const LevelState(LevelStateKind.notSet));
      expect(before.attitude?.pitchDegrees, closeTo(-20, 0.1));
      expect(before.max.down, greaterThan(19));

      engine.beginLevel();
      expect(
        engine.readings(at(2)).level,
        const LevelState(LevelStateKind.capturing),
      );
      feed(engine, leaned, 2, 1);
      expect(engine.finishLevel(at(3)), LevelResult.saved);
      final set = LevelState(LevelStateKind.set, at(3));
      final after = engine.readings(at(3));
      expect(after.level, set);
      expect(after.attitude?.pitchDegrees, closeTo(0, 0.01));
      expect(after.max, const TiltMax());

      feed(engine, screen(roll: 30, lean: 20), 3, 6);
      expect(
        engine.readings(at(9)).attitude?.rollDegrees,
        closeTo(30, 0.1),
      );

      engine.setOrientation(MountOrientation.landscapeRight);
      expect(
        engine.readings(at(9)).level,
        const LevelState(LevelStateKind.notSet),
      );
      expect(engine.readings(at(9)).attitude, isNull);
      feed(
        engine,
        OffRoadAttitude.deviceVector(
          screen(),
          MountOrientation.landscapeRight,
        ),
        9,
        1,
      );
      engine.resetLevel();
      engine.setOrientation(MountOrientation.portrait);
      expect(engine.readings(at(10)).level, set);
      engine.resetLevel();
      expect(
        engine.readings(at(10)).level,
        const LevelState(LevelStateKind.notSet),
      );
      expect(engine.config.levels, isEmpty);
    });

    test('a level is refused while moving or shaking', () {
      final engine = OffRoadEngine();
      LevelResult attempt(
        double from,
        double? speed,
        Vector3 Function(int) gravity, [
        int count = 31,
      ]) {
        engine.beginLevel();
        for (var i = 0; i < count; i++) {
          engine.addGravity(gravity(i), at(from + i / 30));
        }
        return engine.finishLevel(at(from + 1), vehicleSpeedKmh: speed);
      }

      Vector3 shaking(int i, double degrees) =>
          screen(roll: i.isEven ? degrees : -degrees);

      expect(attempt(0, 3.5, (_) => upright), LevelResult.moving);
      expect(attempt(2, 0, (i) => shaking(i, 3)), LevelResult.notSteady);
      expect(attempt(4, 0, (_) => upright, 15), LevelResult.notSteady);
      expect(attempt(6, 0, (_) => upright, 0), LevelResult.notSteady);
      expect(
        attempt(8, 0, (_) => const Vector3(1, 0, 0)),
        LevelResult.notSteady,
      );
      engine.addLocation(fix(t: 10.5, kmh: 10));
      expect(attempt(10, null, (_) => upright), LevelResult.moving);
      expect(engine.config.levels, isEmpty);
      expect(
        engine.readings(at(11)).level,
        const LevelState(LevelStateKind.notSet),
      );
      expect(attempt(15, 3, (i) => shaking(i, 1.5)), LevelResult.saved);

      engine.beginLevel();
      feed(engine, upright, 20, 0.8);
      engine.setOrientation(MountOrientation.landscapeLeft);
      expect(engine.finishLevel(at(21)), LevelResult.notSteady);
    });

    test('a moved phone shows no angles', () {
      final engine = OffRoadEngine(
        config: OffRoadConfig(
          levels: <String, StoredLevel>{
            MountOrientation.portrait.name:
                StoredLevel(gravity: upright, date: t0),
          },
          warning: const TiltWarning(enabled: true),
        ),
      );
      feed(engine, screen(roll: 70), 0, 3);
      final moved = engine.readings(at(3));
      expect(moved.level, const LevelState(LevelStateKind.phoneMoved));
      expect(moved.attitude, isNull);
      expect(moved.rollWarning, isFalse);
      expect(moved.max, const TiltMax());

      feed(engine, screen(roll: 50), 3, 3);
      final back = engine.readings(at(6));
      expect(back.level, LevelState(LevelStateKind.set, t0));
      expect(back.rollWarning, isTrue);
    });

    test('max reset can be undone', () {
      final engine = OffRoadEngine();
      engine.addGravity(screen(roll: 40), at(-5));
      feed(engine, screen(roll: 20, pitch: 10), 0, 3);
      feed(engine, screen(roll: -12, pitch: -8), 3.01, 5);
      final max = engine.readings(at(8)).max;
      expect(max.right, closeTo(20, 0.1));
      expect(max.left, closeTo(12, 0.1));
      expect(max.up, closeTo(10, 0.1));
      expect(max.down, closeTo(8, 0.1));

      expect(engine.resetMax(), max);
      expect(engine.readings(at(8)).max, const TiltMax());
      feed(engine, screen(roll: -25), 8.02, 4);
      engine.restoreMax(max);
      final merged = engine.readings(at(12)).max;
      expect(merged.right, max.right);
      expect(merged.left, greaterThan(24));

      engine.beginLevel();
      feed(engine, screen(roll: 45), 12.1, 1);
      expect(engine.readings(at(13.1)).max, merged);
    });

    test('warning hysteresis', () {
      final engine = OffRoadEngine();
      expect(engine.config.warning, const TiltWarning());
      expect(engine.config.warning.enabled, isFalse);
      expect(engine.config.warning.roll, 25);
      expect(engine.config.warning.pitch, 25);

      var t = 0.0;
      PhoneReadings hold(double roll) {
        feed(engine, screen(roll: roll), t, 6);
        final readings = engine.readings(at(t + 6));
        t += 6.01;
        return readings;
      }

      expect(hold(40).rollWarning, isFalse);
      expect(hold(0).rollWarning, isFalse);
      engine.config = OffRoadConfig(
        levels: engine.config.levels,
        warning: const TiltWarning(enabled: true),
      );
      expect(hold(24.5).rollWarning, isFalse);
      final over = hold(-25.5);
      expect(over.rollWarning, isTrue);
      expect(over.pitchWarning, isFalse);
      expect(hold(-23.5).rollWarning, isTrue);
      expect(hold(-22.5).rollWarning, isFalse);
      expect(hold(24).rollWarning, isFalse);

      const wide = TiltWarning(enabled: true, roll: 90, pitch: 1);
      expect(
        wide.clamped,
        const TiltWarning(enabled: true, roll: 45, pitch: 5),
      );
    });

    test('stale motion is null', () {
      final engine = OffRoadEngine();
      expect(engine.readings(t0), const PhoneReadings());
      feed(engine, upright, 0, 1);
      expect(engine.readings(at(1.9)).attitude, isNotNull);
      expect(engine.readings(at(2.1)).attitude, isNull);
    });

    test('config round trip', () {
      final config = OffRoadConfig(
        levels: <String, StoredLevel>{
          MountOrientation.landscapeLeft.name: StoredLevel(
            gravity: const Vector3(0.1, -0.9, 0.2),
            date: at(5),
          ),
        },
        warning: const TiltWarning(enabled: true, roll: 30, pitch: 15),
      );
      final json = jsonDecode(jsonEncode(offRoadConfigToJson(config)));
      expect(offRoadConfigFromJson(json), config);
      expect(offRoadConfigFromJson('damaged'), const OffRoadConfig());
    });
  });

  group('heading', () {
    test('GPS while driving, compass while standing', () {
      final heading = OffRoadHeading();
      final compass = PhoneCompass(date: t0, trueHeading: 200, accuracy: 10);
      HeadingResult? resolve(PhoneLocation l, [PhoneCompass? c]) =>
          heading.resolve(location: l, compass: c ?? compass, now: t0);

      expect(resolve(fix(kmh: 7.5))?.source, HeadingSource.compass);
      expect(resolve(fix(kmh: 8.1))?.source, HeadingSource.gps);
      expect(resolve(fix(kmh: 5.5))?.source, HeadingSource.gps);
      expect(resolve(fix(kmh: 4.5))?.source, HeadingSource.compass);
      expect(resolve(fix(kmh: 7.5))?.source, HeadingSource.compass);
      expect(resolve(fix(kmh: 20))?.source, HeadingSource.gps);
      expect(resolve(fix(kmh: 20, course: -1))?.degrees, 200);
      expect(
        resolve(fix(kmh: 20, courseAccuracy: 21))?.source,
        HeadingSource.compass,
      );
      expect(
        resolve(fix(kmh: 20, courseAccuracy: -1))?.source,
        HeadingSource.compass,
      );
      expect(resolve(fix(t: -4, kmh: 20))?.source, HeadingSource.compass);
      expect(heading.resolve(location: fix(), compass: null, now: t0), isNull);
      expect(
        resolve(
          fix(),
          PhoneCompass(date: t0, trueHeading: -1, accuracy: 10),
        ),
        isNull,
      );
      expect(
        resolve(
          fix(),
          PhoneCompass(date: t0, trueHeading: 200, accuracy: -1),
        ),
        isNull,
      );
      expect(
        resolve(
          fix(),
          PhoneCompass(date: t0, trueHeading: 360, accuracy: 25),
        ),
        const HeadingResult(0, HeadingSource.compass, isInaccurate: true),
      );
    });

    test('the engine keeps the heading hysteresis', () {
      final engine = OffRoadEngine();
      engine.addLocation(fix(kmh: 9));
      engine.addLocation(fix(t: 1, kmh: 6));
      expect(engine.readings(at(1)).heading?.source, HeadingSource.gps);
      expect(engine.readings(at(5)).heading, isNull);
    });

    test('cardinals', () {
      final names = <double, String>{
        0: 'N',
        22: 'N',
        23: 'NE',
        90: 'E',
        135: 'SE',
        180: 'S',
        245: 'SW',
        270: 'W',
        315: 'NW',
        338: 'N',
        359.9: 'N',
        360: 'N',
        -90: 'W',
      };
      for (final entry in names.entries) {
        expect(
          OffRoadHeading.cardinal(entry.key),
          entry.value,
          reason: '${entry.key}',
        );
      }
      expect(OffRoadHeading.wholeDegrees(359.7), 0);
      expect(OffRoadHeading.wholeDegrees(359.2), 359);
    });

    test('speed and altitude validity', () {
      expect(fix(kmh: 36).validSpeedKmh(t0), closeTo(36, 1e-9));
      expect(fix().validSpeedKmh(t0), 0);
      expect(fix(kmh: -3.6).validSpeedKmh(t0), isNull);
      expect(fix(kmh: 36, speedAccuracy: -1).validSpeedKmh(t0), isNull);
      expect(fix(kmh: 36).validSpeedKmh(at(3.5)), isNull);
      expect(fix().validAltitude(at(9)), 100);
      expect(fix().validAltitude(at(11)), isNull);
      for (final vertical in <double>[0, -1, 51]) {
        expect(fix(vertical: vertical).validAltitude(t0), isNull);
      }
    });
  });

  test('the demo drives a believable route in every orientation', () {
    for (final o in MountOrientation.values) {
      for (var i = 0; i <= 1200; i++) {
        final t = i / 10;
        final expected = OffRoadDemo.attitude(t);
        expectTilt(
          OffRoadAttitude.attitude(
            gravity: OffRoadAttitude.screenVector(
              OffRoadDemo.gravity(t, orientation: o),
              o,
            ),
            level: upright,
          ),
          expected.rollDegrees,
          expected.pitchDegrees,
          0.01,
        );
        expect(expected.rollDegrees.abs(), lessThanOrEqualTo(20));
        expect(expected.pitchDegrees.abs(), lessThanOrEqualTo(16));
      }
    }
    expect(OffRoadDemo.gravity(5), OffRoadDemo.gravity(65));
    expect(OffRoadDemo.location(at(5), start: t0).speedMps, 0);
    expect(
      OffRoadDemo.location(at(30), start: t0).speedMps,
      greaterThan(3),
    );
  });
}
