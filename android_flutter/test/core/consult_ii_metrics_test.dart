// Port of ConsultIIMetricsTests.swift: confirmed Consult II formulas (client numbers, engine idling)
// and the pure mapping that feeds the dashboard reducer in Consult mode.
import 'package:app/core/elm/consult_ii_live.dart';
import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/pid/supported_pids.dart';
import 'package:app/core/vehicle/alerts.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:app/core/vehicle/vehicle_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

const MetricKey rpm = StandardMetric(MetricID.rpm);
const MetricKey speed = StandardMetric(MetricID.speed);
const MetricKey coolant = StandardMetric(MetricID.coolant);
const MetricKey voltage = StandardMetric(MetricID.voltage);
const MetricKey maf = StandardMetric(MetricID.maf);
const MetricKey load = StandardMetric(MetricID.load);
const MetricKey stft1 = StandardMetric(MetricID.stft1);
const MetricKey ltft1 = StandardMetric(MetricID.ltft1);
const List<ActiveAlert> noAlerts = <ActiveAlert>[];

final DateTime t0 = DateTime.fromMillisecondsSinceEpoch(1000000, isUtc: true);

double? v(int id, int raw) => ConsultIICandidates.candidate(id).value(raw);
Matcher near(double want) => closeTo(want, 1e-9);
MetricKey key(int id) => ConsultIIMetrics.key(id) ?? load;
ConsultIIConfidence level(int id) => ConsultIICandidates.candidate(id).confidence;

void main() {
  test('confirmedFormulasMatchClientNumbers', () {
    expect(v(0x1201, 69), near(862.5)); // RPM x12.5
    expect(v(0x1101, 129), near(79)); // coolant raw - 50
    expect(v(0x1103, 175), near(14.0)); // battery x0.08
    expect(v(0x1204, 330), near(1.65)); // MAF V x0.005
    expect(v(0x1123, 95), near(-5)); // STFT B1 raw - 100
    expect(v(0x1124, 95), near(-5)); // STFT B2 raw - 100
    expect(v(0x1209, 868), near(8.68)); // MAF g/s x0.01 (not injection)
    expect(v(0x1102, 0), near(0)); // speed raw x2
    expect(v(0x1102, 30), near(60));
    expect(v(0x1102, 72), near(144));
  });

  test('clientPairsBatch2', () {
    const List<(int, int, double)> pairs = <(int, int, double)>[
      (0x1206, 342, 3.42),
      (0x1207, 343, 3.43),
      (0x1208, 12629, 12629.0 / 2048.0),
      (0x121B, 9175, 9175.0 / 2048.0),
      (0x121C, 11346, 11346.0 / 2048.0),
      (0x1209, 868, 8.68),
      (0x120D, 101, 0.505),
      (0x120E, 102, 0.51),
      (0x120F, 138, 0.69),
      (0x1210, 123, 0.615),
      (0x1221, 276, 1.38),
      (0x1222, 294, 1.47),
      (0x1125, 93, -7.0),
      (0x1126, 94, -6.0),
      (0x1147, 75, -25.0),
      (0x1148, 125, 25.0),
      (0x1150, 11, 110.0),
      (0x110D, 66, 825.0),
    ];
    for (final (int id, int raw, double want) in pairs) {
      expect(v(id, raw), near(want), reason: '${id.toRadixString(16)} raw $raw');
      expect(level(id), ConsultIIConfidence.confirmed, reason: id.toRadixString(16));
    }
    // Client display rounding (2 dp).
    expect(v(0x1208, 12629), closeTo(6.17, 0.005));
    expect(v(0x121B, 9175), closeTo(4.48, 0.005));
    expect(v(0x121C, 11346), closeTo(5.54, 0.005));
  });

  test('mafIsStandardMAFNotInjection', () {
    expect(ConsultIIMetrics.key(0x1209), maf);
    expect(ConsultIIMetrics.consultID(maf), 0x1209);
    expect(ConsultIICandidates.candidate(0x1209).unit, 'g/s');
    expect(
      ConsultIIMetrics.extras.any((ConsultIIExtraMetric x) => x.name.toLowerCase().contains('injection b1')),
      isFalse,
    );
    expect(
      ConsultIIMetrics.extras.any((ConsultIIExtraMetric x) => x.id == 'C0A50117-0000-4000-8000-000000001209'),
      isFalse,
    );
    expect(ConsultIIMetrics.supported.supports(0x10), isTrue);
  });

  test('selectableListing', () {
    final List<ConsultIISelectable> list = ConsultIIMetrics.selectable;
    final List<MetricKey> keys = <MetricKey>[for (final ConsultIISelectable s in list) s.key];
    expect(keys.toSet().length, keys.length);
    for (final MetricKey k in <MetricKey>[rpm, speed, coolant, voltage, maf, stft1, ltft1]) {
      expect(keys, contains(k));
    }
    for (final ConsultIIExtraMetric x in ConsultIIMetrics.extras) {
      expect(keys, contains(x.key), reason: x.name);
    }
    final Set<int> ids = <int>{for (final ConsultIISelectable s in list) s.consultID};
    for (final int id in <int>[
      0x1204, 0x1221, 0x1222, 0x1124, 0x1126, 0x1147, 0x1148, 0x1206, 0x1207, 0x1208, 0x121B, //
      0x121C, 0x120D, 0x120E, 0x120F, 0x1210, 0x110D, 0x1150, 0x1118, 0x1119, 0x1108, 0x1110,
    ]) {
      expect(ids, contains(id), reason: id.toRadixString(16));
    }
    // No raw-only ids (bit flags, static, unknown) are selectable.
    for (final int id in <int>[0x1302, 0x1300, 0x1100, 0x1106, 0x112D, 0x112E]) {
      expect(ids.contains(id), isFalse, reason: id.toRadixString(16));
    }
    // Every selectable id has a numeric conversion and maps back.
    for (final ConsultIISelectable s in list) {
      expect(v(s.consultID, 100), isNotNull, reason: s.name);
      expect(ConsultIIMetrics.key(s.consultID), s.key);
      expect(ConsultIIMetrics.consultID(s.key), s.consultID);
    }
    expect(ConsultIIMetrics.providedKeys, <MetricKey>[
      ...keys,
      for (final ConsultIIExtraMetric x in ConsultIIMetrics.derived) x.key,
    ]);
  });

  test('unconfirmedLabelling', () {
    final Set<int> unconfirmed = <int>{};
    for (final ConsultIISelectable s in ConsultIIMetrics.selectable) {
      final bool isUnconfirmed = s.confidence == ConsultIIConfidence.unconfirmed;
      expect(s.name.contains('(unconfirmed)'), isUnconfirmed, reason: s.name);
      if (isUnconfirmed) unconfirmed.add(s.consultID);
    }
    expect(unconfirmed, <int>{0x1118, 0x1119, 0x1108, 0x1110});
  });

  test('pollPlanOnlyShownValues', () {
    // Nothing selected, no alerts: only the fixed RPM / speed gauge.
    final none = ConsultIIMetrics.pollPlan(layoutKeys: const <MetricKey>[]);
    expect(none.fast, <int>[0x1201, 0x1102]);
    expect(none.slow, isEmpty);
    // Selected values in layout order; duplicates, rpm/speed and unmapped keys skipped; no cap.
    final List<MetricKey> layout = <MetricKey>[
      key(0x1206), key(0x1207), key(0x1208), key(0x120D), key(0x1150), key(0x1118), //
      rpm, load, key(0x1206), key(0x1209), key(0x1123), key(0x1125),
    ];
    final plan = ConsultIIMetrics.pollPlan(layoutKeys: layout);
    expect(plan.fast, <int>[0x1201, 0x1102]);
    expect(plan.slow, <int>[0x1206, 0x1207, 0x1208, 0x120D, 0x1150, 0x1118, 0x1209, 0x1123, 0x1125]);
    // Alert metrics are added only when alert rules exist for them.
    final List<MetricKey> alertKeys = <MetricKey>[
      for (final ThresholdRule r in AlertDefaults.settings.rules) r.metric,
    ];
    final withAlerts = ConsultIIMetrics.pollPlan(layoutKeys: <MetricKey>[key(0x1209)], alertKeys: alertKeys);
    expect(withAlerts.slow, <int>[0x1209, 0x1101, 0x1103]);
    final withoutAlerts = ConsultIIMetrics.pollPlan(
      layoutKeys: <MetricKey>[key(0x1209)],
      alertKeys: const <MetricKey>[],
    );
    expect(withoutAlerts.slow, <int>[0x1209]);
    final shown = ConsultIIMetrics.pollPlan(layoutKeys: const <MetricKey>[coolant], alertKeys: alertKeys);
    expect(shown.slow, <int>[0x1101, 0x1103]);
    // Round-robin: rpm + speed every cycle, one other per cycle.
    List<int> poll(int cycle) =>
        ConsultIISession.pollIDs(cycle: cycle, fast: withAlerts.fast, slow: withAlerts.slow, once: const <int>[]);
    expect(poll(0), <int>[0x1201, 0x1102, 0x1209]);
    expect(poll(1), <int>[0x1201, 0x1102, 0x1101]);
    expect(poll(5), <int>[0x1201, 0x1102, 0x1103]);
  });

  test('confidenceLevels', () {
    for (final int id in <int>[0x1201, 0x1101, 0x1103, 0x1204, 0x1123, 0x1124, 0x1209, 0x1102, 0x110D]) {
      expect(level(id), ConsultIIConfidence.confirmed, reason: id.toRadixString(16));
    }
    for (final int id in <int>[0x1118, 0x1119, 0x1108, 0x1110]) {
      expect(level(id), ConsultIIConfidence.unconfirmed, reason: id.toRadixString(16));
    }
    expect(ConsultIICandidates.candidate(0x1123).label, 'Short fuel trim B1');
  });

  test('mappingOnlyTrustedIDs', () {
    expect(ConsultIIMetrics.key(0x1201), rpm);
    expect(ConsultIIMetrics.key(0x1101), coolant);
    expect(ConsultIIMetrics.key(0x1103), voltage);
    expect(ConsultIIMetrics.key(0x1102), speed);
    expect(ConsultIIMetrics.key(0x1123), stft1);
    expect(ConsultIIMetrics.key(0x1124), ConsultIIMetrics.stft2.key);
    expect(ConsultIIMetrics.key(0x1204), ConsultIIMetrics.mafVoltage.key);
    expect(ConsultIIMetrics.key(0x1209), maf);
    expect(ConsultIIMetrics.key(0x1125), ltft1);
    expect(ConsultIIMetrics.key(0x110D), isNotNull);
    expect(ConsultIIMetrics.key(0x1118), isNotNull); // selectable, labelled "(unconfirmed)"
    for (final int id in <int>[0x1302, 0x1300, 0x1106, 0x112D]) {
      expect(ConsultIIMetrics.key(id), isNull);
    }
    for (final int id in <int>[...ConsultIIMetrics.fastIDs, ...ConsultIIMetrics.alertIDs]) {
      expect(level(id), isNot(ConsultIIConfidence.unconfirmed));
    }
    final SupportedPIDs s = ConsultIIMetrics.supported;
    for (final int code in <int>[0x0C, 0x05, 0x42, 0x0D, 0x06, 0x10, 0x07]) {
      expect(s.supports(code), isTrue, reason: code.toRadixString(16));
    }
    expect(s.supports(0x04), isFalse);
    expect(s.supports(0x0F), isFalse);
  });

  test('samplesDedupAndSkipBadRows', () {
    List<ConsultIIRow> rows(DateTime firstDate) => <ConsultIIRow>[
      ConsultIIRow(id: 0x1201, candidateValue: 862.5, unit: 'rpm', lastUpdate: firstDate, status: 'ok'),
      ConsultIIRow(id: 0x1302, candidateValue: 450, lastUpdate: t0, status: 'ok'),
      ConsultIIRow(id: 0x1101, unit: 'C', lastUpdate: t0, status: 'ok'),
      ConsultIIRow(id: 0x1103, candidateValue: 14, unit: 'V', lastUpdate: t0, status: 'no reply'),
      const ConsultIIRow(id: 0x1102, candidateValue: 0, unit: 'km/h', status: 'ok'),
    ];
    final Map<int, DateTime> seen = <int, DateTime>{};
    expect(ConsultIIMetrics.samples(rows(t0), lastSeen: seen), <Sample>[Sample(rpm, 862.5, t0)]);
    expect(ConsultIIMetrics.samples(rows(t0), lastSeen: seen), isEmpty);
    expect(ConsultIIMetrics.samples(rows(t0.addingTimeInterval(1)), lastSeen: seen), hasLength(1));
  });

  test('stateMappingAndReducer', () {
    expect(ConsultIIMetrics.sessionState(const ConsultIdle()), const SessionIdle());
    expect(ConsultIIMetrics.sessionState(const ConsultConnecting()), const SessionConnecting());
    expect(ConsultIIMetrics.sessionState(const ConsultRunning()), const SessionPolling());
    expect(ConsultIIMetrics.sessionState(const ConsultFailed('x')), const SessionIdle());

    final VehicleStateReducer reducer = VehicleStateReducer()
      ..apply(StateEvent(ConsultIIMetrics.sessionState(const ConsultRunning())))
      ..apply(SampleEvent(Sample(rpm, 862.5, t0)))
      ..apply(SampleEvent(Sample(ConsultIIMetrics.mafVoltage.key, 1.65, t0)));
    final VehicleSnapshot snap = reducer.snapshot(now: t0.addingTimeInterval(0.5), alerts: noAlerts);
    expect(snap.reading(rpm).value, 862.5);
    expect(snap.reading(ConsultIIMetrics.mafVoltage.key).value, 1.65);
    expect(snap.reading(load).value, isNull); // not provided by Consult: "--"
    final VehicleSnapshot stale = reducer.snapshot(now: t0.addingTimeInterval(3), alerts: noAlerts);
    expect(stale.reading(rpm).value, isNull); // standard mode: fast class stale after 2 s
  });

  test('consultHoldsLastValueWhilePolling', () {
    final VehicleStateReducer reducer = VehicleStateReducer()..holdsLastValue = true;
    // Before the first reading: "--".
    reducer.apply(StateEvent(ConsultIIMetrics.sessionState(const ConsultConnecting())));
    expect(reducer.snapshot(now: t0, alerts: noAlerts).reading(rpm).value, isNull);
    reducer.apply(StateEvent(ConsultIIMetrics.sessionState(const ConsultRunning())));
    expect(reducer.snapshot(now: t0, alerts: noAlerts).reading(coolant).value, isNull);
    reducer
      ..apply(SampleEvent(Sample(rpm, 862.5, t0)))
      ..apply(SampleEvent(Sample(coolant, 86, t0)));
    // Late values keep their last good reading (no flicker), as fresh.
    final VehicleSnapshot late_ = reducer.snapshot(now: t0.addingTimeInterval(60), alerts: noAlerts);
    expect(late_.reading(rpm).value, 862.5);
    expect(late_.reading(rpm).status, ReadingStatus.fresh);
    expect(late_.reading(coolant).value, 86);
    expect(late_.engine, EngineStatus.running);
    expect(late_.reading(load).value, isNull);
    // After stop / disconnect: "--".
    reducer.apply(StateEvent(ConsultIIMetrics.sessionState(const ConsultIdle())));
    final VehicleSnapshot stopped = reducer.snapshot(now: t0.addingTimeInterval(61), alerts: noAlerts);
    expect(stopped.reading(rpm).value, isNull);
    expect(stopped.reading(coolant).value, isNull);
    // Standard mode (default) still blanks stale values.
    final VehicleStateReducer standard = VehicleStateReducer()
      ..apply(const StateEvent(SessionPolling()))
      ..apply(SampleEvent(Sample(rpm, 862.5, t0)));
    final Reading old = standard.snapshot(now: t0.addingTimeInterval(60), alerts: noAlerts).reading(rpm);
    expect(old.value, isNull);
    expect(old.status, ReadingStatus.stale);
  });

  test('routingGate', () {
    final AppSettings s = AppSettingsDefaults.defaults.copyWith(
      transport: const BluetoothTransport(),
      vehicleProtocol: VehicleProtocol.nissanConsultII,
    );
    expect(s.usesConsultSession, isTrue);
    expect(s.allowsNormalSession(diagnosticsOwnsAdapter: false), isTrue);
    expect(s.allowsNormalSession(diagnosticsOwnsAdapter: true), isFalse);
    expect(s.copyWith(vehicleProtocol: VehicleProtocol.standardOBD2).usesConsultSession, isFalse);
  });

  // Narrow sideways tiles: about 80 pt for the label.
  test('compactLabelIsShort', () {
    for (final ConsultIIExtraMetric x in <ConsultIIExtraMetric>[
      ...ConsultIIMetrics.extras,
      ...ConsultIIMetrics.derived,
    ]) {
      expect(x.compactLabel, isNot(x.name));
      expect(x.compactLabel.length, lessThanOrEqualTo(10), reason: x.name);
      expect(x.compactLabel.endsWith('?'), x.name.contains('(unconfirmed)'), reason: x.name);
    }
  });

  test('compactLabelsAreUnique', () {
    final List<String> all = <String>[
      for (final ConsultIIExtraMetric x in ConsultIIMetrics.extras) x.compactLabel,
      for (final ConsultIIExtraMetric x in ConsultIIMetrics.derived) x.compactLabel,
    ];
    expect(all.toSet().length, all.length);
  });

  // Not in Swift: the fuel and power figures are calibrated for the Patrol 4.8 on Consult II.
  test('estimatesAreNotValidOnStandardOBDOnly', () {
    expect(ConsultIIMetrics.estimatesValid(isDemo: false, consultRunning: false), isFalse);
    expect(ConsultIIMetrics.estimatesValid(isDemo: false, consultRunning: true), isTrue);
    expect(ConsultIIMetrics.estimatesValid(isDemo: true, consultRunning: false), isTrue);
    for (final ConsultIIExtraMetric x in ConsultIIMetrics.derived) {
      expect(ConsultIIMetrics.isEstimate(x.key), isTrue, reason: x.name);
    }
    for (final ConsultIIExtraMetric x in ConsultIIMetrics.extras) {
      expect(ConsultIIMetrics.isEstimate(x.key), isFalse, reason: x.name);
    }
    expect(ConsultIIMetrics.isEstimate(maf), isFalse);
  });
}
