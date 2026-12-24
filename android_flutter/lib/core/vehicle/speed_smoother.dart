// speed_smoother.dart. Display-only smoothing of the quantised vehicle speed (Consult 0x1102 moves in 2 km/h steps).
// Feed it the real samples, then ask for the number to draw at each display frame. Never use it for trips,
// fuel, acceleration timing or alerts. Pure and deterministic: evaluating does not change any state.
// The car speed is always the reference. Optional GPS speed can fill in the odd number between two car steps and
// confirm a reversal early; optional RPM/throttle only shorten waiting. None of them moves the number on its own.
import 'dart:math' as math;

import '../interfaces.dart' show deepEquals, deepHash;
import 'speed_fusion.dart';

enum Trend { steady, rising, falling }

class SpeedSmoother {
  SpeedSmoother();

  /// How far past the last sample a trend may be projected (seconds).
  static const double maxExtrapolation = 0.25;

  /// Projection cap (km/h). Below 0.5, so the rounded number never passes the last accepted sample.
  static const double maxLeadKmh = 0.49;

  /// Longest glide between two values (seconds), used for slow, even speed changes.
  static const double maxGlide = 0.6;

  /// A one-step reversal must last this long to be shown; a bigger change, or a stop, is shown at once.
  static const double reversalHold = 1.0;

  /// With the reading unchanged this long, the direction is forgotten: the next step is shown at once.
  static const double settleTime = 3.0;

  /// Unchanged this long means the trend is steady.
  static const double steadyAfter = 1.0;

  /// After a gap this long the display holds the last sample and the next sample is taken as is.
  static const double gapLimit = 2.0;

  /// Hold for a one-step reversal when RPM/throttle point the same way (the car must still report it throughout).
  static const double hintedReversalHold = 0.3;

  /// Hold for a one-step reversal while GPS shows a constant speed: the sensor is dithering on a step boundary.
  static const double steadyReversalHold = 2.5;

  /// Longest glide when GPS shows the real speed is still on its way to the new car step.
  static const double maxGPSGlide = 1.2;

  /// GPS must be this far (km/h) from the car step to show the number in between; less when hints agree.
  static const double gpsMargin = 0.7;
  static const double hintedGPSMargin = 0.45;

  /// Back within this distance, the display returns to the car step.
  static const double gpsReturn = 0.2;

  /// Car reading unchanged this long before a fix may teach the GPS/car scale.
  static const double learnAfter = 3.0;

  static const double _periodMin = 0.08;
  static const double _periodMax = 0.4;

  /// Sensor step: 2 km/h until an odd value proves a finer sensor (standard OBD PID 0D).
  double _quantum = 2;
  double _period = 0.25;
  DateTime? _lastSample;

  /// Last accepted sample value: where the display settles.
  double? _stable;
  double _direction = 0;
  DateTime _changedAt = distantPast;

  /// Last time the reading changed or disagreed with [_stable].
  DateTime _activeAt = distantPast;

  /// Start of the current run of held-back one-step reversals.
  DateTime? _heldSince;
  double _glideFrom = 0;
  double _glideTo = 0;
  DateTime _glideStart = distantPast;
  double _glideTime = 0;
  GPSSpeedTrack _gps = GPSSpeedTrack();
  SpeedTrendHints _hints = SpeedTrendHints();

  /// -1, 0 or 1 km/h from [_stable], set by GPS between two car steps.
  double _offset = 0;

  GPSSpeedTrack get gps => _gps;

  SpeedSmoother copy() => SpeedSmoother()
    .._quantum = _quantum
    .._period = _period
    .._lastSample = _lastSample
    .._stable = _stable
    .._direction = _direction
    .._changedAt = _changedAt
    .._activeAt = _activeAt
    .._heldSince = _heldSince
    .._glideFrom = _glideFrom
    .._glideTo = _glideTo
    .._glideStart = _glideStart
    .._glideTime = _glideTime
    .._gps = _gps.copy()
    .._hints = _hints.copy()
    .._offset = _offset;

  /// Forgets the current speed. The learned GPS/car scale is kept.
  void reset() {
    _gps.clearFixes();
    _quantum = 2;
    _period = 0.25;
    _lastSample = null;
    _stable = null;
    _direction = 0;
    _changedAt = distantPast;
    _activeAt = distantPast;
    _heldSince = null;
    _glideFrom = 0;
    _glideTo = 0;
    _glideStart = distantPast;
    _glideTime = 0;
    _hints = SpeedTrendHints();
    _offset = 0;
  }

  /// Adds a GPS speed. Invalid (negative), inaccurate or repeated fixes are ignored. It takes effect with the next
  /// car sample, never by itself. [speedAccuracy] is in m/s, as reported by the receiver.
  void addGPS({
    required double kmh,
    required double speedAccuracy,
    required DateTime at,
  }) {
    final double? s = _stable;
    final GPSFix? fix =
        _gps.add(kmh: kmh, speedAccuracy: speedAccuracy, at: at, carKmh: s);
    final DateTime? lastSample = _lastSample;
    if (fix == null ||
        s == null ||
        lastSample == null ||
        _heldSince != null ||
        secondsBetween(fix.time, _changedAt) < learnAfter ||
        secondsBetween(fix.time, lastSample) > 1 ||
        _gps.direction(at: at) != 0) {
      return;
    }
    _gps.learn(fix, carKmh: s);
  }

  /// Trend hint only.
  void addRPM(double value, {required DateTime at}) =>
      _hints.addRPM(value, at: at);

  /// Trend hint only. Percent or volts.
  void addThrottle(double value, {required DateTime at}) =>
      _hints.addThrottle(value, at: at);

  /// Adds a real sample. Repeated or older timestamps are ignored, so it is safe to call every frame.
  void add(double value, {required DateTime at}) {
    if (!value.isFinite) return;
    final DateTime? previous = _lastSample;
    if (previous != null && !at.isAfter(previous)) return;
    final double x = math.max(value, 0.0);
    if (x.remainder(2) != 0) _quantum = 1;

    final double? s = _stable;
    if (s == null ||
        previous == null ||
        secondsBetween(at, previous) > gapLimit) {
      _snap(x, at);
      return;
    }
    final double gap = secondsBetween(at, previous);
    _lastSample = at;
    _period = math.min(
      math.max(_period + 0.3 * (gap - _period), _periodMin),
      _periodMax,
    );

    if (x == s) {
      _heldSince = null;
      if (secondsBetween(at, _activeAt) > settleTime) _direction = 0;
      _setOffset(_gpsOffset(s, at), at);
      return;
    }

    final double newDirection = x > s ? 1 : -1;
    final bool reversal = newDirection == -_direction &&
        secondsBetween(at, _activeAt) <= settleTime;
    _activeAt = at;
    if (reversal && x > 0 && (x - s).abs() <= _quantum) {
      final DateTime since = _heldSince ?? at;
      _heldSince = since;
      if (secondsBetween(at, since) < _hold(newDirection, at)) {
        _setOffset(0, at);
        return;
      }
    }
    _accept(x, s, newDirection, at);
  }

  /// Continuous display speed (km/h) at [at]; null before the first sample. Holds the last sample when data stops.
  double? value({required DateTime at}) {
    final double? stable = _stable;
    final DateTime? lastSample = _lastSample;
    if (stable == null || lastSample == null) return null;
    if (secondsBetween(at, lastSample) > gapLimit) return stable;
    if (_glideTime <= 0) return _glideTo;
    final double f = math.min(
      math.max(secondsBetween(at, _glideStart) / _glideTime, 0.0),
      1.0,
    );
    return math.max(
      f >= 1 ? _glideTo : _glideFrom + (_glideTo - _glideFrom) * f,
      0.0,
    );
  }

  Trend trend({required DateTime at}) {
    if (_direction == 0 || secondsBetween(at, _changedAt) > steadyAfter) {
      return Trend.steady;
    }
    return _direction > 0 ? Trend.rising : Trend.falling;
  }

  /// GPS measuring the same change confirms it at once; hints only shorten the wait.
  double _hold(double newDirection, DateTime date) {
    if (_gps.direction(at: date) == newDirection) return 0;
    if (_hints.direction(at: date) == newDirection) return hintedReversalHold;
    return _gps.isSteady(at: date) ? steadyReversalHold : reversalHold;
  }

  /// Between two 2 km/h steps, GPS can show that the speed is already on its way to the next one.
  double _gpsOffset(double s, DateTime date) {
    // A fix from before the last car step says nothing about the time since.
    if (s <= 0 || _quantum != 2 || !_gps.isFresh(at: date)) return 0;
    final ({DateTime time, double raw, double fitted})? level = _gps.level();
    if (level == null || level.time.isBefore(_changedAt)) return 0;
    final double raw = level.raw - s;
    final double fitted = level.fitted - s;
    if (_offset != 0) return fitted * _offset > gpsReturn ? _offset : 0;
    final double trend = _gps.direction(at: date);
    final double hint = _hints.direction(at: date);
    if (trend == 0 || hint == -trend) return 0;
    final double margin = hint == trend ? hintedGPSMargin : gpsMargin;
    return math.min(raw * trend, fitted * trend) >= margin ? trend : 0;
  }

  void _setOffset(double value, DateTime date) {
    final double? s = _stable;
    if (value == _offset || s == null) return;
    _glideFrom = this.value(at: date) ?? s;
    _glideTo = s + value;
    _glideStart = date;
    _glideTime = _period;
    _offset = value;
  }

  void _snap(double x, DateTime date) {
    _lastSample = date;
    _stable = x;
    _direction = 0;
    _offset = 0;
    _heldSince = null;
    _changedAt = date;
    _activeAt = date;
    _glideFrom = x;
    _glideTo = x;
    _glideTime = 0;
  }

  void _accept(double x, double s, double newDirection, DateTime date) {
    double from = value(at: date) ?? s;
    final double sinceChange = secondsBetween(date, _changedAt);
    // Two changes the same way in quick succession: a real trend, so pace the digits and lean ahead a little.
    final bool confirmed =
        newDirection == _direction && sinceChange <= settleTime;
    double lead = 0;
    double glide = _period;
    if (x == 0) {
      glide = math.min(_period, maxExtrapolation);
    } else if (confirmed && sinceChange > 0) {
      final double rate = (x - s).abs() / sinceChange;
      // Foot off, or RPM/GPS already going the other way: do not lean ahead.
      final bool opposed = _hints.direction(at: date) == -newDirection ||
          _gps.direction(at: date) == -newDirection;
      lead = opposed
          ? 0
          : math.min(rate * math.min(_period, maxExtrapolation), maxLeadKmh);
      glide = math.min(math.max(_period, sinceChange), maxGlide);
    }
    // A 2 km/h step often arrives while the real speed is only halfway: let GPS time the last digit.
    // The target stays the car value.
    if (_quantum == 2 && x > 0 && (x - s).abs() <= _quantum) {
      final double? wait = _gps.timeToReach(
        x - newDirection * 0.5,
        direction: newDirection,
        at: date,
      );
      if (wait != null) {
        // Show the number in between now, and the step itself (two thirds of the way) when GPS gets there.
        final double halfway = x - newDirection * 1.49;
        from = newDirection > 0
            ? math.max(from, halfway)
            : math.min(from, halfway);
        glide = math.min(math.max(_period, wait * 1.5), maxGPSGlide);
      }
    }
    _glideFrom = from;
    _glideTo = x + newDirection * lead;
    _glideStart = date;
    _glideTime = glide;
    _stable = x;
    _offset = 0;
    _direction = newDirection;
    _changedAt = date;
    _heldSince = null;
  }

  List<Object?> get _state => <Object?>[
        _quantum,
        _period,
        _lastSample,
        _stable,
        _direction,
        _changedAt,
        _activeAt,
        _heldSince,
        _glideFrom,
        _glideTo,
        _glideStart,
        _glideTime,
        _gps,
        _hints,
        _offset,
      ];

  @override
  bool operator ==(Object other) =>
      other is SpeedSmoother && deepEquals(_state, other._state);

  @override
  int get hashCode => deepHash(_state);
}

/// Keeps the over-limit colour from flickering while the real speed dithers around the threshold:
/// on at once, off only after the real alert has been clear for [hold] seconds.
class OverLimitLatch {
  OverLimitLatch();

  static const double hold = 1.0;
  DateTime? _lastOver;

  bool update({required bool isOver, required DateTime now}) {
    if (isOver) {
      _lastOver = now;
      return true;
    }
    final DateTime? last = _lastOver;
    if (last == null) return false;
    if (secondsBetween(now, last) < hold) return true;
    _lastOver = null;
    return false;
  }
}
