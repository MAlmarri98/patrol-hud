// Port of ThrottleTests.swift.
import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/alerts.dart';
import 'package:app/core/vehicle/throttles.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

ChangeThrottle throttle() => ChangeThrottle(
      minInterval: const Duration(seconds: 5),
      heartbeat: const Duration(seconds: 60),
      deltas: <MetricKey, double>{coolantKey: 2, voltageKey: 0.2},
    );

/// A throttle that has already published coolant 90, voltage 14 at 0.
ChangeThrottle published() {
  final t = throttle();
  t.shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0));
  return t;
}

void main() {
  group('ChangeThrottleTests', () {
    test('firstSnapshotPublishes', () {
      expect(
        throttle()
            .shouldPublish(snapshot(coolant: 90, voltage: 14), now: at(0)),
        isTrue,
      );
    });

    // Offers a snapshot taken at [s].
    bool offer(
      ChangeThrottle t,
      double s, {
      double coolant = 90,
      double voltage = 14,
      EngineStatus engine = EngineStatus.running,
      ConnectionStatus connection = ConnectionStatus.polling,
      List<ActiveAlert> alerts = const <ActiveAlert>[],
    }) =>
        t.shouldPublish(
          snapshot(
            coolant: coolant,
            voltage: voltage,
            engine: engine,
            connection: connection,
            alerts: alerts,
            now: s,
          ),
          now: at(s),
        );

    test('nothingBeforeMinIntervalExceptStructuralChange', () {
      final t = published();
      expect(offer(t, 1, coolant: 95, voltage: 12), isFalse);
      expect(offer(t, 4.9, coolant: 95, voltage: 12), isFalse);
    });

    test('deltaPublishesAfterMinInterval', () {
      final t = published();
      expect(offer(t, 6, coolant: 91, voltage: 14.1), isFalse);
      expect(offer(t, 7, coolant: 92), isTrue);
      // The reference is the last published snapshot (coolant 92).
      expect(offer(t, 13, coolant: 93), isFalse);
      expect(offer(t, 14, coolant: 93, voltage: 14.3), isTrue);
    });

    test('slowDriftAccumulatesAgainstLastPublished', () {
      final t = published();
      expect(offer(t, 10, coolant: 91), isFalse);
      expect(offer(t, 20, coolant: 91.9), isFalse);
      expect(offer(t, 30, coolant: 92), isTrue);
    });

    test('heartbeatPublishesUnchangedSnapshot', () {
      final t = published();
      expect(offer(t, 59), isFalse);
      expect(offer(t, 60), isTrue);
      expect(offer(t, 100), isFalse);
    });

    test('alertChangeBypassesMinInterval', () {
      final t = published();
      final a = ActiveAlert(
        id: AlertDefaults.coolantRuleID,
        metric: coolantKey,
        level: AlertLevel.warning,
        value: 106,
        since: at(1),
      );
      expect(offer(t, 1, coolant: 106, alerts: <ActiveAlert>[a]), isTrue);
      expect(offer(t, 2, coolant: 106, alerts: <ActiveAlert>[a]), isFalse);
      final c = ActiveAlert(
        id: a.id,
        metric: coolantKey,
        level: AlertLevel.critical,
        value: 113,
        since: at(1),
      );
      expect(offer(t, 3, coolant: 113, alerts: <ActiveAlert>[c]), isTrue);
      expect(offer(t, 4, coolant: 100), isTrue); // cleared
    });

    test('engineAndConnectionChangeBypassMinInterval', () {
      final t = published();
      expect(offer(t, 1, engine: EngineStatus.off), isTrue);
      expect(
        offer(
          t,
          2,
          engine: EngineStatus.off,
          connection: ConnectionStatus.connecting,
        ),
        isTrue,
      );
    });

    test('freshnessChangeOfWatchedMetricPublishes', () {
      final t = published();
      // Coolant became stale: published once the min interval has passed.
      final stale = VehicleSnapshot(
        readings: <MetricKey, Reading>{
          coolantKey:
              Reading(value: null, date: at(0), status: ReadingStatus.stale),
          voltageKey:
              Reading(value: 14, date: at(6), status: ReadingStatus.fresh),
        },
        engine: EngineStatus.running,
        connection: ConnectionStatus.polling,
        updated: at(6),
      );
      expect(t.shouldPublish(stale, now: at(3)), isFalse);
      expect(t.shouldPublish(stale, now: at(6)), isTrue);
    });

    test('unwatchedMetricDoesNotPublish', () {
      final t = published();
      final s = snapshot(coolant: 90, voltage: 14);
      final withRpm = VehicleSnapshot(
        readings: <MetricKey, Reading>{
          ...s.readings,
          rpmKey:
              Reading(value: 3000, date: at(10), status: ReadingStatus.fresh),
        },
        engine: s.engine,
        connection: s.connection,
        updated: s.updated,
      );
      expect(t.shouldPublish(withRpm, now: at(10)), isFalse);
    });

    test('resetRepublishes', () {
      final t = published();
      t.reset();
      expect(offer(t, 1), isTrue);
    });
  });

  group('RefreshGateTests', () {
    RefreshGate gate() =>
        RefreshGate(minInterval: const Duration(seconds: 10));

    test('tenSecondGateIsNeverBypassed', () {
      final g = gate();
      expect(g.allow(now: at(0)), isTrue);
      expect(g.allow(now: at(1)), isFalse);
      expect(g.allow(now: at(9.99)), isFalse);
      expect(g.allow(now: at(10)), isTrue);
      expect(g.allow(now: at(19)), isFalse);
      expect(g.allow(now: at(20.5)), isTrue);
    });

    test('rejectedCallsDoNotPostponeTheNextSlot', () {
      final g = gate();
      g.allow(now: at(0));
      for (var s = 1; s < 10; s++) {
        expect(g.allow(now: at(s.toDouble())), isFalse);
      }
      expect(g.allow(now: at(10)), isTrue);
    });

    test('clockGoingBackwardsRearms', () {
      final g = gate();
      g.allow(now: at(100));
      expect(g.allow(now: at(50)), isFalse);
      expect(g.allow(now: at(55)), isFalse);
      expect(g.allow(now: at(60)), isTrue);
    });
  });
}
