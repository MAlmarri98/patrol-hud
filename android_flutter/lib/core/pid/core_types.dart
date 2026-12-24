// core_types.dart. Clocks, ids, log sink and small helpers (Swift: PIDDecoding/CoreTypes.swift).
// The value types themselves are in interfaces.dart. Pure Dart.

import 'dart:async';
import 'dart:math';

import '../interfaces.dart';

/// The real clock. All dates are UTC.
class SystemTimeSource implements TimeSource {
  const SystemTimeSource();

  @override
  DateTime now() => DateTime.now().toUtc();

  @override
  Future<void> sleep(Duration duration, {CancelToken? cancel}) {
    if (cancel != null && cancel.isCancelled) {
      return Future<void>.error(const CancelledException());
    }
    final completer = Completer<void>();
    void Function()? remove;
    final timer = Timer(duration.isNegative ? Duration.zero : duration, () {
      remove?.call();
      if (!completer.isCompleted) completer.complete();
    });
    if (cancel != null) {
      remove = cancel.onCancel(() {
        timer.cancel();
        if (!completer.isCompleted) {
          completer.completeError(const CancelledException());
        }
      });
    }
    return completer.future;
  }
}

class _Sleeper {
  _Sleeper(this.deadline, this.order, this.completer);

  final DateTime deadline;
  final int order;
  final Completer<void> completer;
  void Function()? removeCancel;
}

/// Deterministic clock for tests. [sleep] waits until [advance] moves the clock past the deadline.
/// Sleepers are resumed in deadline order and the clock is set to each deadline as it fires, so
/// chained sleeps inside one [advance] window also fire.
class ManualTimeSource implements TimeSource {
  ManualTimeSource({DateTime? start})
      : _current = start?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(1800000000000, isUtc: true);

  /// Safety valve: the most sleepers one [advance] call will resume.
  static const int maxResumesPerAdvance = 20000;

  /// How many microtask turns a woken task gets before the clock moves on.
  static const int _turns = 60;

  DateTime _current;
  final List<_Sleeper> _sleepers = <_Sleeper>[];
  int _counter = 0;
  int _overruns = 0;

  /// Number of [advance] calls that hit [maxResumesPerAdvance].
  int get advanceOverruns => _overruns;

  /// Number of tasks waiting in [sleep].
  int get pendingSleepers => _sleepers.length;

  /// Earliest deadline of the waiting tasks, or null.
  DateTime? get nextDeadline => _earliest()?.deadline;

  /// Seconds until the earliest waiting task fires (zero if already due), or null.
  double? get timeUntilNextDeadline {
    final next = _earliest();
    if (next == null) return null;
    return max(0.0, next.deadline.timeIntervalSince(_current));
  }

  @override
  DateTime now() => _current;

  @override
  Future<void> sleep(Duration duration, {CancelToken? cancel}) async {
    cancel?.throwIfCancelled();
    if (duration <= Duration.zero) {
      await Future<void>.value();
      return;
    }
    _counter += 1;
    final sleeper =
        _Sleeper(_current.add(duration), _counter, Completer<void>());
    _sleepers.add(sleeper);
    if (cancel != null) {
      sleeper.removeCancel = cancel.onCancel(() {
        if (_sleepers.remove(sleeper) && !sleeper.completer.isCompleted) {
          sleeper.completer.completeError(const CancelledException());
        }
      });
    }
    await sleeper.completer.future;
  }

  /// Moves the clock forward by [by], resuming due sleepers one at a time in deadline order.
  Future<void> advance({required Duration by}) async {
    final target = _current.add(by);
    await settle();
    var resumed = 0;
    while (true) {
      final next = _earliest();
      if (next == null || next.deadline.isAfter(target)) break;
      if (resumed >= maxResumesPerAdvance) {
        _overruns += 1;
        break;
      }
      resumed += 1;
      _sleepers.remove(next);
      next.removeCancel?.call();
      if (next.deadline.isAfter(_current)) _current = next.deadline;
      if (!next.completer.isCompleted) next.completer.complete();
      await settle();
    }
    if (target.isAfter(_current)) _current = target;
    await settle();
  }

  /// Moves the clock to the earliest deadline, but by at most [cap] seconds (and at least 1 ms).
  /// Returns the seconds moved, or null (and does nothing) when nobody is waiting.
  Future<double?> advanceToNextDeadline({double cap = double.infinity}) async {
    final wait = timeUntilNextDeadline;
    if (wait == null) return null;
    final seconds = max(0.001, min(wait, cap));
    await advance(by: Duration(milliseconds: (seconds * 1000).ceil()));
    return seconds;
  }

  /// Lets every task that can run do so, without moving the clock.
  Future<void> settle() async {
    for (var i = 0; i < _turns; i++) {
      await Future<void>.value();
    }
  }

  _Sleeper? _earliest() {
    _Sleeper? best;
    for (final s in _sleepers) {
      final b = best;
      if (b == null ||
          s.deadline.isBefore(b.deadline) ||
          (s.deadline.isAtSameMomentAs(b.deadline) && s.order < b.order)) {
        best = s;
      }
    }
    return best;
  }
}

/// Discards everything. Default for tests and previews.
class NullLogSink implements LogSink {
  const NullLogSink();

  @override
  void log(LogEntry entry) {}
}

final Random _random = Random.secure();

/// A random version 4 UUID, upper case like Swift's `UUID().uuidString`.
String newUuid() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0F) | 0x40;
  bytes[8] = (bytes[8] & 0x3F) | 0x80;
  final hex = bytes.map(hexByte).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Two upper-case hex digits, e.g. 0x0C -> "0C".
String hexByte(int b) =>
    (b & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();

/// Swift TimeInterval (double seconds) to Duration.
Duration durationFromSeconds(double seconds) => seconds.isFinite
    ? Duration(microseconds: (seconds * 1000000).round())
    : Duration.zero;

extension DurationTimeInterval on Duration {
  /// The duration in seconds.
  double get timeInterval => inMicroseconds / 1000000;
}

extension DateTimeInterval on DateTime {
  /// `this + duration`.
  DateTime adding(Duration duration) => add(duration);

  /// `this + seconds`.
  DateTime addingTimeInterval(double seconds) =>
      add(durationFromSeconds(seconds));

  /// Seconds from [other] to this date (negative when this date is earlier).
  double timeIntervalSince(DateTime other) =>
      difference(other).inMicroseconds / 1000000;
}

/// JSON form written by the iPhone app: `{"standard":{"_0":"rpm"}}` or `{"custom":{"_0":"<uuid>"}}`.
Map<String, Object?> metricKeyToJson(MetricKey key) => switch (key) {
      StandardMetric(:final id) => <String, Object?>{
          'standard': <String, Object?>{'_0': id.name},
        },
      CustomMetric(:final uuid) => <String, Object?>{
          'custom': <String, Object?>{'_0': uuid},
        },
    };

/// Null when [json] is not a metric key.
MetricKey? metricKeyFromJson(Object? json) {
  if (json is! Map) return null;
  final standard = json['standard'];
  if (standard is Map) {
    final name = standard['_0'];
    for (final id in MetricID.values) {
      if (id.name == name) return StandardMetric(id);
    }
    return null;
  }
  final custom = json['custom'];
  if (custom is Map) {
    final uuid = custom['_0'];
    if (uuid is String && uuid.isNotEmpty) {
      return CustomMetric(uuid.toUpperCase());
    }
  }
  return null;
}
