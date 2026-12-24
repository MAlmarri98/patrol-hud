// Port of Throttles.swift.
import '../interfaces.dart';
import '../pid/core_types.dart';

/// Decides whether a snapshot is different enough to be published.
class ChangeThrottle {
  ChangeThrottle({
    required this.minInterval,
    required this.heartbeat,
    required Map<MetricKey, double> deltas,
  }) : deltas = Map<MetricKey, double>.unmodifiable(deltas);

  final Duration minInterval;
  final Duration heartbeat;
  final Map<MetricKey, double> deltas;

  VehicleSnapshot? _last;
  DateTime? _lastAt;

  bool shouldPublish(VehicleSnapshot snapshot, {required DateTime now}) {
    final VehicleSnapshot? last = _last;
    final DateTime? lastAt = _lastAt;
    if (last == null || lastAt == null) return _publish(snapshot, now);
    if (_structureChanged(last, snapshot)) return _publish(snapshot, now);
    final double elapsed = now.timeIntervalSince(lastAt);
    if (elapsed < minInterval.timeInterval) return false;
    if (elapsed >= heartbeat.timeInterval) return _publish(snapshot, now);
    for (final MapEntry<MetricKey, double> e in deltas.entries) {
      final Reading a = last.reading(e.key);
      final Reading b = snapshot.reading(e.key);
      final bool aFresh =
          a.status == ReadingStatus.fresh && a.value != null;
      final bool bFresh =
          b.status == ReadingStatus.fresh && b.value != null;
      if (aFresh != bFresh) return _publish(snapshot, now);
      final double? av = a.value;
      final double? bv = b.value;
      if (aFresh && av != null && bv != null && (bv - av).abs() >= e.value) {
        return _publish(snapshot, now);
      }
    }
    return false;
  }

  void reset() {
    _last = null;
    _lastAt = null;
  }

  bool _publish(VehicleSnapshot snapshot, DateTime now) {
    _last = snapshot;
    _lastAt = now;
    return true;
  }

  static bool _structureChanged(VehicleSnapshot a, VehicleSnapshot b) =>
      a.connection != b.connection ||
      a.engine != b.engine ||
      a.maxAlert != b.maxAlert ||
      !deepEquals(_alertKeys(a), _alertKeys(b));

  static List<String> _alertKeys(VehicleSnapshot s) => s.alerts
      .map((ActiveAlert a) => '${a.id}:${a.level.name}')
      .toList()
    ..sort();
}

/// Lets something through at most once per interval.
class RefreshGate {
  RefreshGate({required this.minInterval});

  final Duration minInterval;
  DateTime? _last;

  bool allow({required DateTime now}) {
    final DateTime? last = _last;
    if (last == null) {
      _last = now;
      return true;
    }
    final double elapsed = now.timeIntervalSince(last);
    if (elapsed < 0) {
      _last = now;
      return false;
    }
    if (elapsed < minInterval.timeInterval) return false;
    _last = now;
    return true;
  }
}
