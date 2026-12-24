// phone_sensors.dart. Host of the off-road engine (Swift: PhoneSensors.swift). Milestone 1: no
// readings; the real one takes the same sources.

import '../../core/interfaces.dart';

class PhoneSensors implements PhoneSensorsController {
  PhoneSensors({
    required this.motion,
    required this.location,
    required this.compass,
    required this.preferences,
    required this.time,
  });

  final MotionSource motion;
  final LocationSource location;
  final CompassSource compass;
  final PreferenceStorage preferences;
  final TimeSource time;
  final List<void Function()> _listeners = <void Function()>[];
  TiltWarning _warning = const TiltWarning();

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);

  @override
  PhoneReadings get readings => const PhoneReadings();

  @override
  bool get isMotionAvailable => false;

  @override
  bool get isLocationDenied => false;

  @override
  TiltWarning get warning => _warning;

  @override
  set warning(TiltWarning value) {
    if (value == _warning) return;
    _warning = value;
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }

  @override
  void start(PhoneSensorConsumer consumer, Set<PhoneSensorNeed> needs) {}

  @override
  void stop(PhoneSensorConsumer consumer) {}

  @override
  Future<LevelResult> setLevel({double? vehicleSpeedKmh}) async =>
      LevelResult.notSteady;

  @override
  void resetLevel() {}

  @override
  TiltMax resetMax() => const TiltMax();

  @override
  void restoreMax(TiltMax old) {}
}
