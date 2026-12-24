import 'package:app/app/services/phone_sensors.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/off_road_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/drain.dart';
import '../support/fake_services.dart';

const Vector3 _upright = Vector3(0, -1, 0);

class _Rig {
  _Rig() {
    motion.available = true;
    sensors = PhoneSensors(
      motion: motion,
      location: location,
      compass: compass,
      preferences: preferences,
      time: time,
    );
  }

  final FakeMotionSource motion = FakeMotionSource();
  final FakeLocationSource location = FakeLocationSource();
  final FakeCompassSource compass = FakeCompassSource();
  final FakePreferenceStorage preferences = FakePreferenceStorage();
  final ManualTimeSource time = ManualTimeSource();
  late final PhoneSensors sensors;

  /// [seconds] of samples at 30 Hz.
  Future<void> run(double seconds, {Vector3? gravity}) async {
    for (var i = 0; i < seconds * 30; i++) {
      if (gravity != null) motion.events.add(gravity);
      await drain();
      await time.advance(by: const Duration(milliseconds: 34));
      await drain();
    }
  }
}

void main() {
  test('nothing runs and nothing is asked before a consumer starts', () async {
    final rig = _Rig();
    await drain();
    expect(rig.motion.events.hasListener, isFalse);
    expect(rig.location.requestCount, 0);
    expect(rig.sensors.readings.attitude, isNull);
  });

  test('motion alone does not ask for the location', () async {
    final rig = _Rig();
    rig.sensors.start(PhoneSensorConsumer.widgets, {PhoneSensorNeed.motion});
    await rig.run(1, gravity: _upright);
    expect(rig.sensors.readings.attitude, isNotNull);
    expect(rig.location.requestCount, 0);
    expect(rig.location.events.hasListener, isFalse);
  });

  test('the compass needs the location, which is asked once', () async {
    final rig = _Rig();
    rig.sensors.start(PhoneSensorConsumer.offRoad, {PhoneSensorNeed.compass});
    await drain();
    expect(rig.location.requestCount, 1);
    expect(rig.location.events.hasListener, isTrue);
    expect(rig.compass.events.hasListener, isTrue);

    final fix = PhoneLocation(
      date: rig.time.now(),
      lat: 24,
      lon: 46,
      horizontalAccuracy: 5,
    );
    rig.location.events.add(fix);
    await drain();
    expect(rig.compass.lastLocation, fix);
  });

  test('a refused location is reported', () async {
    final rig = _Rig()..location.answer = LocationPermission.denied;
    rig.sensors.start(PhoneSensorConsumer.offRoad, {PhoneSensorNeed.location});
    await drain();
    expect(rig.sensors.isLocationDenied, isTrue);
    expect(rig.location.events.hasListener, isFalse);
  });

  test('a phone without the sensor is reported', () async {
    final rig = _Rig()..motion.available = false;
    rig.sensors.start(PhoneSensorConsumer.offRoad, {PhoneSensorNeed.motion});
    await drain();
    expect(rig.sensors.isMotionAvailable, isFalse);
    expect(rig.motion.events.hasListener, isFalse);
  });

  test('the last consumer stops the sensors and clears live values', () async {
    final rig = _Rig();
    rig.sensors
      ..start(PhoneSensorConsumer.offRoad, {PhoneSensorNeed.motion})
      ..start(PhoneSensorConsumer.widgets, {PhoneSensorNeed.motion});
    await rig.run(1, gravity: _upright);
    rig.sensors.stop(PhoneSensorConsumer.offRoad);
    expect(rig.motion.events.hasListener, isTrue);
    rig.sensors.stop(PhoneSensorConsumer.widgets);
    await drain();
    expect(rig.motion.events.hasListener, isFalse);
    expect(rig.sensors.readings.attitude, isNull);
    expect(rig.time.pendingSleepers, 0);
  });

  test('the background stops the sensors, the return starts them', () async {
    final rig = _Rig();
    rig.sensors.start(PhoneSensorConsumer.offRoad, {PhoneSensorNeed.motion});
    await drain();
    rig.sensors.setForeground(false);
    await drain();
    expect(rig.motion.events.hasListener, isFalse);
    rig.sensors.setForeground(true);
    await drain();
    expect(rig.motion.events.hasListener, isTrue);
  });

  test('listeners are told later, never inside start', () async {
    final rig = _Rig()..motion.available = false;
    var count = 0;
    rig.sensors.addListener(() => count += 1);
    rig.sensors.start(PhoneSensorConsumer.offRoad, {PhoneSensorNeed.motion});
    expect(count, 0);
    await drain();
    expect(count, greaterThan(0));
  });

  test('set level is saved and read again', () async {
    final rig = _Rig();
    rig.sensors.start(PhoneSensorConsumer.offRoad, {PhoneSensorNeed.motion});
    await rig.run(1, gravity: _upright);
    final result = rig.sensors.setLevel(vehicleSpeedKmh: 0);
    await rig.run(1.2, gravity: _upright);
    expect(await result, LevelResult.saved);
    final stored = offRoadConfigFromJson(
      rig.preferences.values[PreferenceKeys.offRoadConfig],
    );
    expect(stored.levels, hasLength(1));

    final again = PhoneSensors(
      motion: rig.motion,
      location: rig.location,
      compass: rig.compass,
      preferences: rig.preferences,
      time: rig.time,
    );
    expect(again.readings.level.kind, LevelStateKind.set);
  });

  test('the demo needs no hardware and never saves its level', () async {
    final rig = _Rig();
    rig.sensors
      ..isDemo = true
      ..start(PhoneSensorConsumer.offRoad, {
        PhoneSensorNeed.motion,
        PhoneSensorNeed.compass,
      });
    await rig.run(1);
    expect(rig.motion.events.hasListener, isFalse);
    expect(rig.location.requestCount, 0);
    expect(rig.sensors.readings.isSimulated, isTrue);
    expect(rig.sensors.readings.attitude, isNotNull);

    final result = rig.sensors.setLevel();
    await rig.run(1.2);
    await result;
    rig.sensors.warning =
        const TiltWarning(enabled: true, roll: 20, pitch: 20);
    final stored = offRoadConfigFromJson(
      rig.preferences.values[PreferenceKeys.offRoadConfig],
    );
    expect(stored.levels, isEmpty);
    expect(stored.warning, rig.sensors.warning);
  });
}
