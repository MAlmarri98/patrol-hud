// acceleration_test.dart. Port of AccelerationTest.swift. 0-100, 100-200, 0-200 km/h and quarter
// mile from timestamped speed samples (pure logic).
import 'dart:math' as math;

import '../interfaces.dart';
import '../pid/core_types.dart';

/// One speed sample. GPS samples must already have passed [AccelerationTest.gpsIsGood].
class AccelerationPoint extends Value {
  const AccelerationPoint({
    required this.time,
    required this.kmh,
    required this.source,
  });

  final DateTime time;
  final double kmh;
  final AccelerationSource source;

  @override
  List<Object?> get props => <Object?>[time, kmh, source];
}

extension AccelerationResultsIsEmpty on AccelerationResults {
  bool get isEmpty =>
      zeroTo100 == null &&
      hundredTo200 == null &&
      zeroTo200 == null &&
      quarterMile == null;
}

extension AccelerationPhaseIsActive on AccelerationPhase {
  bool get isActive => switch (this) {
        AccelerationPhase.armed ||
        AccelerationPhase.ready ||
        AccelerationPhase.running =>
          true,
        AccelerationPhase.finished || AccelerationPhase.cancelled => false,
      };
}

/// Both sources are timed side by side and never mixed. GPS wins while its signal stays good.
class AccelerationTest implements AccelerationView {
  AccelerationTest({required DateTime now}) : _armedAt = now;

  static const double quarterMileMeters = 402.336;

  /// Seconds without a start before the test gives up.
  static const double armTimeout = 180;

  /// Seconds a run may last.
  static const double runTimeout = 90;

  /// Longest gap between samples, seconds.
  static const double maxGap = 2.5;

  final AccelerationTrack _car = AccelerationTrack();
  final AccelerationTrack _gps = AccelerationTrack();
  final DateTime _armedAt;
  AccelerationPhase? _ended;
  AccelerationCancelReason? _cancelReason;
  AccelerationSource? _endedSource;

  /// Speed in m/s, accuracies in m and m/s.
  static bool gpsIsGood({
    required double speed,
    required double horizontalAccuracy,
    required double speedAccuracy,
  }) =>
      speed >= 0 &&
      horizontalAccuracy >= 0 &&
      horizontalAccuracy <= 15 &&
      speedAccuracy >= 0 &&
      speedAccuracy <= 0.8;

  @override
  AccelerationSource get source {
    final AccelerationSource? ended = _endedSource;
    if (ended != null) return ended;
    if (!_gps.isUsable) return AccelerationSource.car;
    if (!_car.isUsable) return AccelerationSource.gps;
    if (_car.hasStandingStart != _gps.hasStandingStart &&
        (_car.isRunning || _gps.isRunning)) {
      return _car.hasStandingStart
          ? AccelerationSource.car
          : AccelerationSource.gps;
    }
    return AccelerationSource.gps;
  }

  AccelerationTrack get _chosen => switch (source) {
        AccelerationSource.car => _car,
        AccelerationSource.gps => _gps,
      };

  @override
  AccelerationPhase get phase {
    final AccelerationPhase? ended = _ended;
    if (ended != null) return ended;
    final AccelerationTrack track = _chosen;
    if (track.isRunning) return AccelerationPhase.running;
    return track.isStandingStill
        ? AccelerationPhase.ready
        : AccelerationPhase.armed;
  }

  @override
  AccelerationCancelReason? get cancelReason => _cancelReason;

  @override
  AccelerationResults get results => _chosen.results;

  @override
  double? get speedKmh => _chosen.last?.kmh;

  @override
  DateTime? get startedAt => _chosen.startedAt;

  /// The run started while rolling, so only 100-200 is timed.
  @override
  bool get isRolling => _chosen.isRunning && !_chosen.hasStandingStart;

  void add(AccelerationPoint p) {
    if (_ended != null || !p.kmh.isFinite || p.kmh < 0) return;
    switch (p.source) {
      case AccelerationSource.car:
        _car.add(p);
      case AccelerationSource.gps:
        _gps.add(p);
    }
    _evaluate(p.time);
  }

  /// Call regularly so a lost signal and the timeouts are noticed without samples.
  void tick({required DateTime now}) {
    if (_ended != null) return;
    _car.checkGap(now);
    _gps.checkGap(now);
    _evaluate(now);
  }

  void cancel([
    AccelerationCancelReason reason = AccelerationCancelReason.user,
  ]) {
    if (_ended != null) return;
    _finishOr(reason);
  }

  void _evaluate(DateTime now) {
    final AccelerationTrack track = _chosen;
    final AccelerationTrackEnd? end = track.end;
    final DateTime? started = track.startedAt;
    if (end != null) {
      switch (end) {
        case AccelerationTrackEnd.complete:
          _finish(AccelerationPhase.finished);
        case AccelerationTrackEnd.slowedDown:
          _finishOr(AccelerationCancelReason.slowedDown);
        case AccelerationTrackEnd.signalLost:
          _finishOr(AccelerationCancelReason.signalLost);
      }
    } else if (started != null) {
      if (now.timeIntervalSince(started) > runTimeout) {
        _finishOr(AccelerationCancelReason.timeout);
      }
    } else if (now.timeIntervalSince(_armedAt) > armTimeout) {
      _finish(AccelerationPhase.cancelled, AccelerationCancelReason.timeout);
    }
  }

  /// Finished when something was timed, otherwise cancelled with [reason].
  void _finishOr(AccelerationCancelReason reason) {
    if (results.isEmpty) {
      _finish(AccelerationPhase.cancelled, reason);
    } else {
      _finish(AccelerationPhase.finished);
    }
  }

  void _finish(AccelerationPhase phase, [AccelerationCancelReason? reason]) {
    _endedSource = source;
    _cancelReason = reason;
    _ended = phase;
  }
}

enum AccelerationTrackEnd { complete, slowedDown, signalLost }

/// The timing of one speed source.
class AccelerationTrack {
  /// Below this the vehicle counts as standing.
  static const double stillKmh = 1.5;

  /// The launch line is fitted once the speed reaches this.
  static const double launchFitKmh = 10;

  /// Creeping longer than this below [launchFitKmh] is not a launch, seconds.
  static const double maxCreep = 3;

  /// The start may be this much before the last standing sample, seconds.
  static const double hiddenStart = 0.5;

  /// Dropping this far below the peak ends the run.
  static const double dropKmh = 8;

  AccelerationPoint? _last;
  AccelerationTrackEnd? _end;
  bool _hasStandingStart = false;
  DateTime? _lastStill;
  List<AccelerationPoint> _rising = <AccelerationPoint>[];
  DateTime? _launch;
  DateTime? _passed100;
  double _peak = 0;
  double _meters = 0;

  double? _zeroTo100;
  double? _hundredTo200;
  double? _zeroTo200;
  double? _quarterMile;
  double? _trapSpeedKmh;

  AccelerationPoint? get last => _last;
  AccelerationTrackEnd? get end => _end;
  bool get hasStandingStart => _hasStandingStart;

  AccelerationResults get results => AccelerationResults(
        zeroTo100: _zeroTo100,
        hundredTo200: _hundredTo200,
        zeroTo200: _zeroTo200,
        quarterMile: _quarterMile,
        trapSpeedKmh: _trapSpeedKmh,
      );

  bool get isUsable => _last != null && _end != AccelerationTrackEnd.signalLost;
  bool get isRunning =>
      _launch != null || _rising.isNotEmpty || _passed100 != null;
  bool get isStandingStill =>
      _lastStill != null && _rising.isEmpty && _launch == null;
  DateTime? get startedAt =>
      _launch ?? (_rising.isEmpty ? _passed100 : _rising.first.time);

  void _reset() {
    _last = null;
    _end = null;
    _hasStandingStart = false;
    _lastStill = null;
    _rising = <AccelerationPoint>[];
    _launch = null;
    _passed100 = null;
    _peak = 0;
    _meters = 0;
    _zeroTo100 = null;
    _hundredTo200 = null;
    _zeroTo200 = null;
    _quarterMile = null;
    _trapSpeedKmh = null;
  }

  void checkGap(DateTime now) {
    final AccelerationPoint? last = _last;
    if (last == null || _end != null) return;
    if (now.timeIntervalSince(last.time) <= AccelerationTest.maxGap) return;
    if (isRunning) {
      _end = AccelerationTrackEnd.signalLost;
    } else {
      _reset();
    }
  }

  void add(AccelerationPoint p) {
    if (_end != null) return;
    final AccelerationPoint? newest = _last;
    if (newest != null && !p.time.isAfter(newest.time)) return;
    checkGap(p.time);
    if (_end != null) return;
    final AccelerationPoint? previous = _last;
    _last = p;

    final DateTime? launch = _launch;
    final DateTime? lastStill = _lastStill;
    if (launch != null) {
      if (previous != null) _advance(launch, previous, p);
    } else if (p.kmh < stillKmh) {
      _reset();
      _last = p;
      _lastStill = p.time;
      _hasStandingStart = true;
    } else if (lastStill != null) {
      _rising.add(p);
      if (p.time.timeIntervalSince(_rising.first.time) > maxCreep &&
          p.kmh < launchFitKmh) {
        _reset();
        _last = p;
      } else if (_rising.length >= 2 && p.kmh >= launchFitKmh) {
        _begin(launchTime(_rising, lastStill: lastStill));
      }
    } else if (previous != null) {
      _roll(previous, p);
    }
  }

  /// Where the fitted speed line crosses 0, not later than the first moving sample.
  static DateTime launchTime(
    List<AccelerationPoint> points, {
    required DateTime lastStill,
  }) {
    final DateTime first = points.first.time;
    double tSum = 0;
    double vSum = 0;
    for (final AccelerationPoint p in points) {
      tSum += p.time.timeIntervalSince(first);
      vSum += p.kmh;
    }
    final double tMean = tSum / points.length;
    final double vMean = vSum / points.length;
    double top = 0;
    double bottom = 0;
    for (final AccelerationPoint p in points) {
      final double t = p.time.timeIntervalSince(first) - tMean;
      top += t * (p.kmh - vMean);
      bottom += t * t;
    }
    if (!(bottom > 0 && top > 0)) return lastStill;
    final double zero = tMean - vMean * bottom / top;
    final double earliest = lastStill.timeIntervalSince(first) - hiddenStart;
    return first.addingTimeInterval(math.min(0.0, math.max(earliest, zero)));
  }

  void _begin(DateTime time) {
    _launch = time;
    AccelerationPoint from =
        AccelerationPoint(time: time, kmh: 0, source: _rising.first.source);
    for (final AccelerationPoint p in _rising) {
      if (!p.time.isAfter(time)) continue;
      _advance(time, from, p);
      from = p;
    }
  }

  void _advance(DateTime launch, AccelerationPoint a, AccelerationPoint b) {
    final double offset = a.time.timeIntervalSince(launch);
    final double dt = b.time.timeIntervalSince(a.time);
    final double? to100 = _crossing(100, a, b);
    if (to100 != null) _zeroTo100 = offset + to100;
    final double? to200 = _crossing(200, a, b);
    if (to200 != null) {
      final double total = offset + to200;
      final double? hundred = _zeroTo100;
      _zeroTo200 = total;
      if (hundred != null) _hundredTo200 = total - hundred;
    }

    final double v0 = a.kmh / 3.6;
    final double v1 = b.kmh / 3.6;
    final double step = (v0 + v1) / 2 * dt;
    final double missing = AccelerationTest.quarterMileMeters - _meters;
    if (_quarterMile == null && step >= missing && step > 0) {
      final double acceleration = (v1 - v0) / dt;
      final double vEnd =
          math.sqrt(math.max(0.0, v0 * v0 + 2 * acceleration * missing));
      _quarterMile = offset + 2 * missing / (v0 + vEnd);
      _trapSpeedKmh = vEnd * 3.6;
    }
    _meters += step;
    _peak = math.max(_peak, b.kmh);
    if (_zeroTo200 != null && _quarterMile != null) {
      _end = AccelerationTrackEnd.complete;
    } else if (b.kmh < _peak - dropKmh || b.kmh < stillKmh) {
      _end = AccelerationTrackEnd.slowedDown;
    }
  }

  void _roll(AccelerationPoint a, AccelerationPoint b) {
    final DateTime? passed = _passed100;
    if (passed != null) {
      _peak = math.max(_peak, b.kmh);
      final double? to200 = _crossing(200, a, b);
      if (to200 != null) {
        _hundredTo200 = a.time.timeIntervalSince(passed) + to200;
        _end = AccelerationTrackEnd.complete;
      } else if (b.kmh < 100) {
        _passed100 = null;
        _peak = 0;
      } else if (b.kmh < _peak - dropKmh) {
        _end = AccelerationTrackEnd.slowedDown;
      }
      return;
    }
    final double? to100 = _crossing(100, a, b);
    if (to100 != null) {
      _passed100 = a.time.addingTimeInterval(to100);
      _peak = b.kmh;
    }
  }

  /// Seconds after [a] at which the line to [b] reaches [kmh].
  static double? _crossing(
    double kmh,
    AccelerationPoint a,
    AccelerationPoint b,
  ) {
    if (a.kmh >= kmh || b.kmh < kmh) return null;
    return b.time.timeIntervalSince(a.time) *
        (kmh - a.kmh) /
        (b.kmh - a.kmh);
  }
}
