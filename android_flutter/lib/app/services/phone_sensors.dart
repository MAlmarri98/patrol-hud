// phone_sensors.dart. Host of the off-road engine (Swift: PhoneSensors.swift). The sensors run
// only while a screen or tile needs them. In the demo, simulated values go through the same engine.

import 'dart:async';

import '../../core/interfaces.dart';
import '../../core/pid/core_types.dart';
import '../../core/vehicle/off_road_demo.dart';
import '../../core/vehicle/off_road_engine.dart';

class PhoneSensors implements PhoneSensorsController {
  PhoneSensors({
    required this.motion,
    required this.location,
    required this.compass,
    required this.preferences,
    required this.time,
  }) : _demoStart = time.now() {
    _engine.config = _storedConfig();
    _readings = _engine.readings(time.now());
  }

  /// About 15 Hz.
  static const Duration _tick = Duration(milliseconds: 67);
  static const Duration _demoSampleGap = Duration(milliseconds: 33);

  final MotionSource motion;
  final LocationSource location;
  final CompassSource compass;
  final PreferenceStorage preferences;
  final TimeSource time;

  final List<void Function()> _listeners = <void Function()>[];
  final Map<PhoneSensorConsumer, Set<PhoneSensorNeed>> _consumers =
      <PhoneSensorConsumer, Set<PhoneSensorNeed>>{};
  OffRoadEngine _engine = OffRoadEngine();
  MountOrientation _orientation = MountOrientation.portrait;
  PhoneReadings _readings = const PhoneReadings();
  DateTime _demoStart;
  CancelToken? _ticker;
  StreamSubscription<Vector3>? _motionSubscription;
  StreamSubscription<PhoneLocation>? _locationSubscription;
  StreamSubscription<PhoneCompass>? _compassSubscription;

  /// What the hardware has to deliver now.
  Set<PhoneSensorNeed> _running = const <PhoneSensorNeed>{};
  bool _isMotionStarting = false;
  int _locationTurn = 0;
  bool _isForeground = true;
  bool _isDemo = false;
  bool _isMotionAvailable = true;
  bool _isLocationDenied = false;
  bool _isNotifying = false;
  bool _isDisposed = false;

  // ---- Listeners ----

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Later in the same turn: start and stop are called while screens are built and removed.
  void _notify() {
    if (_isNotifying || _isDisposed) return;
    _isNotifying = true;
    scheduleMicrotask(() {
      _isNotifying = false;
      if (_isDisposed) return;
      for (final listener in List<void Function()>.of(_listeners)) {
        listener();
      }
    });
  }

  // ---- State ----

  @override
  PhoneReadings get readings => _readings;

  @override
  bool get isMotionAvailable => _isMotionAvailable;

  @override
  bool get isLocationDenied => _isLocationDenied;

  @override
  TiltWarning get warning => _engine.config.warning;

  /// Saved when changed.
  @override
  set warning(TiltWarning value) {
    final next = value.clamped;
    if (next == warning) return;
    _engine.config =
        OffRoadConfig(levels: _engine.config.levels, warning: next);
    _save();
    _publish();
    _notify();
  }

  bool get isDemo => _isDemo;

  /// Simulated values through the same engine, no hardware. Demo levels are never saved.
  set isDemo(bool value) {
    if (value == _isDemo) return;
    _isDemo = value;
    _engine = OffRoadEngine()..setOrientation(_orientation);
    _demoStart = time.now();
    _loadConfig();
    _publish();
    _apply();
  }

  /// The sensors stop while the app is in the background.
  void setForeground(bool value) {
    if (value == _isForeground) return;
    _isForeground = value;
    _apply();
  }

  void setOrientation(MountOrientation value) {
    if (value == _orientation) return;
    _orientation = value;
    _engine.setOrientation(value);
    _publish();
  }

  // ---- Consumers ----

  @override
  void start(PhoneSensorConsumer consumer, Set<PhoneSensorNeed> needs) {
    if (_isDisposed) return;
    if (_consumers.isEmpty) _loadConfig();
    _consumers[consumer] = Set<PhoneSensorNeed>.of(needs);
    _apply();
  }

  @override
  void stop(PhoneSensorConsumer consumer) {
    if (_consumers.remove(consumer) == null) return;
    _apply();
  }

  void dispose() {
    _consumers.clear();
    _apply();
    _isDisposed = true;
    _listeners.clear();
  }

  // ---- Level, max ----

  /// Averages for about 1 s. Nothing is saved unless the result is saved.
  @override
  Future<LevelResult> setLevel({double? vehicleSpeedKmh}) async {
    _engine.beginLevel();
    _publish();
    await time.sleep(const Duration(seconds: 1));
    // The demo car's speed is unrelated to the simulated track; its GPS speed still counts.
    final result = _engine.finishLevel(
      time.now(),
      vehicleSpeedKmh: _isDemo ? null : vehicleSpeedKmh,
    );
    if (result == LevelResult.saved) _save();
    _publish();
    return result;
  }

  @override
  void resetLevel() {
    _engine.resetLevel();
    _save();
    _publish();
  }

  @override
  TiltMax resetMax() {
    final old = _engine.resetMax();
    _publish();
    return old;
  }

  @override
  void restoreMax(TiltMax old) {
    _engine.restoreMax(old);
    _publish();
  }

  // ---- Hardware ----

  void _apply() {
    final needs = <PhoneSensorNeed>{
      if (_isForeground)
        for (final set in _consumers.values) ...set,
    };
    if (needs.contains(PhoneSensorNeed.compass)) {
      needs.add(PhoneSensorNeed.location);
    }

    if (needs.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
    } else if (_ticker == null) {
      final token = CancelToken();
      _ticker = token;
      unawaited(_runTicker(token));
    }

    _running = _isDemo ? const <PhoneSensorNeed>{} : needs;
    _updateMotion();
    _updateLocation();
    if (_isDemo) _setAvailability(motion: true, locationDenied: false);
    if (needs.isEmpty) {
      _clearReadings();
    } else {
      _publish();
    }
  }

  void _setAvailability({bool? motion, bool? locationDenied}) {
    final nextMotion = motion ?? _isMotionAvailable;
    final nextDenied = locationDenied ?? _isLocationDenied;
    if (nextMotion == _isMotionAvailable && nextDenied == _isLocationDenied) {
      return;
    }
    _isMotionAvailable = nextMotion;
    _isLocationDenied = nextDenied;
    _notify();
  }

  /// Nothing is measured while stopped: the last values must not be shown or graphed as fresh.
  void _clearReadings() => _setReadings(
        PhoneReadings(
          level: _readings.level,
          max: _readings.max,
          isSimulated: _isDemo,
        ),
      );

  void _updateMotion() {
    if (!_running.contains(PhoneSensorNeed.motion)) {
      final old = _motionSubscription;
      _motionSubscription = null;
      if (old != null) unawaited(old.cancel());
      return;
    }
    if (_motionSubscription == null && !_isMotionStarting) {
      unawaited(_startMotion());
    }
  }

  Future<void> _startMotion() async {
    _isMotionStarting = true;
    final bool isAvailable;
    try {
      isAvailable = await motion.isAvailable();
    } finally {
      _isMotionStarting = false;
    }
    if (!_running.contains(PhoneSensorNeed.motion)) return;
    _setAvailability(motion: isAvailable);
    if (!isAvailable || _motionSubscription != null) return;
    _motionSubscription = motion.gravity.listen(
      (Vector3 gravity) => _engine.addGravity(gravity, time.now()),
      onError: (Object _) {},
    );
  }

  void _updateLocation() {
    _locationTurn += 1;
    if (!_running.contains(PhoneSensorNeed.compass)) _stopCompass();
    if (!_running.contains(PhoneSensorNeed.location)) {
      final old = _locationSubscription;
      _locationSubscription = null;
      if (old != null) unawaited(old.cancel());
      return;
    }
    unawaited(_startLocation(_locationTurn));
  }

  void _stopCompass() {
    final old = _compassSubscription;
    _compassSubscription = null;
    if (old != null) unawaited(old.cancel());
  }

  Future<void> _startLocation(int turn) async {
    var permission = await location.permission();
    if (turn != _locationTurn) return;
    if (permission == LocationPermission.notAsked) {
      permission = await location.request();
      if (turn != _locationTurn) return;
    }
    _setAvailability(locationDenied: permission == LocationPermission.denied);
    if (permission != LocationPermission.granted) return;
    _locationSubscription ??= location.fixes.listen(
      (PhoneLocation fix) {
        _engine.addLocation(fix);
        compass.updateLocation(fix);
      },
      onError: (Object _) {},
    );
    if (_running.contains(PhoneSensorNeed.compass)) {
      _compassSubscription ??= compass.headings.listen(
        _engine.addCompass,
        // No compass: the direction comes from the GPS while driving.
        onError: (Object _) {},
      );
    }
  }

  // ---- Data ----

  Future<void> _runTicker(CancelToken token) async {
    try {
      while (!token.isCancelled) {
        _onTick();
        await time.sleep(_tick, cancel: token);
      }
    } on CancelledException {
      // Stopped.
    }
  }

  void _onTick() {
    if (_isDemo) {
      final now = time.now();
      // Two samples per tick keep the 30 Hz that Set level expects.
      for (final date in <DateTime>[now.subtract(_demoSampleGap), now]) {
        _engine.addGravity(
          OffRoadDemo.gravity(
            date.timeIntervalSince(_demoStart),
            orientation: _orientation,
          ),
          date,
        );
      }
      _engine
        ..addLocation(OffRoadDemo.location(now, start: _demoStart))
        ..addCompass(OffRoadDemo.compass(now, start: _demoStart));
    }
    _publish();
  }

  void _publish() {
    final r = _engine.readings(time.now());
    _setReadings(
      PhoneReadings(
        attitude: r.attitude,
        heading: r.heading,
        altitudeMeters: r.altitudeMeters,
        gpsSpeedKmh: r.gpsSpeedKmh,
        level: r.level,
        max: r.max,
        rollWarning: r.rollWarning,
        pitchWarning: r.pitchWarning,
        isSimulated: _isDemo,
      ),
    );
  }

  void _setReadings(PhoneReadings next) {
    if (next == _readings) return;
    _readings = next;
    _notify();
  }

  // ---- Config ----

  OffRoadConfig _storedConfig() =>
      offRoadConfigFromJson(preferences.read(PreferenceKeys.offRoadConfig));

  void _loadConfig() {
    final stored = _storedConfig();
    final old = warning;
    _engine.config = OffRoadConfig(
      levels: _isDemo ? _engine.config.levels : stored.levels,
      warning: stored.warning,
    );
    if (warning != old) _notify();
  }

  void _save() {
    final config = _engine.config;
    preferences.write(
      PreferenceKeys.offRoadConfig,
      offRoadConfigToJson(
        OffRoadConfig(
          levels: _isDemo ? _storedConfig().levels : config.levels,
          warning: config.warning,
        ),
      ),
    );
  }
}
