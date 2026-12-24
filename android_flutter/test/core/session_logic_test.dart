// Port of ELM327Tests/LogicTests.swift without the negotiation machine: poll scheduler, sample rate,
// backoff, raw command policy and the clear-codes guard.

import 'package:app/core/elm/backoff_policy.dart';
import 'package:app/core/elm/clear_dtc_guard.dart';
import 'package:app/core/elm/elm_result.dart';
import 'package:app/core/elm/negotiation_machine.dart';
import 'package:app/core/elm/obd_session.dart';
import 'package:app/core/elm/poll_scheduler.dart';
import 'package:app/core/elm/raw_command_policy.dart';
import 'package:app/core/elm/response_parser.dart';
import 'package:app/core/elm/sample_rate_meter.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

const MetricKey _rpm = StandardMetric(MetricID.rpm);
const MetricKey _speed = StandardMetric(MetricID.speed);
const MetricKey _coolant = StandardMetric(MetricID.coolant);
const MetricKey _voltage = StandardMetric(MetricID.voltage);
const MetricKey _intakeTemp = StandardMetric(MetricID.intakeTemp);

DateTime _at(double seconds) =>
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true).addingTimeInterval(seconds);

const List<PollItem> _items = <PollItem>[
  PollItem(key: _rpm, command: '010C', pollClass: PollClass.fast),
  PollItem(key: _speed, command: '010D', pollClass: PollClass.medium),
  PollItem(key: _coolant, command: '0105', pollClass: PollClass.slow),
  PollItem(key: _voltage, command: '0142', pollClass: PollClass.slow),
  PollItem(key: _intakeTemp, command: '010F', pollClass: PollClass.verySlow),
];

/// Simulates [rate] requests per second for [seconds]; returns the requests per metric.
Map<MetricKey, int> _simulate(PollScheduler scheduler, {required double seconds, double rate = 5}) {
  final Map<MetricKey, int> counts = <MetricKey, int>{};
  DateTime now = _at(1000000);
  for (int i = 0; i < (seconds * rate).truncate(); i++) {
    final PollItem? item = scheduler.next(now: now);
    if (item == null) break;
    counts[item.key] = (counts[item.key] ?? 0) + 1;
    now = now.addingTimeInterval(1 / rate);
    scheduler.didComplete(item, at: now);
  }
  return counts;
}

RawCommand? _accepted(String command) {
  try {
    return RawCommandPolicy.validate(command);
  } on RawRejection {
    return null;
  }
}

RawRejection? _rejection(String command) {
  try {
    RawCommandPolicy.validate(command);
    return null;
  } on RawRejection catch (rejection) {
    return rejection;
  }
}

final DateTime _guardNow = _at(5000);

Sample _sample(double value, {double age = 0.5, MetricKey key = _rpm}) =>
    Sample(key, value, _guardNow.addingTimeInterval(-age));

/// null means the guard allowed the clear.
ClearDTCErrorKind? _refusal(Sample? sample, {required bool confirmed}) =>
    ClearDTCGuard.check(lastRPM: sample, confirmed: confirmed, now: _guardNow)?.kind;

void main() {
  group('PollSchedulerTests', () {
    test('emptyReturnsNil', () {
      final PollScheduler s = PollScheduler(items: const <PollItem>[]);
      expect(s.isEmpty, isTrue);
      expect(s.next(now: _at(0)), isNull);
    });

    test('rpmPolledMostThenSpeedThenSlow', () {
      final Map<MetricKey, int> c = _simulate(PollScheduler(items: _items), seconds: 60);
      final int rpm = c[_rpm] ?? 0;
      final int speed = c[_speed] ?? 0;
      final int coolant = c[_coolant] ?? 0;
      final int iat = c[_intakeTemp] ?? 0;
      expect(rpm, greaterThanOrEqualTo(speed));
      expect(speed, greaterThan(coolant));
      expect(coolant, greaterThan(0));
      expect(iat, greaterThan(0));
      expect(coolant, greaterThanOrEqualTo(iat));
    });

    test('slowItemsAreNotStarved', () {
      final Map<MetricKey, int> c = _simulate(PollScheduler(items: _items), seconds: 30);
      for (final PollItem item in _items) {
        expect(c[item.key] ?? 0, greaterThan(0));
      }
      // Slow items run about every 3 s over 30 s.
      expect(c[_voltage] ?? 0, greaterThanOrEqualTo(5));
    });

    test('removedItemIsNeverReturned', () {
      final PollScheduler s = PollScheduler(items: _items);
      s.remove(_voltage);
      final Map<MetricKey, int> c = _simulate(s, seconds: 20);
      expect(c[_voltage], isNull);
      expect(c[_coolant] ?? 0, greaterThan(0));
    });

    test('onlyOneFastItemStillWorks', () {
      final PollScheduler s = PollScheduler(
        items: const <PollItem>[PollItem(key: _rpm, command: '010C', pollClass: PollClass.fast)],
      );
      expect(_simulate(s, seconds: 5)[_rpm], 25);
    });

    test('onlySlowItemsStillReturnedWhenNotDue', () {
      final PollScheduler s = PollScheduler(
        items: const <PollItem>[PollItem(key: _coolant, command: '0105', pollClass: PollClass.slow)],
      );
      expect(_simulate(s, seconds: 2)[_coolant] ?? 0, greaterThan(0));
    });
  });

  group('SampleRateMeterTests', () {
    test('emptyIsZero', () {
      final SampleRateMeter m = SampleRateMeter();
      expect(m.rate(null, now: _at(0)), 0);
      expect(m.rate(_rpm, now: _at(0)), 0);
    });

    test('steadyRate', () {
      final SampleRateMeter m = SampleRateMeter();
      final DateTime t0 = _at(1000);
      // 10 Hz for 10 s.
      for (int i = 0; i < 100; i++) {
        m.record(_rpm, at: t0.addingTimeInterval(i * 0.1));
      }
      expect(m.rate(_rpm, now: t0.addingTimeInterval(9.9)), closeTo(10, 1));
    });

    test('perKeyAndTotal', () {
      final SampleRateMeter m = SampleRateMeter();
      final DateTime t0 = _at(1000);
      // 5 s, rpm every 0.1 s, speed every 0.5 s.
      for (int i = 0; i < 50; i++) {
        final DateTime t = t0.addingTimeInterval(i * 0.1);
        m.record(_rpm, at: t);
        if (i % 5 == 0) m.record(_speed, at: t);
      }
      final DateTime now = t0.addingTimeInterval(4.9);
      final double rpm = m.rate(_rpm, now: now);
      final double speed = m.rate(_speed, now: now);
      expect(rpm, greaterThan(speed));
      expect(m.rate(null, now: now), closeTo(rpm + speed, 0.5));
    });

    test('oldSamplesExpire', () {
      final SampleRateMeter m = SampleRateMeter();
      final DateTime t0 = _at(1000);
      m.record(_rpm, at: t0);
      expect(m.rate(_rpm, now: t0.addingTimeInterval(30)), 0);
    });
  });

  group('BackoffPolicyTests', () {
    test('doublesWithoutJitter', () {
      final BackoffPolicy b = BackoffPolicy(jitter: 0);
      final List<double> seconds = <double>[for (int i = 0; i < 5; i++) b.nextDelay().timeInterval];
      expect(seconds, <double>[1, 2, 4, 8, 16]);
    });

    test('cappedAtMax', () {
      final BackoffPolicy b = BackoffPolicy(max: const Duration(seconds: 10));
      for (int i = 0; i < 40; i++) {
        expect(b.nextDelay().timeInterval, lessThanOrEqualTo(10));
      }
    });

    test('jitterWithinBounds', () {
      for (int i = 0; i < 50; i++) {
        final BackoffPolicy b = BackoffPolicy(base: const Duration(seconds: 2));
        expect(b.nextDelay().timeInterval, inInclusiveRange(1.6, 2.4));
      }
    });

    test('resetRestarts', () {
      final BackoffPolicy b = BackoffPolicy(jitter: 0);
      b.nextDelay();
      b.nextDelay();
      b.nextDelay();
      b.reset();
      expect(b.nextDelay().timeInterval, 1);
    });
  });

  group('RawCommandPolicyTests', () {
    test('readServicesAllowed', () {
      for (final String s in <String>[
        '0100', '010C', '03', '07', '0902', '0A', '2101', '221234', '0600', '0200', //
      ]) {
        expect(_accepted(s), isNotNull, reason: '$s should be allowed');
      }
    });

    test('normalisation', () {
      expect(_accepted(' 01 0c ')?.text, '010C');
      expect(_accepted('atrv')?.text, 'ATRV');
      expect(_accepted('atdpn')?.requiresReinit, false);
    });

    test('clearUsesDedicatedFlow', () {
      expect(_rejection('04'), isA<RawClearUseDedicatedFlow>());
    });

    test('writeServicesRejected', () {
      for (final String s in <String>[
        '08', '10', '11', '14', '27', '2E', '2F', '31', '34', '35', '36', '37', '3B', '3D', '2E1234', '1002', //
      ]) {
        expect(_rejection(s), isA<RawWriteService>(), reason: '$s was not rejected as write service');
      }
    });

    test('dangerousATRejected', () {
      for (final String s in <String>[
        'ATPP 0C SV 55', 'ATPPS', 'ATBRD 23', 'ATBRT 10', 'ATMA', 'ATMR 7E8', 'ATMT 20', 'ATWM 1234', 'ATPB 01', //
      ]) {
        expect(_rejection(s), isA<RawForbiddenAT>(), reason: '$s not rejected');
      }
    });

    test('harmlessATAllowed', () {
      for (final String s in <String>['ATI', 'ATRV', 'ATDP', 'ATDPN', 'ATSP0', 'ATSH 7E0', 'ATAT1']) {
        expect(_accepted(s), isNotNull, reason: '$s should be allowed');
      }
    });

    test('reinitFlag', () {
      for (final String s in <String>['ATZ', 'ATE1', 'ATH1', 'ATL1', 'ATS1']) {
        expect(_accepted(s)?.requiresReinit, true, reason: s);
      }
      expect(_accepted('ATRV')?.requiresReinit, false);
    });

    test('malformed', () {
      for (final String s in <String>['', '   ', 'AT', 'XYZ', '0', '01 0G', '01010101010101010101']) {
        expect(_rejection(s), isA<RawMalformed>(), reason: '$s should be malformed');
      }
    });
  });

  group('ClearDTCGuardTests', () {
    test('engineOffAndConfirmedSucceeds', () {
      expect(_refusal(_sample(0), confirmed: true), isNull);
      expect(_refusal(_sample(99), confirmed: true), isNull);
    });

    test('engineRunningRefused', () {
      expect(_refusal(_sample(800), confirmed: true), ClearDTCErrorKind.engineRunning);
      expect(_refusal(_sample(100), confirmed: true), ClearDTCErrorKind.engineRunning);
    });

    test('noSampleIsUnknown', () {
      expect(_refusal(null, confirmed: true), ClearDTCErrorKind.engineStateUnknown);
    });

    test('staleSampleIsUnknown', () {
      expect(_refusal(_sample(0, age: 3), confirmed: true), ClearDTCErrorKind.engineStateUnknown);
    });

    test('wrongMetricIsUnknown', () {
      expect(_refusal(_sample(0, key: _speed), confirmed: true), ClearDTCErrorKind.engineStateUnknown);
    });

    test('notConfirmedRefused', () {
      expect(_refusal(_sample(0), confirmed: false), ClearDTCErrorKind.notConfirmed);
    });

    test('runningCheckedBeforeConfirmation', () {
      expect(_refusal(_sample(900), confirmed: false), ClearDTCErrorKind.engineRunning);
    });

    test('preferredCAN500TriedFirstThenAutoFallback', () {
      const SessionSettings settings = SessionSettings(preferredProtocol: OBDProtocol.can11x500);
      final OBDProtocol? start = settings.initialProtocol(current: null, rememberedForgotten: false);
      expect(start, OBDProtocol.can11x500);

      final NegotiationMachine machine = NegotiationMachine(remembered: start);
      final List<String> protocols = <String>[];
      NegotiationStep step = machine.start();
      int rounds = 0;
      while (step is NegotiationSend && rounds < 200) {
        rounds += 1;
        final String command = step.command;
        if (command.startsWith('ATSP')) protocols.add(command);
        final ELMResponse response = switch (command) {
          'ATZ' => const ELMText('ELM327 v1.5'),
          '0100' => protocols.last == 'ATSP0'
              ? const ELMData(<List<int>>[
                  <int>[0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13],
                ])
              : const ELMUnableToConnect(),
          'ATDPN' => const ELMText('A6'),
          _ => const ELMOk(),
        };
        step = machine.next(ELMSuccess<ELMResponse>(response));
      }
      expect(protocols.first, 'ATSP6');
      expect(protocols, contains('ATSP0'));
      expect(step, isA<NegotiationSucceeded>());
    });

    test('initialProtocolPrecedence', () {
      const SessionSettings empty = SessionSettings();
      expect(empty.initialProtocol(current: null, rememberedForgotten: false), isNull);
      const SessionSettings preferred = SessionSettings(preferredProtocol: OBDProtocol.can11x500);
      expect(
        preferred.initialProtocol(current: null, rememberedForgotten: false),
        OBDProtocol.can11x500,
      );
      expect(preferred.initialProtocol(current: null, rememberedForgotten: true), isNull);
      const SessionSettings both = SessionSettings(
        preferredProtocol: OBDProtocol.can11x500,
        rememberedProtocol: OBDProtocol.kwpFast,
      );
      expect(both.initialProtocol(current: null, rememberedForgotten: false), OBDProtocol.kwpFast);
      expect(
        both.initialProtocol(current: OBDProtocol.can11x250, rememberedForgotten: false),
        OBDProtocol.can11x250,
      );
    });
  });
}
