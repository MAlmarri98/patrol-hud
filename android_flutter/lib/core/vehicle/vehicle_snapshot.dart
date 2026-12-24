// Port of VehicleSnapshot.swift. VehicleSnapshot and Reading live in
// interfaces.dart. A value that is too old is never shown, it becomes null.
import '../interfaces.dart';
import '../pid/core_types.dart';
import '../pid/metric_spec.dart';
import 'boost_calculator.dart';

class _Entry {
  const _Entry.value(double this.value, DateTime this.date)
      : unsupported = false;
  const _Entry.invalidated(DateTime this.date)
      : value = null,
        unsupported = false;
  const _Entry.notSupported()
      : value = null,
        date = null,
        unsupported = true;

  final double? value;
  final DateTime? date;
  final bool unsupported;
}

class VehicleStateReducer {
  VehicleStateReducer({
    this.staleAfter = const <PollClass, Duration>{
      PollClass.fast: Duration(seconds: 2),
      PollClass.medium: Duration(seconds: 3),
      PollClass.slow: Duration(seconds: 10),
      PollClass.verySlow: Duration(seconds: 15),
    },
  });

  static const double runningRPM = 300;
  static const Duration fallbackStaleAfter = Duration(seconds: 10);

  static const MetricKey _rpm = StandardMetric(MetricID.rpm);
  static const MetricKey _coolant = StandardMetric(MetricID.coolant);
  static const MetricKey _boost = StandardMetric(MetricID.boost);
  static const MetricKey _baro = StandardMetric(MetricID.baro);

  final Map<PollClass, Duration> staleAfter;

  /// True while the data comes from the simulator.
  bool isDemo = false;

  /// True while a slow link is polling: the last value stays shown until the
  /// link leaves polling, so cards do not flicker.
  bool holdsLastValue = false;

  /// Overrides the limit of the coolant only.
  Duration? coolantStaleAfter;

  final Map<MetricKey, _Entry> _entries = <MetricKey, _Entry>{};
  Map<MetricKey, PollClass> _customClasses = <MetricKey, PollClass>{};
  SessionState _state = const SessionIdle();
  double? _lastBaroKPa;

  SessionState get sessionState => _state;

  void update({required List<CustomPID> customPIDs}) {
    _customClasses = <MetricKey, PollClass>{
      for (final CustomPID pid in customPIDs)
        CustomMetric(pid.id): pid.pollClass,
    };
  }

  void apply(SessionEvent event) {
    switch (event) {
      case SampleEvent(:final sample):
        if (!sample.value.isFinite) return;
        _entries[sample.key] = _Entry.value(sample.value, sample.date);
        if (sample.key == _baro) _lastBaroKPa = sample.value;
      case UnsupportedEvent(:final key):
        _entries[key] = const _Entry.notSupported();
      case StateEvent(:final state):
        _applyState(state);
      case DiagnosticsEvent():
      case ProtocolLearnedEvent():
      case LogEvent():
        break;
    }
  }

  void _applyState(SessionState state) {
    _state = state;
    if (state is! SessionPolling) {
      for (final MetricKey key in _entries.keys.toList()) {
        final DateTime? date = _entries[key]?.date;
        if (date != null) _entries[key] = _Entry.invalidated(date);
      }
    }
    if (state is SessionDiscovering) {
      _entries.removeWhere((MetricKey _, _Entry e) => e.unsupported);
    }
  }

  VehicleSnapshot snapshot({
    required DateTime now,
    required List<ActiveAlert> alerts,
  }) {
    final Map<MetricKey, Reading> readings = <MetricKey, Reading>{};
    for (final MapEntry<MetricKey, _Entry> item in _entries.entries) {
      final Reading? reading = _reading(item.key, item.value, now);
      if (reading != null) readings[item.key] = reading;
    }
    var maxAlert = AlertLevel.none;
    for (final ActiveAlert a in alerts) {
      if (a.level.index > maxAlert.index) maxAlert = a.level;
    }
    return VehicleSnapshot(
      readings: readings,
      engine: engineStatus(readings[_rpm] ?? Reading.missing),
      connection: connectionStatus,
      alerts: alerts,
      maxAlert: maxAlert,
      updated: now,
    );
  }

  Reading? _reading(MetricKey key, _Entry entry, DateTime now) {
    if (entry.unsupported) {
      return const Reading(status: ReadingStatus.unsupported);
    }
    final double? raw = entry.value;
    final DateTime? date = entry.date;
    if (date == null) return null;
    if (raw == null) return Reading(date: date, status: ReadingStatus.stale);
    var value = raw;
    if (key == _boost) {
      final double? bar =
          BoostCalculator.boostBar(mapKPa: raw, baroKPa: _lastBaroKPa);
      if (bar == null) return null;
      value = bar;
    }
    final bool fresh = _state is SessionPolling &&
        (holdsLastValue ||
            now.timeIntervalSince(date) < _limit(key).timeInterval);
    return fresh
        ? Reading(value: value, date: date, status: ReadingStatus.fresh)
        : Reading(date: date, status: ReadingStatus.stale);
  }

  Duration _limit(MetricKey key) {
    final Duration? coolant = coolantStaleAfter;
    if (key == _coolant && coolant != null) return coolant;
    return staleAfter[pollClass(key)] ?? fallbackStaleAfter;
  }

  PollClass pollClass(MetricKey key) => switch (key) {
        StandardMetric(:final id) => StandardPIDs.spec(id).pollClass,
        CustomMetric() => _customClasses[key] ?? PollClass.slow,
      };

  ConnectionStatus get connectionStatus => switch (_state) {
        SessionIdle() || SessionUnavailable() => ConnectionStatus.disconnected,
        SessionConnecting() ||
        SessionInitializing() ||
        SessionNegotiating() ||
        SessionDiscovering() ||
        SessionReconnecting() =>
          ConnectionStatus.connecting,
        SessionWaitingForECU() => ConnectionStatus.connected,
        SessionPolling() =>
          isDemo ? ConnectionStatus.demo : ConnectionStatus.polling,
      };

  static EngineStatus engineStatus(Reading rpm) {
    final double? value = rpm.value;
    if (rpm.status != ReadingStatus.fresh || value == null || !value.isFinite) {
      return EngineStatus.unknown;
    }
    return value >= runningRPM ? EngineStatus.running : EngineStatus.off;
  }
}

/// JSON for VehicleSnapshot.
abstract final class VehicleSnapshotCodec {
  static Map<String, Object?> toJson(VehicleSnapshot s) => <String, Object?>{
        'readings': <Object?>[
          for (final MapEntry<MetricKey, Reading> e in s.readings.entries)
            <String, Object?>{
              'key': metricKeyToJson(e.key),
              'value': e.value.value,
              'date': e.value.date?.microsecondsSinceEpoch,
              'status': e.value.status.name,
            },
        ],
        'engine': s.engine.name,
        'connection': s.connection.name,
        'alerts': <Object?>[
          for (final ActiveAlert a in s.alerts)
            <String, Object?>{
              'id': a.id,
              'metric': metricKeyToJson(a.metric),
              'level': a.level.name,
              'value': a.value,
              'since': a.since.microsecondsSinceEpoch,
            },
        ],
        'maxAlert': s.maxAlert.name,
        'updated': s.updated.microsecondsSinceEpoch,
      };

  /// Null when the JSON is not a snapshot.
  static VehicleSnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    final DateTime? updated = _date(json['updated']);
    final EngineStatus? engine = _named(EngineStatus.values, json['engine']);
    final ConnectionStatus? connection =
        _named(ConnectionStatus.values, json['connection']);
    final AlertLevel? maxAlert = _named(AlertLevel.values, json['maxAlert']);
    final Object? rawReadings = json['readings'];
    final Object? rawAlerts = json['alerts'];
    if (updated == null ||
        engine == null ||
        connection == null ||
        maxAlert == null ||
        rawReadings is! List ||
        rawAlerts is! List) {
      return null;
    }
    final Map<MetricKey, Reading> readings = <MetricKey, Reading>{};
    for (final Object? item in rawReadings) {
      if (item is! Map) return null;
      final MetricKey? key = metricKeyFromJson(item['key']);
      final ReadingStatus? status =
          _named(ReadingStatus.values, item['status']);
      if (key == null || status == null) return null;
      readings[key] = Reading(
        value: _double(item['value']),
        date: _date(item['date']),
        status: status,
      );
    }
    final List<ActiveAlert> alerts = <ActiveAlert>[];
    for (final Object? item in rawAlerts) {
      if (item is! Map) return null;
      final Object? id = item['id'];
      final MetricKey? metric = metricKeyFromJson(item['metric']);
      final AlertLevel? level = _named(AlertLevel.values, item['level']);
      final double? value = _double(item['value']);
      final DateTime? since = _date(item['since']);
      if (id is! String ||
          metric == null ||
          level == null ||
          value == null ||
          since == null) {
        return null;
      }
      alerts.add(ActiveAlert(
        id: id,
        metric: metric,
        level: level,
        value: value,
        since: since,
      ));
    }
    return VehicleSnapshot(
      readings: readings,
      engine: engine,
      connection: connection,
      alerts: alerts,
      maxAlert: maxAlert,
      updated: updated,
    );
  }

  static T? _named<T extends Enum>(List<T> values, Object? name) {
    for (final T v in values) {
      if (v.name == name) return v;
    }
    return null;
  }

  static double? _double(Object? v) => v is num ? v.toDouble() : null;

  static DateTime? _date(Object? v) => v is int
      ? DateTime.fromMicrosecondsSinceEpoch(v, isUtc: true)
      : null;
}
