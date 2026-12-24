// speed_fusion.dart. Supporting evidence for `SpeedSmoother` (display only): a short GPS speed track, and trend hints
// from RPM and throttle. The GPS track is a measurement; the hints only ever change how soon a measured change is shown.
import 'dart:math' as math;

import '../interfaces.dart' show deepEquals, deepHash;

/// Seconds from [b] to [a].
double secondsBetween(DateTime a, DateTime b) =>
    a.difference(b).inMicroseconds / 1000000.0;

DateTime addSeconds(DateTime date, double seconds) =>
    date.add(Duration(microseconds: (seconds * 1000000.0).round()));

/// Long before any sample. `DateTime.utc(1)` keeps differences inside the range of `Duration`.
final DateTime distantPast = DateTime.utc(1);

double _clamp(double value, double low, double high) =>
    math.min(math.max(value, low), high);

class GPSFix {
  const GPSFix({required this.time, required this.kmh, required this.sigma});

  final DateTime time;
  final double kmh;
  final double sigma;

  @override
  bool operator ==(Object other) =>
      other is GPSFix &&
      other.time == time &&
      other.kmh == kmh &&
      other.sigma == sigma;

  @override
  int get hashCode => Object.hash(time, kmh, sigma);
}

/// Recent usable GPS speeds, with an accuracy-weighted straight-line fit and the learned GPS/car scale.
class GPSSpeedTrack {
  GPSSpeedTrack();

  /// A fix describes the speed this long before its timestamp (receiver filtering). Estimate, not measured on the car.
  static const double latency = 0.4;

  /// Fixes with a worse reported speed accuracy (m/s, 1 sigma) are ignored.
  static const double maxSpeedAccuracy = 1.0;

  /// Without a usable fix for this long, GPS is ignored (tunnel).
  static const double staleAfter = 2.5;
  static const double window = 4.0;

  /// GPS/car scale limits (tyre size, speedometer error).
  static const double ratioMin = 0.9;
  static const double ratioMax = 1.1;

  /// Scale is learned only at or above this car speed (km/h), where one 2 km/h step matters least.
  static const double minLearningKmh = 40;

  /// Fixes needed before the GPS level (not just its slope) is trusted.
  static const int minLearned = 10;

  /// A slope counts only when it exceeds both of these: km/h per second, and multiples of its standard error.
  static const double minSlope = 0.5;
  static const double slopeSigmas = 2.5;

  /// Steady: slope below this, and known at least this well (km/h per second).
  static const double steadySlope = 0.35;
  static const double maxSteadyError = 0.6;

  List<GPSFix> _fixes = <GPSFix>[];
  double _ratio = 1;
  int _learned = 0;
  DateTime? _lastDate;

  List<GPSFix> get fixes => List<GPSFix>.unmodifiable(_fixes);
  double get ratio => _ratio;
  int get learned => _learned;

  GPSSpeedTrack copy() => GPSSpeedTrack()
    .._fixes = List<GPSFix>.of(_fixes)
    .._ratio = _ratio
    .._learned = _learned
    .._lastDate = _lastDate;

  /// Drops the fixes, keeps the learned scale.
  void clearFixes() {
    _fixes = <GPSFix>[];
    _lastDate = null;
  }

  /// Adds a fix; returns it (time corrected for latency) when usable. [carKmh] rejects gross disagreement.
  GPSFix? add({
    required double kmh,
    required double speedAccuracy,
    required DateTime at,
    double? carKmh,
  }) {
    final DateTime? lastDate = _lastDate;
    if (lastDate != null && !at.isAfter(lastDate)) return null;
    if (!kmh.isFinite ||
        !speedAccuracy.isFinite ||
        kmh < 0 ||
        speedAccuracy < 0 ||
        speedAccuracy > maxSpeedAccuracy) {
      return null;
    }
    _lastDate = at;
    if (carKmh != null &&
        (kmh / _ratio - carKmh).abs() > 8 + 0.12 * carKmh) {
      return null;
    }
    // Some receivers report 0 accuracy; never give a single fix unlimited weight.
    final GPSFix fix = GPSFix(
      time: addSeconds(at, -latency),
      kmh: kmh,
      sigma: math.max(speedAccuracy * 3.6, 0.4),
    );
    _fixes.removeWhere((GPSFix f) => secondsBetween(fix.time, f.time) > window);
    _fixes.add(fix);
    return fix;
  }

  /// Learns the scale from a fix taken while the car reading was steady. Better fixes count more.
  void learn(GPSFix fix, {required double carKmh}) {
    if (!(carKmh >= minLearningKmh)) return;
    final double sample = _clamp(fix.kmh / carKmh, ratioMin, ratioMax);
    final double trust = math.min(1 / fix.sigma, 1.0);
    _ratio += math.max(1 / (_learned + 1), 0.03) *
        (_learned == 0 ? 1.0 : trust) *
        (sample - _ratio);
    _learned = math.min(_learned + 1, 1000);
  }

  bool isFresh({required DateTime at}) {
    if (_fixes.isEmpty) return false;
    return secondsBetween(at, _fixes.last.time) <= staleAfter + latency;
  }

  /// Direction of a clear GPS speed change: 1, -1, or 0 when steady, unsure or stale.
  double direction({required DateTime at}) {
    if (!isFresh(at: at)) return 0;
    final ({double slope, double slopeError, double atLast})? f = _fit();
    if (f == null ||
        f.slope.abs() < minSlope ||
        f.slope.abs() < slopeSigmas * f.slopeError) {
      return 0;
    }
    return f.slope > 0 ? 1 : -1;
  }

  /// GPS clearly shows no speed change (as opposed to not knowing).
  bool isSteady({required DateTime at}) {
    if (!isFresh(at: at)) return false;
    final ({double slope, double slopeError, double atLast})? f = _fit();
    if (f == null) return false;
    return f.slope.abs() <= steadySlope && f.slopeError <= maxSteadyError;
  }

  /// Seconds until GPS (projected at its own slope) reaches [kmh] in car units, moving in [direction].
  /// Null when unknown or not moving that way. Negative once passed.
  double? timeToReach(
    double kmh, {
    required double direction,
    required DateTime at,
  }) {
    if (_learned < minLearned ||
        this.direction(at: at) != direction ||
        _fixes.isEmpty) {
      return null;
    }
    final ({double slope, double slopeError, double atLast})? f = _fit();
    if (f == null) return null;
    return (kmh * _ratio - f.atLast) / f.slope -
        secondsBetween(at, _fixes.last.time);
  }

  /// Latest GPS speed in car units with its time: the latest fix and the fit at that moment, no projection.
  ({DateTime time, double raw, double fitted})? level() {
    if (_learned < minLearned || _fixes.isEmpty) return null;
    final ({double slope, double slopeError, double atLast})? f = _fit();
    if (f == null) return null;
    final GPSFix last = _fixes.last;
    return (time: last.time, raw: last.kmh / _ratio, fitted: f.atLast / _ratio);
  }

  ({double slope, double slopeError, double atLast})? _fit() {
    if (_fixes.length < 3) return null;
    final GPSFix last = _fixes.last;
    if (secondsBetween(last.time, _fixes.first.time) < 1.5) return null;
    double w = 0;
    double wt = 0;
    double wv = 0;
    for (final GPSFix f in _fixes) {
      final double k = 1 / (f.sigma * f.sigma);
      w += k;
      wt += k * secondsBetween(f.time, last.time);
      wv += k * f.kmh;
    }
    final double mt = wt / w;
    final double mv = wv / w;
    double tt = 0;
    double tv = 0;
    for (final GPSFix f in _fixes) {
      final double k = 1 / (f.sigma * f.sigma);
      final double dt = secondsBetween(f.time, last.time) - mt;
      tt += k * dt * dt;
      tv += k * dt * (f.kmh - mv);
    }
    if (!(tt > 0)) return null;
    final double slope = tv / tt;
    return (
      slope: slope,
      slopeError: 1 / math.sqrt(tt),
      atLast: mv - slope * mt,
    );
  }

  List<Object?> get _state => <Object?>[_fixes, _ratio, _learned, _lastDate];

  @override
  bool operator ==(Object other) =>
      other is GPSSpeedTrack && deepEquals(_state, other._state);

  @override
  int get hashCode => deepHash(_state);
}

class _Point {
  const _Point(this.time, this.value);

  final DateTime time;
  final double value;

  @override
  bool operator ==(Object other) =>
      other is _Point && other.time == time && other.value == value;

  @override
  int get hashCode => Object.hash(time, value);
}

/// Which way RPM and throttle point. Never a speed. Unit-free, so it needs no gear, tyre or sensor constants.
class SpeedTrendHints {
  SpeedTrendHints();

  /// RPM change per second relative to RPM. Slower is noise; faster is a shift, slip or free revving, not road speed.
  static const double rpmRateMin = 0.015;
  static const double rpmRateMax = 0.25;

  /// A jump this large between two samples is a gear shift: RPM is ignored for [shiftBlock].
  static const double shiftJump = 0.08;
  static const double shiftBlock = 1.0;

  /// Pedal movement that counts, as a share of the throttle range seen so far.
  static const double throttleMove = 0.15;
  static const double throttleHold = 1.5;

  List<_Point> _rpm = <_Point>[];
  DateTime _rpmBlockedUntil = distantPast;
  List<_Point> _throttle = <_Point>[];
  double? _throttleLow;
  double? _throttleHigh;
  double _throttleSign = 0;
  DateTime _throttleAt = distantPast;

  SpeedTrendHints copy() => SpeedTrendHints()
    .._rpm = List<_Point>.of(_rpm)
    .._rpmBlockedUntil = _rpmBlockedUntil
    .._throttle = List<_Point>.of(_throttle)
    .._throttleLow = _throttleLow
    .._throttleHigh = _throttleHigh
    .._throttleSign = _throttleSign
    .._throttleAt = _throttleAt;

  void addRPM(double value, {required DateTime at}) {
    if (!value.isFinite || value < 0) return;
    if (_rpm.isNotEmpty) {
      final _Point last = _rpm.last;
      if (!at.isAfter(last.time)) return;
      if (last.value > 0 &&
          (value - last.value).abs() / last.value > shiftJump) {
        _rpm = <_Point>[];
        _rpmBlockedUntil = addSeconds(at, shiftBlock);
      }
    }
    _rpm.removeWhere((_Point p) => secondsBetween(at, p.time) > 1.1);
    _rpm.add(_Point(at, value));
  }

  /// Any unit (percent or volts): only movement relative to the range seen is used.
  void addThrottle(double value, {required DateTime at}) {
    if (!value.isFinite) return;
    if (_throttle.isNotEmpty && !at.isAfter(_throttle.last.time)) return;
    final double low = math.min(_throttleLow ?? value, value);
    final double high = math.max(_throttleHigh ?? value, value);
    _throttleLow = low;
    _throttleHigh = high;
    _throttle.removeWhere((_Point p) => secondsBetween(at, p.time) > 1.2);
    if (_throttle.isNotEmpty && high - low >= 0.2 * high.abs() && high > low) {
      final double move = (value - _throttle.first.value) / (high - low);
      if (move.abs() >= throttleMove) {
        _throttleSign = move > 0 ? 1 : -1;
        _throttleAt = at;
      }
    }
    _throttle.add(_Point(at, value));
  }

  /// 1 rising, -1 falling, 0 none or the two disagree.
  double direction({required DateTime at}) {
    final double t =
        secondsBetween(at, _throttleAt) <= throttleHold ? _throttleSign : 0;
    final double r = _rpmDirection(at);
    if (r == 0) return t;
    return t == -r ? 0 : r;
  }

  double _rpmDirection(DateTime date) {
    if (date.isBefore(_rpmBlockedUntil) || _rpm.isEmpty) return 0;
    final _Point first = _rpm.first;
    final _Point last = _rpm.last;
    if (secondsBetween(date, last.time) > 1) return 0;
    final double dt = secondsBetween(last.time, first.time);
    final double mean = (first.value + last.value) / 2;
    if (dt < 0.6 || mean <= 0) return 0;
    final double rate = (last.value - first.value) / dt / mean;
    if (rate.abs() < rpmRateMin || rate.abs() > rpmRateMax) return 0;
    return rate > 0 ? 1 : -1;
  }

  List<Object?> get _state => <Object?>[
        _rpm,
        _rpmBlockedUntil,
        _throttle,
        _throttleLow,
        _throttleHigh,
        _throttleSign,
        _throttleAt,
      ];

  @override
  bool operator ==(Object other) =>
      other is SpeedTrendHints && deepEquals(_state, other._state);

  @override
  int get hashCode => deepHash(_state);
}
