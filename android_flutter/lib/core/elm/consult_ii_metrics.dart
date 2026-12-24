// Pure mapping from Consult II rows to dashboard samples (vehicle state reducer input).
// Swift: ELM327/ConsultIIMetrics.swift. Every Consult id with a numeric conversion maps to a dashboard key;
// unconfirmed ones carry "(unconfirmed)" in their name and are only polled when the user puts them on the layout.

import '../interfaces.dart';
import '../pid/supported_pids.dart';
import 'consult_ii_live.dart';

/// A dashboard metric that has no standard MetricID (shown as a custom key with a fixed UUID).
final class ConsultIIExtraMetric extends Value {
  final String id;
  final String name;
  final String unit;
  final NumRange range;
  final int decimals;

  const ConsultIIExtraMetric({
    required this.id,
    required this.name,
    required this.unit,
    required this.range,
    required this.decimals,
  });

  MetricKey get key => CustomMetric(id);

  /// Short label for the narrow sideways gauges, 10 characters at most. "?" = unconfirmed.
  String get compactLabel => ConsultIIMetrics.compactLabels[id] ?? name;

  @override
  List<Object?> get props => <Object?>[id, name, unit, range, decimals];
}

/// One entry of the Consult gauge picker list.
final class ConsultIISelectable extends Value {
  final int consultID;
  final MetricKey key;
  final String name;
  final String unit;
  final ConsultIIConfidence confidence;

  const ConsultIISelectable({
    required this.consultID,
    required this.key,
    required this.name,
    required this.unit,
    required this.confidence,
  });

  @override
  List<Object?> get props => <Object?>[consultID, key, name, unit, confidence];
}

abstract final class ConsultIIMetrics {
  static const String _uuidPrefix = 'C0A50117-0000-4000-8000-00000000';

  /// Fixed UUID per Consult id (prefix + id hex) so layouts and trips stay stable.
  static String uuid(int id) => _uuidPrefix + ConsultIIHex.id(id);

  static ConsultIIExtraMetric _make(int id, String name, String unit, double min, double max, int decimals) =>
      ConsultIIExtraMetric(id: uuid(id), name: name, unit: unit, range: NumRange(min, max), decimals: decimals);

  static final ConsultIIExtraMetric mafVoltage = _make(0x1204, 'MAF voltage', 'V', 0, 5, 2);
  static final ConsultIIExtraMetric stft2 = _make(0x1124, 'Short fuel trim B2', '%', -25, 25, 0);

  /// Extras keyed by Consult id, in picker order.
  static final Map<int, ConsultIIExtraMetric> extraByID = <int, ConsultIIExtraMetric>{
    0x1204: mafVoltage,
    0x1221: _make(0x1221, 'Lowest MAF voltage', 'V', 0, 5, 3),
    0x1222: _make(0x1222, 'Highest MAF voltage', 'V', 0, 5, 3),
    0x1124: stft2,
    0x1126: _make(0x1126, 'Long fuel trim B2', '%', -25, 25, 0),
    0x1147: _make(0x1147, 'Lowest STFT B1', '%', -50, 50, 0),
    0x1148: _make(0x1148, 'Highest STFT B1', '%', -50, 50, 0),
    0x1206: _make(0x1206, 'Injection pulse #1', 'ms', 0, 20, 2),
    0x1207: _make(0x1207, 'Injection pulse #2', 'ms', 0, 20, 2),
    0x1208: _make(0x1208, 'Base injection', 'ms', 0, 20, 2),
    0x121B: _make(0x121B, 'Base inj. high threshold', 'ms', 0, 20, 2),
    0x121C: _make(0x121C, 'Base inj. low threshold', 'ms', 0, 20, 2),
    0x120D: _make(0x120D, 'Accel pedal sensor 1', 'V', 0, 5, 3),
    0x120E: _make(0x120E, 'Accel pedal sensor 2', 'V', 0, 5, 3),
    0x120F: _make(0x120F, 'Throttle sensor 1', 'V', 0, 5, 3),
    0x1210: _make(0x1210, 'Throttle sensor 2', 'V', 0, 5, 3),
    0x110D: _make(0x110D, 'Idle RPM setpoint', 'rpm', 0, 2000, 0),
    0x1150: _make(0x1150, 'O2 heater duty', '%', 0, 300, 0),
    0x1118: _make(0x1118, 'O2 sensor 1 B1 (unconfirmed)', 'V', 0, 1.2, 2),
    0x1119: _make(0x1119, 'O2 sensor 1 B2 (unconfirmed)', 'V', 0, 1.2, 2),
    0x1108: _make(0x1108, 'Ignition timing raw (unconfirmed)', '', 0, 255, 0),
    0x1110: _make(0x1110, 'Idle corr./EVAP raw (unconfirmed)', '', 0, 255, 0),
  };

  static final List<ConsultIIExtraMetric> extras = List<ConsultIIExtraMetric>.unmodifiable(extraByID.values);

  /// Derived dashboard values (no Consult id of their own; the app computes them from MAF 0x1209 and speed
  /// 0x1102). Ids 0xF0xx never collide with real Consult ids. Offered in the picker after the extras.
  static final ConsultIIExtraMetric horsepower = _make(0xF001, 'HP (est.)', 'hp', 0, 300, 0);
  static final ConsultIIExtraMetric fuelEconomy = _make(0xF002, 'Fuel economy (approx.)', 'L/100 km', 0, 40, 1);
  static final ConsultIIExtraMetric instFuel = _make(0xF003, 'Inst. fuel cons. (approx.)', 'L/100 km', 0, 30, 1);
  static final ConsultIIExtraMetric fuelUsed = _make(0xF004, 'Fuel used (approx.)', 'L', 0, 100, 2);
  static final ConsultIIExtraMetric fuelRange = _make(0xF005, 'Fuel range (approx.)', 'km', 0, 800, 0);
  static final List<ConsultIIExtraMetric> derived = List<ConsultIIExtraMetric>.unmodifiable(
    <ConsultIIExtraMetric>[horsepower, fuelEconomy, instFuel, fuelUsed, fuelRange],
  );

  /// Derived keys that need the fuel model (injection pulse, airflow, speed, RPM).
  static final Set<MetricKey> fuelKeys = <MetricKey>{fuelEconomy.key, instFuel.key, fuelUsed.key, fuelRange.key};

  /// Android addition (not in the Swift app). The horsepower and fuel figures are tuned for the Patrol 4.8 and its
  /// Consult II readings, so they count as valid only when those readings are the source, or in demo mode. With
  /// plain OBD-II answers the caller must show "--" for every `derived` key.
  static bool estimatesValid({required bool isDemo, required bool consultRunning}) => isDemo || consultRunning;

  /// True for the Patrol-only estimates that `estimatesValid` covers.
  static bool isEstimate(MetricKey key) => derived.any((ConsultIIExtraMetric x) => x.key == key);

  static final Map<String, String> compactLabels = <int, String>{
    0x1204: 'MAF volts',
    0x1221: 'MAF low',
    0x1222: 'MAF high',
    0x1124: 'STFT B2',
    0x1126: 'LTFT B2',
    0x1147: 'STFT low',
    0x1148: 'STFT high',
    0x1206: 'Inj. #1',
    0x1207: 'Inj. #2',
    0x1208: 'Base inj.',
    0x121B: 'Base high',
    0x121C: 'Base low',
    0x120D: 'Pedal 1',
    0x120E: 'Pedal 2',
    0x120F: 'TPS 1',
    0x1210: 'TPS 2',
    0x110D: 'Idle set',
    0x1150: 'O2 heater',
    0x1118: 'O2 B1?',
    0x1119: 'O2 B2?',
    0x1108: 'Ign. raw?',
    0x1110: 'Idle raw?',
    0xF001: 'HP est.',
    0xF002: 'Economy',
    0xF003: 'Inst. fuel',
    0xF004: 'Fuel used',
    0xF005: 'Range',
  }.map((int id, String label) => MapEntry<String, String>(uuid(id), label));

  /// Consult ids a derived key needs polled while it is on the layout.
  static List<int> dependencies(MetricKey key) {
    if (key == horsepower.key) return const <int>[0x1209];
    if (fuelKeys.contains(key)) return const <int>[0x1209, 0x1206, 0x1102, 0x1201];
    return const <int>[];
  }

  static ConsultIIExtraMetric? extra(String id) {
    final String wanted = id.toUpperCase();
    for (final ConsultIIExtraMetric x in extras) {
      if (x.id == wanted) return x;
    }
    for (final ConsultIIExtraMetric x in derived) {
      if (x.id == wanted) return x;
    }
    return null;
  }

  /// True for any key built from a Consult id UUID, including ids no longer offered (e.g. the removed
  /// "Injection B1" 0x1209 extra that older layouts may still hold).
  static bool isConsultKey(MetricKey key) => key is CustomMetric && key.uuid.toUpperCase().startsWith(_uuidPrefix);

  /// Consult id -> dashboard key (standard metrics first, then extras).
  static final Map<int, MetricKey> keyByID = <int, MetricKey>{
    0x1201: const StandardMetric(MetricID.rpm),
    0x1101: const StandardMetric(MetricID.coolant),
    0x1103: const StandardMetric(MetricID.voltage),
    0x1102: const StandardMetric(MetricID.speed),
    0x1123: const StandardMetric(MetricID.stft1),
    0x1125: const StandardMetric(MetricID.ltft1),
    0x1209: const StandardMetric(MetricID.maf),
    for (final MapEntry<int, ConsultIIExtraMetric> e in extraByID.entries) e.key: e.value.key,
  };

  /// Reverse of `keyByID`.
  static int? consultID(MetricKey key) {
    for (final MapEntry<int, MetricKey> e in keyByID.entries) {
      if (e.value == key) return e.key;
    }
    return null;
  }

  /// The fixed top gauge (RPM + speed): polled every cycle by the main session.
  static const List<int> fastIDs = <int>[0x1201, 0x1102];

  /// Ids the alert rules need when present (coolant, battery).
  static const List<int> alertIDs = <int>[0x1101, 0x1103];

  /// Poll lists for the main session: only what is shown or needed. `fast` = RPM + speed (every cycle);
  /// `slow` = the layout ids in order (deduped), then the ids of `alertKeys` (alert rule metrics), polled
  /// round-robin one per cycle. Unmapped keys are skipped.
  static ({List<int> fast, List<int> slow}) pollPlan({
    required List<MetricKey> layoutKeys,
    List<MetricKey> alertKeys = const <MetricKey>[],
  }) {
    // Injection pulse (1206) joins the fast list only while a fuel tile/card/graph is on the layout.
    final List<int> fast = <int>[...fastIDs, if (layoutKeys.any(fuelKeys.contains)) 0x1206];
    final List<int> slow = <int>[];
    for (final MetricKey key in <MetricKey>[...layoutKeys, ...alertKeys]) {
      final int? own = consultID(key);
      final List<int> ids = own == null ? dependencies(key) : <int>[own];
      for (final int id in ids) {
        if (!fast.contains(id) && !slow.contains(id)) slow.add(id);
      }
    }
    return (fast: fast, slow: slow);
  }

  /// Standard metrics the Consult main session provides (mode 01 codes, used for the gauge picker).
  static SupportedPIDs get supported {
    final SupportedPIDs s = SupportedPIDs();
    for (final int code in const <int>[0x0C, 0x05, 0x42, 0x0D, 0x06, 0x07, 0x10]) {
      s.insert(code);
    }
    return s;
  }

  static const List<(int, String, String)> _standard = <(int, String, String)>[
    (0x1201, 'Engine speed', 'rpm'),
    (0x1102, 'Vehicle speed', 'km/h'),
    (0x1101, 'Coolant temp', 'C'),
    (0x1103, 'Battery voltage', 'V'),
    (0x1209, 'MAF air flow', 'g/s'),
    (0x1123, 'Short fuel trim B1', '%'),
    (0x1125, 'Long fuel trim B1', '%'),
  ];

  /// Every value a Consult layout can show, in picker order: standard metrics, then extras.
  /// Unconfirmed values carry "(unconfirmed)" in `name`.
  static List<ConsultIISelectable> get selectable {
    final List<ConsultIISelectable> out = <ConsultIISelectable>[];
    for (final (int id, String name, String unit) in _standard) {
      final MetricKey? key = keyByID[id];
      if (key == null) continue;
      out.add(ConsultIISelectable(
        consultID: id,
        key: key,
        name: name,
        unit: unit,
        confidence: ConsultIICandidates.candidate(id).confidence,
      ));
    }
    for (final MapEntry<int, ConsultIIExtraMetric> e in extraByID.entries) {
      out.add(ConsultIISelectable(
        consultID: e.key,
        key: e.value.key,
        name: e.value.name,
        unit: e.value.unit,
        confidence: ConsultIICandidates.candidate(e.key).confidence,
      ));
    }
    return out;
  }

  /// Every key the Consult main session can fill (standard + extras).
  static List<MetricKey> get providedKeys => <MetricKey>[
        ...selectable.map((ConsultIISelectable s) => s.key),
        ...derived.map((ConsultIIExtraMetric x) => x.key),
      ];

  /// The dashboard key for `id`, or null when the id has no numeric mapping.
  static MetricKey? key(int id) => keyByID[id];

  /// New samples since the last call. A row yields a sample only when its status is "ok", it has a value,
  /// its id is mapped, and its `lastUpdate` differs from `lastSeen[id]` (which is updated).
  static List<Sample> samples(List<ConsultIIRow> rows, {required Map<int, DateTime> lastSeen}) {
    final List<Sample> out = <Sample>[];
    for (final ConsultIIRow row in rows) {
      final double? value = row.candidateValue;
      final DateTime? date = row.lastUpdate;
      final MetricKey? metric = keyByID[row.id];
      if (row.status != 'ok' || value == null || date == null || metric == null) continue;
      if (lastSeen[row.id] == date) continue;
      lastSeen[row.id] = date;
      out.add(Sample(metric, value, date));
    }
    return out;
  }

  /// Session state for the reducer / status UI. A failure maps to idle (the reason is logged by the caller).
  static SessionState sessionState(ConsultIIState state) => switch (state) {
        ConsultIdle() || ConsultFailed() => const SessionIdle(),
        ConsultConnecting() => const SessionConnecting(),
        ConsultRunning() => const SessionPolling(),
      };

  static const String protocolDescription = 'Nissan Consult II (KWP2000, ISO 14230)';
}
