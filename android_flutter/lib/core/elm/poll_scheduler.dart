// poll_scheduler.dart. Deadline-based, deterministic polling order (Swift: ELM327/PollScheduler.swift).

import '../interfaces.dart';
import '../pid/core_types.dart';

class PollItem extends Value {
  const PollItem({
    required this.key,
    required this.command,
    this.header,
    required this.pollClass,
  });

  final MetricKey key;
  final String command;
  final String? header;
  final PollClass pollClass;

  @override
  List<Object?> get props => [key, command, header, pollClass];
}

/// Intervals: fast = every free slot, medium 0.5 s, slow 3 s, verySlow 5 s.
/// Rule: a fast item gets at least every other slot; otherwise the most overdue slower item.
class PollScheduler {
  /// Only supported and enabled items.
  PollScheduler({required List<PollItem> items}) : _items = List<PollItem>.of(items);

  final List<PollItem> _items;
  final Map<MetricKey, DateTime> _last = <MetricKey, DateTime>{};
  bool _lastWasFast = false;

  /// Poll this value in every slot (acceleration test), except one coolant read every
  /// [focusCoolantInterval] so the overheat alert keeps working. Ignored when it is not an item.
  MetricKey? focus;

  /// Seconds between coolant reads while a test is on (OBD-II and Consult II).
  static const double focusCoolantInterval = 5;

  bool get isEmpty => _items.isEmpty;

  /// Seconds.
  static double interval(PollClass pollClass) => switch (pollClass) {
        PollClass.fast => 0,
        PollClass.medium => 0.5,
        PollClass.slow => 3,
        PollClass.verySlow => 5,
      };

  static bool focusCoolantDue({required DateTime? last, required DateTime now}) {
    if (last == null) return true;
    return now.timeIntervalSince(last) >= focusCoolantInterval;
  }

  void remove(MetricKey key) {
    _items.removeWhere((item) => item.key == key);
    _last.remove(key);
  }

  /// null only when there are no items.
  PollItem? next({required DateTime now}) {
    if (_items.isEmpty) return null;
    final wanted = focus;
    if (wanted != null) {
      final item = _find(wanted);
      if (item != null) {
        final coolant = _find(const StandardMetric(MetricID.coolant));
        if (coolant != null && focusCoolantDue(last: _last[coolant.key], now: now)) {
          return coolant;
        }
        return item;
      }
    }
    final fast = _items.where((i) => i.pollClass == PollClass.fast).toList();
    final slower = _items.where((i) => i.pollClass != PollClass.fast).toList();

    if (fast.isNotEmpty && (!_lastWasFast || slower.isEmpty)) return _oldest(fast);
    final due = _mostOverdue(slower, now: now, onlyDue: true);
    if (due != null) return due;
    if (fast.isNotEmpty) return _oldest(fast);
    return _mostOverdue(slower, now: now, onlyDue: false);
  }

  void didComplete(PollItem item, {required DateTime at}) {
    _last[item.key] = at;
    _lastWasFast = item.pollClass == PollClass.fast;
  }

  PollItem? _find(MetricKey key) {
    for (final item in _items) {
      if (item.key == key) return item;
    }
    return null;
  }

  /// Never read first, then the oldest; the list order breaks ties.
  PollItem? _oldest(List<PollItem> candidates) {
    PollItem? best;
    DateTime? bestDate;
    for (final item in candidates) {
      final date = _last[item.key];
      if (date == null) return item;
      if (bestDate == null || date.isBefore(bestDate)) {
        best = item;
        bestDate = date;
      }
    }
    return best;
  }

  PollItem? _mostOverdue(
    List<PollItem> candidates, {
    required DateTime now,
    required bool onlyDue,
  }) {
    PollItem? best;
    var bestScore = double.negativeInfinity;
    for (final item in candidates) {
      final date = _last[item.key];
      final score = date == null
          ? double.infinity
          : now.timeIntervalSince(date) / interval(item.pollClass);
      if (onlyDue && score < 1) continue;
      if (best == null || score > bestScore) {
        best = item;
        bestScore = score;
      }
    }
    return best;
  }
}
