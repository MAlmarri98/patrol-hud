// history_buffer.dart. Port of HistoryBuffer.swift. In-memory history for the graphs of the second dashboard
// page. Only real values, never interpolated.

import 'dart:math' as math;

import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';

/// The last 15 minutes of one value, at most 2400 points.
class HistoryBuffer {
  HistoryBuffer();

  /// Seconds.
  static const double maxAge = 15 * 60;
  static const int maxPoints = 2400;

  /// Seconds. Values closer than this to the last kept one are dropped.
  static const double minSpacing = 0.4;

  final List<HistoryPoint> _items = <HistoryPoint>[];
  bool _gapPending = false;

  int get count => _items.length;

  /// [maxGap] in seconds: a longer pause starts a new segment.
  void add(double value, {required DateTime at, required double maxGap}) {
    if (!value.isFinite) return;
    int segment = 0;
    if (_items.isNotEmpty) {
      final HistoryPoint last = _items.last;
      final double step = at.timeIntervalSince(last.date);
      if (step < minSpacing - 0.001) return;
      segment = last.segment + (_gapPending || step > maxGap ? 1 : 0);
    }
    _gapPending = false;
    _items.add(HistoryPoint(at, value, segment));
    final DateTime oldest = at.addingTimeInterval(-maxAge);
    int drop = math.max(0, _items.length - maxPoints);
    while (drop < _items.length && _items[drop].date.isBefore(oldest)) {
      drop += 1;
    }
    if (drop > 0) _items.removeRange(0, drop);
  }

  /// The next value starts a new segment.
  void markGap() => _gapPending = true;

  List<HistoryPoint> points({required DateTime since}) {
    int low = 0;
    int high = _items.length;
    while (low < high) {
      final int mid = (low + high) ~/ 2;
      if (_items[mid].date.isBefore(since)) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return _items.sublist(low);
  }
}

/// One buffer per tracked source.
class HistoryStore {
  HistoryStore();

  Set<WidgetSource> _tracked = <WidgetSource>{};
  final Map<WidgetSource, HistoryBuffer> _buffers = <WidgetSource, HistoryBuffer>{};

  /// Sets which sources are recorded. History of the others is kept (so Undo works) until [prune].
  void track(Set<WidgetSource> sources) {
    for (final WidgetSource source in _tracked.difference(sources)) {
      _buffers[source]?.markGap();
    }
    _tracked = Set<WidgetSource>.of(sources);
  }

  void prune({required Set<WidgetSource> keeping}) =>
      _buffers.removeWhere((WidgetSource source, HistoryBuffer _) => !keeping.contains(source));

  bool isTracked(WidgetSource source) => _tracked.contains(source);

  void markGap(WidgetSource source) => _buffers[source]?.markGap();

  void markGapAll() {
    for (final HistoryBuffer buffer in _buffers.values) {
      buffer.markGap();
    }
  }

  void add(WidgetSource source, double value, {required DateTime at}) {
    if (!_tracked.contains(source)) return;
    _buffers.putIfAbsent(source, HistoryBuffer.new).add(value, at: at, maxGap: maxGap(source));
  }

  List<HistoryPoint> points(WidgetSource source, {required DateTime since}) =>
      _buffers[source]?.points(since: since) ?? const <HistoryPoint>[];

  /// Seconds. Polled vehicle values 30 (background reads come up to 24 s apart); values the app computes 5.
  static double maxGap(WidgetSource source) => isPolled(source) ? 30 : 5;

  /// True for values that arrive as vehicle samples, false for derived, trip and phone values.
  static bool isPolled(WidgetSource source) =>
      source is MetricSource &&
      !ConsultIIMetrics.derived.any((ConsultIIExtraMetric metric) => metric.key == source.key);
}
