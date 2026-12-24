// off_road_engine.dart. Port of OffRoadEngine.swift. Phone samples in, PhoneReadings out (pure
// logic, no sensors and no timers).
import '../interfaces.dart';
import '../pid/core_types.dart';
import 'off_road_attitude.dart';
import 'off_road_heading.dart';

double _limit(double value) => value.isNaN
    ? const TiltWarning().roll
    : value.clamp(TiltWarning.minDegrees, TiltWarning.maxDegrees);

extension TiltWarningClamping on TiltWarning {
  /// Both limits inside 5 to 45 degrees.
  TiltWarning get clamped =>
      TiltWarning(enabled: enabled, roll: _limit(roll), pitch: _limit(pitch));
}

/// Gravity (screen axes) when the driver pressed "set level".
class StoredLevel extends Value {
  const StoredLevel({required this.gravity, required this.date});

  final Vector3 gravity;
  final DateTime date;

  @override
  List<Object?> get props => [gravity, date];
}

class OffRoadConfig extends Value {
  const OffRoadConfig({
    this.levels = const <String, StoredLevel>{},
    this.warning = const TiltWarning(),
  });

  /// Key = [MountOrientation] name.
  final Map<String, StoredLevel> levels;
  final TiltWarning warning;

  @override
  List<Object?> get props => [levels, warning];
}

Map<String, Object?> offRoadConfigToJson(OffRoadConfig config) =>
    <String, Object?>{
      'levels': <String, Object?>{
        for (final entry in config.levels.entries)
          entry.key: <String, Object?>{
            'gravity': <String, Object?>{
              'x': entry.value.gravity.x,
              'y': entry.value.gravity.y,
              'z': entry.value.gravity.z,
            },
            'date': entry.value.date.toUtc().toIso8601String(),
          },
      },
      'warning': <String, Object?>{
        'enabled': config.warning.enabled,
        'roll': config.warning.roll,
        'pitch': config.warning.pitch,
      },
    };

double? _number(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

StoredLevel? _storedLevel(Object? json) {
  if (json is! Map<Object?, Object?>) return null;
  final gravity = json['gravity'];
  final text = json['date'];
  if (gravity is! Map<Object?, Object?> || text is! String) return null;
  final x = _number(gravity['x']);
  final y = _number(gravity['y']);
  final z = _number(gravity['z']);
  final date = DateTime.tryParse(text);
  if (x == null || y == null || z == null || date == null) return null;
  return StoredLevel(gravity: Vector3(x, y, z), date: date.toUtc());
}

/// Broken parts are left out, so a damaged file never stops the app.
OffRoadConfig offRoadConfigFromJson(Object? json) {
  if (json is! Map<Object?, Object?>) return const OffRoadConfig();
  final levels = <String, StoredLevel>{};
  final storedLevels = json['levels'];
  if (storedLevels is Map<Object?, Object?>) {
    for (final entry in storedLevels.entries) {
      final key = entry.key;
      final level = _storedLevel(entry.value);
      if (key is String && level != null) levels[key] = level;
    }
  }
  var warning = const TiltWarning();
  final storedWarning = json['warning'];
  if (storedWarning is Map<Object?, Object?>) {
    warning = TiltWarning(
      enabled: storedWarning['enabled'] == true,
      roll: _number(storedWarning['roll']) ?? warning.roll,
      pitch: _number(storedWarning['pitch']) ?? warning.pitch,
    ).clamped;
  }
  return OffRoadConfig(levels: levels, warning: warning);
}

class OffRoadEngine {
  OffRoadEngine({OffRoadConfig config = const OffRoadConfig()})
      : _config = OffRoadConfig(
          levels: config.levels,
          warning: config.warning.clamped,
        );

  static const double motionTimeout = 1;
  static const double captureWindow = 1;
  static const double settleTime = 1;
  static const double _maxLevelSpeedKmh = 3;
  static const int _minLevelSamples = 20;
  static const double _maxLevelSpread = 2;
  static const double _movedDegrees = 60;
  static const double _warningHysteresis = 2;

  OffRoadConfig _config;
  MountOrientation _orientation = MountOrientation.portrait;
  final GravityFilter _filter = GravityFilter();
  Vector3? _gravity;
  DateTime? _gravityDate;
  bool _isFlat = false;
  List<(DateTime, Vector3)>? _capture;
  PhoneLocation? _location;
  PhoneCompass? _compass;
  final OffRoadHeading _heading = OffRoadHeading();
  TiltMax _max = const TiltMax();
  bool _rollWarning = false;
  bool _pitchWarning = false;

  OffRoadConfig get config => _config;

  set config(OffRoadConfig value) {
    final warning = value.warning.clamped;
    final changed = warning != _config.warning;
    _config = OffRoadConfig(levels: value.levels, warning: warning);
    if (changed) _clearWarnings();
  }

  MountOrientation get orientation => _orientation;

  void setOrientation(MountOrientation value) {
    if (value == _orientation) return;
    _orientation = value;
    _filter.reset();
    _gravity = null;
    _gravityDate = null;
    _capture = null;
    _clearWarnings();
  }

  /// [device] = gravity in phone axes, in g.
  void addGravity(Vector3 device, DateTime date) {
    final raw = OffRoadAttitude.screenVector(device, _orientation).normalised;
    if (raw == null) return;
    final filtered = _filter.add(raw, date);
    _gravity = filtered;
    _gravityDate = date;
    _isFlat =
        OffRoadAttitude.defaultLevel(filtered, wasFlat: _isFlat).isFlat;
    final capture = _capture;
    if (capture != null) {
      capture.removeWhere(
        (s) => date.timeIntervalSince(s.$1) > captureWindow,
      );
      capture.add((date, raw));
    }
    final attitude = _currentAttitude;
    if (attitude == null) {
      _clearWarnings();
      return;
    }
    final startedAt = _filter.startedAt;
    if (startedAt == null || date.timeIntervalSince(startedAt) < settleTime) {
      return;
    }
    if (capture == null) _max = _max.adding(attitude);
    _rollWarning =
        _isOver(attitude.rollDegrees, _config.warning.roll, _rollWarning);
    _pitchWarning =
        _isOver(attitude.pitchDegrees, _config.warning.pitch, _pitchWarning);
  }

  void addLocation(PhoneLocation location) {
    _location = location;
    _heading.resolve(location: location, compass: _compass, now: location.date);
  }

  void addCompass(PhoneCompass compass) => _compass = compass;

  /// Starts collecting samples for a new level. [finishLevel] follows about 1 s later.
  void beginLevel() => _capture = <(DateTime, Vector3)>[];

  LevelResult finishLevel(DateTime date, {double? vehicleSpeedKmh}) {
    final samples = <Vector3>[
      for (final s in _capture ?? const <(DateTime, Vector3)>[])
        if (date.timeIntervalSince(s.$1) <= captureWindow) s.$2,
    ];
    _capture = null;
    final gpsSpeed = _location?.validSpeedKmh(date);
    if ((vehicleSpeedKmh != null && vehicleSpeedKmh > _maxLevelSpeedKmh) ||
        (gpsSpeed != null && gpsSpeed > _maxLevelSpeedKmh)) {
      return LevelResult.moving;
    }
    if (samples.length < _minLevelSamples) return LevelResult.notSteady;
    var sum = const Vector3(0, 0, 0);
    for (final s in samples) {
      sum = sum.plus(s);
    }
    final mean = sum.scaled(1 / samples.length).normalised;
    if (mean == null ||
        samples.any((s) => s.angleDegreesTo(mean) > _maxLevelSpread) ||
        OffRoadAttitude.attitude(gravity: mean, level: mean) == null) {
      return LevelResult.notSteady;
    }
    _config = OffRoadConfig(
      levels: <String, StoredLevel>{
        ..._config.levels,
        _orientation.name: StoredLevel(gravity: mean, date: date),
      },
      warning: _config.warning,
    );
    _clearSession();
    return LevelResult.saved;
  }

  void resetLevel() {
    _config = OffRoadConfig(
      levels: <String, StoredLevel>{..._config.levels}
        ..remove(_orientation.name),
      warning: _config.warning,
    );
    _capture = null;
    _clearSession();
  }

  /// Returns the old values, for undo.
  TiltMax resetMax() {
    final old = _max;
    _max = const TiltMax();
    return old;
  }

  void restoreMax(TiltMax old) => _max = _max.merged(old);

  PhoneReadings readings(DateTime now) {
    final gravityDate = _gravityDate;
    final isLive = gravityDate != null &&
        now.timeIntervalSince(gravityDate).abs() <= motionTimeout;
    final canWarn = isLive && _config.warning.enabled;
    return PhoneReadings(
      attitude: isLive ? _currentAttitude : null,
      heading: _heading
          .copy()
          .resolve(location: _location, compass: _compass, now: now),
      altitudeMeters: _location?.validAltitude(now),
      gpsSpeedKmh: _location?.validSpeedKmh(now),
      level: _levelState,
      max: _max,
      rollWarning: canWarn && _rollWarning,
      pitchWarning: canWarn && _pitchWarning,
    );
  }

  StoredLevel? get _storedLevel {
    final level = _config.levels[_orientation.name];
    return level?.gravity.normalised == null ? null : level;
  }

  bool get _isPhoneMoved {
    final gravity = _gravity;
    final level = _storedLevel;
    return gravity != null &&
        level != null &&
        gravity.angleDegreesTo(level.gravity) > _movedDegrees;
  }

  LevelState get _levelState {
    if (_capture != null) return const LevelState(LevelStateKind.capturing);
    final level = _storedLevel;
    if (level == null) return const LevelState(LevelStateKind.notSet);
    if (_isPhoneMoved) return const LevelState(LevelStateKind.phoneMoved);
    return LevelState(LevelStateKind.set, level.date);
  }

  Attitude? get _currentAttitude {
    final gravity = _gravity;
    if (gravity == null || _isPhoneMoved) return null;
    final level = _storedLevel?.gravity ??
        OffRoadAttitude.defaultLevel(gravity, wasFlat: _isFlat).level;
    return OffRoadAttitude.attitude(gravity: gravity, level: level);
  }

  static bool _isOver(double degrees, double limit, bool wasOn) =>
      degrees.abs() >= (wasOn ? limit - _warningHysteresis : limit);

  void _clearSession() {
    _max = const TiltMax();
    _clearWarnings();
  }

  void _clearWarnings() {
    _rollWarning = false;
    _pitchWarning = false;
  }
}
