// sample_rate_meter.dart. Readings per second over a sliding window (Swift: SampleRateMeter.swift).

import 'dart:math' as math;

import '../interfaces.dart';
import '../pid/core_types.dart';

class SampleRateMeter {
  /// Seconds.
  static const double window = 5;

  final Map<MetricKey, List<DateTime>> _dates = <MetricKey, List<DateTime>>{};
  final List<DateTime> _all = <DateTime>[];
  DateTime? _firstRecord;

  void record(MetricKey key, {required DateTime at}) {
    _firstRecord ??= at;
    final cutoff = at.addingTimeInterval(-window);
    final dates = _dates.putIfAbsent(key, () => <DateTime>[]);
    dates.add(at);
    dates.removeWhere((d) => !d.isAfter(cutoff));
    _all.add(at);
    _all.removeWhere((d) => !d.isAfter(cutoff));
  }

  /// Readings per second over the last 5 s; null key = all together. Until 5 s of history exist the
  /// elapsed time (at least 1 s) is used, so the figure is not understated.
  double rate(MetricKey? key, {required DateTime now}) {
    final first = _firstRecord;
    if (first == null) return 0;
    final dates = key == null ? _all : (_dates[key] ?? const <DateTime>[]);
    final cutoff = now.addingTimeInterval(-window);
    final count = dates.where((d) => d.isAfter(cutoff) && !d.isAfter(now)).length;
    if (count == 0) return 0;
    final span = math.min(window, math.max(now.timeIntervalSince(first), 1.0));
    return count / span;
  }
}
