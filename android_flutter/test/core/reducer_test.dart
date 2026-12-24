// Port of ReducerTests.swift. Stale becomes null, a value is never invented.
import 'dart:convert';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/boost_calculator.dart';
import 'package:app/core/vehicle/reading_formatter.dart';
import 'package:app/core/vehicle/vehicle_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

const List<ActiveAlert> none = <ActiveAlert>[];
const MetricKey mafKey = StandardMetric(MetricID.maf);
const MetricKey boostKey = StandardMetric(MetricID.boost);
const MetricKey baroKey = StandardMetric(MetricID.baro);

VehicleStateReducer polling() =>
    VehicleStateReducer()..apply(const StateEvent(SessionPolling()));

void main() {
  test('freshSampleIsShown', () {
    final r = polling()..apply(SampleEvent(sample(rpmKey, 750, 0)));
    final s = r.snapshot(now: at(0.5), alerts: none);
    expect(s.reading(rpmKey).status, ReadingStatus.fresh);
    expect(s.reading(rpmKey).value, 750);
    expect(ReadingFormatter.string(s.reading(rpmKey), decimals: 0), '750');
  });

  test('absentMetricIsMissingAndNeverInvented', () {
    final s = polling().snapshot(now: at(0), alerts: none);
    expect(s.reading(coolantKey), Reading.missing);
    expect(ReadingFormatter.string(s.reading(coolantKey), decimals: 0), '--');
    expect(s.engine, EngineStatus.unknown);
  });

  test('staleAfterClassLimit', () {
    final r = polling()
      ..apply(SampleEvent(sample(rpmKey, 2000, 0)))
      ..apply(SampleEvent(sample(speedKey, 50, 0)))
      ..apply(SampleEvent(sample(coolantKey, 90, 0)))
      ..apply(SampleEvent(sample(voltageKey, 14.1, 0)));
    expect(r.pollClass(voltageKey), PollClass.slow);
    expect(r.pollClass(coolantKey), PollClass.slow);

    final s1 = r.snapshot(now: at(1.9), alerts: none);
    expect(s1.reading(rpmKey).status, ReadingStatus.fresh);
    final s2 = r.snapshot(now: at(2.1), alerts: none);
    expect(s2.reading(rpmKey).status, ReadingStatus.stale);
    expect(s2.reading(rpmKey).value, isNull);
    expect(s2.reading(rpmKey).date, at(0));
    expect(ReadingFormatter.string(s2.reading(rpmKey), decimals: 0), '--');
    expect(s2.reading(speedKey).status, ReadingStatus.fresh);
    expect(s2.reading(coolantKey).status, ReadingStatus.fresh);
    final s3 = r.snapshot(now: at(3.5), alerts: none);
    expect(s3.reading(speedKey).status, ReadingStatus.stale);
    final s4 = r.snapshot(now: at(16), alerts: none);
    expect(s4.reading(coolantKey).status, ReadingStatus.stale);
    expect(s4.reading(coolantKey).value, isNull);
  });

  test('coolantStaleOverrideAppliesToCoolantOnly', () {
    final r = polling()
      ..apply(SampleEvent(sample(coolantKey, 110, 0)))
      ..apply(SampleEvent(sample(voltageKey, 14.1, 0)));
    r.coolantStaleAfter = const Duration(seconds: 15);
    final during = r.snapshot(now: at(12), alerts: none);
    expect(during.reading(coolantKey).value, 110);
    expect(during.reading(voltageKey).status, ReadingStatus.stale);
    final late = r.snapshot(now: at(15), alerts: none);
    expect(late.reading(coolantKey).status, ReadingStatus.stale);
    r.coolantStaleAfter = null;
    final after = r.snapshot(now: at(12), alerts: none);
    expect(after.reading(coolantKey).status, ReadingStatus.stale);
  });

  test('newSampleMakesItFreshAgain', () {
    final r = polling()..apply(SampleEvent(sample(rpmKey, 2000, 0)));
    expect(
      r.snapshot(now: at(5), alerts: none).reading(rpmKey).status,
      ReadingStatus.stale,
    );
    r.apply(SampleEvent(sample(rpmKey, 2100, 5)));
    expect(r.snapshot(now: at(5.1), alerts: none).reading(rpmKey).value, 2100);
  });

  test('leavingPollingInvalidatesEverything', () {
    final r = polling()
      ..apply(SampleEvent(sample(rpmKey, 2000, 0)))
      ..apply(const StateEvent(
        SessionReconnecting(attempt: 1, retryIn: Duration(seconds: 2)),
      ));
    final s = r.snapshot(now: at(0.1), alerts: none);
    expect(s.reading(rpmKey).status, ReadingStatus.stale);
    expect(s.reading(rpmKey).value, isNull);
    expect(s.connection, ConnectionStatus.connecting);
    // Back to polling: the old value must not come back.
    r.apply(const StateEvent(SessionPolling()));
    final s2 = r.snapshot(now: at(0.2), alerts: none);
    expect(s2.reading(rpmKey).status, ReadingStatus.stale);
    expect(s2.reading(rpmKey).value, isNull);
    r.apply(SampleEvent(sample(rpmKey, 900, 0.3)));
    expect(r.snapshot(now: at(0.4), alerts: none).reading(rpmKey).value, 900);
  });

  test('unsupportedIsReportedAndSurvivesStateChangesUntilDiscovery', () {
    final r = polling()..apply(const UnsupportedEvent(mafKey));
    Reading maf() => r.snapshot(now: at(0), alerts: none).reading(mafKey);
    expect(maf().status, ReadingStatus.unsupported);
    r.apply(const StateEvent(
      SessionReconnecting(attempt: 1, retryIn: Duration(seconds: 1)),
    ));
    expect(maf().status, ReadingStatus.unsupported);
    r.apply(const StateEvent(SessionDiscovering()));
    expect(maf(), Reading.missing);
  });

  test('unsupportedReadingFormatsAsDashes', () {
    const timing = StandardMetric(MetricID.timing);
    final r = polling()..apply(const UnsupportedEvent(timing));
    final s = r.snapshot(now: at(0), alerts: none);
    expect(ReadingFormatter.string(s.reading(timing), decimals: 1), '--');
  });

  test('nonFiniteSamplesAreIgnored', () {
    final r = polling()
      ..apply(SampleEvent(sample(rpmKey, double.nan, 0)))
      ..apply(SampleEvent(sample(rpmKey, double.infinity, 0)));
    expect(
      r.snapshot(now: at(0), alerts: none).reading(rpmKey),
      Reading.missing,
    );
  });

  test('engineStatusFromFreshRPM', () {
    final r = polling()..apply(SampleEvent(sample(rpmKey, 299, 0)));
    expect(r.snapshot(now: at(0.1), alerts: none).engine, EngineStatus.off);
    r.apply(SampleEvent(sample(rpmKey, 300, 1)));
    expect(r.snapshot(now: at(1.1), alerts: none).engine, EngineStatus.running);
    // Stale rpm: unknown, not running.
    expect(r.snapshot(now: at(4), alerts: none).engine, EngineStatus.unknown);
  });

  test('engineStatusHelper', () {
    expect(
      VehicleStateReducer.engineStatus(Reading.missing),
      EngineStatus.unknown,
    );
    expect(
      VehicleStateReducer.engineStatus(
        Reading(value: 800, date: at(0), status: ReadingStatus.stale),
      ),
      EngineStatus.unknown,
    );
    expect(
      VehicleStateReducer.engineStatus(
        Reading(value: 800, date: at(0), status: ReadingStatus.fresh),
      ),
      EngineStatus.running,
    );
  });

  test('connectionStatusMapping', () {
    final r = VehicleStateReducer();
    expect(r.connectionStatus, ConnectionStatus.disconnected);
    r.apply(const StateEvent(SessionConnecting()));
    expect(r.connectionStatus, ConnectionStatus.connecting);
    r.apply(const StateEvent(SessionInitializing('ATZ')));
    expect(r.connectionStatus, ConnectionStatus.connecting);
    r.apply(const StateEvent(SessionNegotiating()));
    expect(r.connectionStatus, ConnectionStatus.connecting);
    r.apply(const StateEvent(
      SessionWaitingForECU(retryIn: Duration(seconds: 3)),
    ));
    expect(r.connectionStatus, ConnectionStatus.connected);
    r.apply(const StateEvent(SessionPolling()));
    expect(r.connectionStatus, ConnectionStatus.polling);
    r.isDemo = true;
    expect(r.connectionStatus, ConnectionStatus.demo);
    r.apply(const StateEvent(SessionIdle()));
    expect(r.connectionStatus, ConnectionStatus.disconnected);
  });

  test('alertsAndMaxAlertPassThrough', () {
    final r = polling()..apply(SampleEvent(sample(coolantKey, 113, 0)));
    final a = ActiveAlert(
      id: newUuid(),
      metric: coolantKey,
      level: AlertLevel.critical,
      value: 113,
      since: at(0),
    );
    final w = ActiveAlert(
      id: newUuid(),
      metric: voltageKey,
      level: AlertLevel.warning,
      value: 12,
      since: at(0),
    );
    final s = r.snapshot(now: at(1), alerts: <ActiveAlert>[w, a]);
    expect(s.maxAlert, AlertLevel.critical);
    expect(s.alerts.length, 2);
    expect(r.snapshot(now: at(1), alerts: none).maxAlert, AlertLevel.none);
  });

  test('customPIDUsesItsOwnPollClassAndDefaultsToSlow', () {
    final id = newUuid();
    final key = CustomMetric(id);
    final r = polling();
    expect(r.pollClass(key), PollClass.slow);
    r.update(customPIDs: <CustomPID>[
      CustomPID(
        id: id,
        name: 'X',
        unit: 'u',
        command: '2101',
        formula: 'A',
        range: const NumRange(0, 255),
        pollClass: PollClass.verySlow,
      ),
    ]);
    expect(r.pollClass(key), PollClass.verySlow);
    r.apply(SampleEvent(Sample(key, 5, at(0))));
    expect(
      r.snapshot(now: at(14), alerts: none).reading(key).status,
      ReadingStatus.fresh,
    );
    expect(
      r.snapshot(now: at(16), alerts: none).reading(key).status,
      ReadingStatus.stale,
    );
  });

  test('snapshotCodableRoundTrip', () {
    final r = polling()
      ..apply(SampleEvent(sample(rpmKey, 1500, 0)))
      ..apply(SampleEvent(Sample(CustomMetric(newUuid()), 1, at(0))));
    final snap = r.snapshot(now: at(0.5), alerts: none);
    final text = jsonEncode(VehicleSnapshotCodec.toJson(snap));
    expect(VehicleSnapshotCodec.fromJson(jsonDecode(text)), snap);
  });

  test('boostCalculatorValues', () {
    expect(
      BoostCalculator.boostBar(mapKPa: 201.3, baroKPa: 101.3),
      closeTo(1, 1e-9),
    );
    expect(
      BoostCalculator.boostBar(mapKPa: 150, baroKPa: null),
      closeTo(0.487, 1e-9),
    );
    expect(
      BoostCalculator.boostBar(mapKPa: 40, baroKPa: 100),
      closeTo(-0.6, 1e-9),
    );
    expect(
      BoostCalculator.boostBar(mapKPa: double.nan, baroKPa: 100),
      isNull,
    );
    expect(
      BoostCalculator.boostBar(mapKPa: 101.3, baroKPa: 0),
      closeTo(0, 1e-9),
    );
  });

  test('boostSnapshotUsesBaroOrBaseline', () {
    final r = polling()..apply(SampleEvent(sample(boostKey, 150, 0)));
    var snap = r.snapshot(now: at(0.2), alerts: none);
    expect(snap.reading(boostKey).value, closeTo(0.487, 1e-9));
    expect(BoostCalculator.label(baro: snap.reading(baroKey)), 'Boost (est.)');

    r
      ..apply(SampleEvent(sample(baroKey, 100, 0)))
      ..apply(SampleEvent(sample(boostKey, 150, 0)));
    snap = r.snapshot(now: at(0.2), alerts: none);
    expect(snap.reading(boostKey).value, closeTo(0.5, 1e-9));
    expect(BoostCalculator.label(baro: snap.reading(baroKey)), 'Boost');
  });

}
