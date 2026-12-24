// Swift: IntegrationTests/SessionVsSimulatorTests.swift. The session end to end against the
// simulated adapter, on virtual time.

import 'dart:async';

import 'package:app/core/elm/obd_session.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/sim/simulated_elm327.dart';
import 'package:app/core/vehicle/alerts.dart';
import 'package:app/core/vehicle/reading_formatter.dart';
import 'package:app/core/vehicle/vehicle_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/mock_transport.dart';

class _Rig {
  _Rig._(this.time, this.sim, this.session) {
    _subscription = session.events.listen(events.add);
  }

  factory _Rig(
    Scenario scenario, {
    SimOptions options = const SimOptions(),
    SessionSettings settings = const SessionSettings(),
  }) {
    final ManualTimeSource time = ManualTimeSource();
    final SimulatedELM327 sim = SimulatedELM327(scenario: scenario, options: options, time: time);
    final LiveOBDSession session = LiveOBDSession(transport: sim, settings: settings, time: time);
    return _Rig._(time, sim, session);
  }

  final ManualTimeSource time;
  final SimulatedELM327 sim;
  final LiveOBDSession session;
  final List<SessionEvent> events = <SessionEvent>[];
  late final StreamSubscription<SessionEvent> _subscription;

  List<SessionState> get states =>
      <SessionState>[for (final StateEvent event in events.whereType<StateEvent>()) event.state];

  List<Sample> get samples =>
      <Sample>[for (final SampleEvent event in events.whereType<SampleEvent>()) event.sample];

  List<OBDProtocol> get learned => <OBDProtocol>[
        for (final ProtocolLearnedEvent event in events.whereType<ProtocolLearnedEvent>())
          event.protocol,
      ];

  Diagnostics? get lastDiagnostics {
    Diagnostics? last;
    for (final DiagnosticsEvent event in events.whereType<DiagnosticsEvent>()) {
      last = event.diagnostics;
    }
    return last;
  }

  List<Sample> samplesOf(MetricID id) =>
      samples.where((Sample sample) => sample.key == StandardMetric(id)).toList();

  Sample? latest(MetricID id) {
    final List<Sample> found = samplesOf(id);
    return found.isEmpty ? null : found.last;
  }

  bool get isPolling {
    final List<SessionState> all = states;
    return all.isNotEmpty && all.last is SessionPolling;
  }

  /// Moves virtual time to each next deadline until [until] holds. False when [seconds] ran out.
  Future<bool> run(double seconds, bool Function() until, {double cap = 0.5}) async {
    final DateTime start = time.now();
    int rounds = 0;
    while (time.now().timeIntervalSince(start) < seconds) {
      if (until()) return true;
      rounds += 1;
      if (rounds > 20000) fail('gave up after $rounds rounds');
      int sleepers = -1;
      for (int turn = 0; turn < 10; turn++) {
        await turnEventLoop();
        if (time.pendingSleepers == sleepers) break;
        sleepers = time.pendingSleepers;
      }
      final double? advanced = await time.advanceToNextDeadline(cap: cap);
      if (advanced == null || advanced <= 0) {
        await time.advance(by: const Duration(milliseconds: 100));
      }
    }
    return until();
  }

  Future<void> settle(double seconds, {double cap = 0.5}) async {
    await run(seconds, () => false, cap: cap);
  }

  Future<bool> startAndWaitPolling({double seconds = 60}) {
    session.start();
    return run(seconds, () => isPolling);
  }

  /// Runs virtual time until [work] ends. Returns its error, or null when it succeeded.
  Future<Object?> finish(Future<void> work, {double seconds = 30}) async {
    bool done = false;
    Object? error;
    unawaited(work.then<void>((_) {
      done = true;
    }, onError: (Object e) {
      error = e;
      done = true;
    }));
    expect(await run(seconds, () => done), isTrue, reason: 'did not finish in $seconds s');
    return error;
  }

  Future<void> stop() async {
    await finish(session.stop());
    await _subscription.cancel();
  }
}

SimOptions _kLine(OBDProtocol protocol) =>
    SimOptions(failAutoDetect: true, workingProtocol: protocol);

/// Replays samples through the real alert engine (default rules, engine running).
({List<AlertLevel> raised, bool escalated, bool cleared}) _alertLevels(List<Sample> samples) {
  final AlertEngine engine = AlertEngine(settings: AlertDefaults.settings);
  final List<AlertLevel> raised = <AlertLevel>[];
  bool escalated = false;
  bool cleared = false;
  for (final Sample sample in samples) {
    for (final AlertTransition transition
        in engine.evaluate(sample, engine: EngineStatus.running)) {
      switch (transition) {
        case AlertRaised(:final ActiveAlert alert):
          raised.add(alert.level);
        case AlertEscalated():
          escalated = true;
        case AlertCleared():
          cleared = true;
      }
    }
  }
  return (raised: raised, escalated: escalated, cleared: cleared);
}

void main() {
  test('idle reaches polling with a realistic rpm', () async {
    final _Rig rig = _Rig(Scenario.idle);
    expect(await rig.startAndWaitPolling(), isTrue);
    await rig.settle(3);
    expect(rig.latest(MetricID.rpm)?.value, closeTo(750, 60));
    expect(rig.latest(MetricID.coolant)?.value, 90);
    await rig.stop();
  });

  test('CAN auto detect learns protocol 6', () async {
    final _Rig rig = _Rig(Scenario.idle);
    expect(await rig.startAndWaitPolling(), isTrue);
    expect(rig.learned, contains(OBDProtocol.can11x500));
    await rig.stop();
  });

  test('voltage falls back to ATRV when PID 42 is missing', () async {
    final _Rig rig = _Rig(Scenario.idle, options: const SimOptions(supportsPID42: false));
    expect(await rig.startAndWaitPolling(), isTrue);
    expect(await rig.run(30, () => rig.latest(MetricID.voltage) != null), isTrue);
    expect(rig.lastDiagnostics?.voltageSource, VoltageSource.atrv);
    await rig.stop();
  });

  test('voltage uses PID 42 when advertised', () async {
    final _Rig rig = _Rig(Scenario.idle);
    expect(await rig.startAndWaitPolling(), isTrue);
    expect(await rig.run(30, () => rig.latest(MetricID.voltage) != null), isTrue);
    expect(rig.lastDiagnostics?.voltageSource, VoltageSource.pid0142);
    await rig.stop();
  });

  test('K-line fast fallback learns protocol 5', () async {
    final _Rig rig = _Rig(Scenario.idle, options: _kLine(OBDProtocol.kwpFast));
    expect(await rig.startAndWaitPolling(seconds: 120), isTrue);
    expect(rig.learned, contains(OBDProtocol.kwpFast));
    await rig.stop();
  });

  test('K-line ISO 9141 fallback learns protocol 3', () async {
    final _Rig rig = _Rig(Scenario.idle, options: _kLine(OBDProtocol.iso9141));
    expect(await rig.startAndWaitPolling(seconds: 120), isTrue);
    expect(rig.learned, contains(OBDProtocol.iso9141));
    await rig.stop();
  });

  test('remembered protocol is used first', () async {
    final _Rig rig = _Rig(
      Scenario.idle,
      options: _kLine(OBDProtocol.kwpFast),
      settings: const SessionSettings(rememberedProtocol: OBDProtocol.kwpFast),
    );
    expect(await rig.startAndWaitPolling(), isTrue);
    await rig.stop();
  });

  test('overheating raises a warning, then escalates to critical', () async {
    final _Rig rig = _Rig(Scenario.overheating);
    expect(await rig.startAndWaitPolling(), isTrue);
    await rig.settle(150, cap: 5);
    final result = _alertLevels(rig.samplesOf(MetricID.coolant));
    expect(result.raised, isNotEmpty);
    expect(result.raised.first, AlertLevel.warning);
    expect(result.escalated, isTrue);
    await rig.stop();
  });

  test('low voltage raises an alert and clears after recovery', () async {
    final _Rig rig = _Rig(Scenario.lowVoltage);
    expect(await rig.startAndWaitPolling(), isTrue);
    expect(await rig.run(60, () => rig.samplesOf(MetricID.voltage).length >= 8), isTrue);
    expect(_alertLevels(rig.samplesOf(MetricID.voltage)).raised, isNotEmpty);
    rig.sim.setScenario(Scenario.idle);
    await rig.settle(40);
    expect(_alertLevels(rig.samplesOf(MetricID.voltage)).cleared, isTrue);
    await rig.stop();
  });

  test('disconnection reconnects and readings go stale', () async {
    final _Rig rig = _Rig(Scenario.disconnection);
    expect(await rig.startAndWaitPolling(seconds: 120), isTrue);
    expect(
      await rig.run(120, () => rig.states.any((SessionState s) => s is SessionReconnecting)),
      isTrue,
    );
    expect(await rig.run(600, () => rig.states.whereType<SessionPolling>().length >= 2), isTrue);

    final VehicleStateReducer reducer = VehicleStateReducer();
    bool checked = false;
    for (final SessionEvent event in rig.events) {
      reducer.apply(event);
      if (event is StateEvent && event.state is SessionReconnecting) {
        final VehicleSnapshot snapshot = reducer.snapshot(
          now: DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
          alerts: const <ActiveAlert>[],
        );
        expect(ReadingFormatter.string(snapshot.standard(MetricID.rpm), decimals: 0), '--');
        checked = true;
        break;
      }
    }
    expect(checked, isTrue);
    await rig.stop();
  });

  test('readDTCs returns stored and pending', () async {
    final _Rig rig = _Rig(Scenario.idle);
    expect(await rig.startAndWaitPolling(), isTrue);
    List<DTC> codes = const <DTC>[];
    final Object? error = await rig.finish(rig.session.readDTCs().then<void>((List<DTC> found) {
      codes = found;
    }));
    expect(error, isNull);
    List<String> of(DTCKind kind) =>
        <String>[for (final DTC dtc in codes) if (dtc.kind == kind) dtc.code];
    expect(of(DTCKind.stored), <String>['P0128', 'P0420', 'P0455']);
    expect(of(DTCKind.pending), <String>['P0171']);
    await rig.stop();
  });

  test('clearDTCs is refused while the engine runs', () async {
    final _Rig rig = _Rig(Scenario.idle);
    expect(await rig.startAndWaitPolling(), isTrue);
    await rig.settle(2);
    final Object? error = await rig.finish(rig.session.clearDTCs(confirmed: true));
    expect(error, const ClearDTCError(ClearDTCErrorKind.engineRunning));
    await rig.stop();
  });

  test('raw console answers ATI and rejects writes', () async {
    final _Rig rig = _Rig(Scenario.idle);
    expect(await rig.startAndWaitPolling(), isTrue);
    rig.session.setConsoleMode(true);
    String answer = '';
    final Object? error = await rig.finish(rig.session.sendRaw('ATI').then<void>((String text) {
      answer = text;
    }));
    expect(error, isNull);
    expect(answer, contains('ELM327'));
    expect(await rig.finish(rig.session.sendRaw('04')), isNotNull);
    rig.session.setConsoleMode(false);
    await rig.stop();
  });
}
