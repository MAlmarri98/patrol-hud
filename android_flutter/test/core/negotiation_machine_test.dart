// Port of ELM327Tests/LogicTests.swift, suite NegotiationMachineTests.

import 'package:app/core/elm/elm_result.dart';
import 'package:app/core/elm/negotiation_machine.dart';
import 'package:app/core/elm/response_parser.dart';
import 'package:app/core/interfaces.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Answer = ELMResult<ELMResponse>;

const _Answer _ok = ELMSuccess<ELMResponse>(ELMOk());
const _Answer _timeout = ELMFailure<ELMResponse>(ELMError(ELMErrorKind.timeout));
const _Answer _positive0100 = ELMSuccess<ELMResponse>(
  ELMData(<List<int>>[
    <int>[0x41, 0x00, 0xBE, 0x1F, 0xA8, 0x13],
  ]),
);
const _Answer _zero0100 = ELMSuccess<ELMResponse>(
  ELMData(<List<int>>[
    <int>[0x41, 0x00, 0x00, 0x00, 0x00, 0x00],
  ]),
);

_Answer _text(String text) => ELMSuccess<ELMResponse>(ELMText(text));
_Answer _success(ELMResponse response) => ELMSuccess<ELMResponse>(response);

String? _command(NegotiationStep step) => step is NegotiationSend ? step.command : null;

class _Run {
  _Run(this.machine);

  final NegotiationMachine machine;
  final List<String> sent = <String>[];
  final List<Duration> timeouts = <Duration>[];
  NegotiationStep last = const NegotiationFailed(reason: 'not started');

  List<String> get protocolCommands => sent.where((String c) => c.startsWith('ATSP')).toList();
}

/// Runs the machine against a scripted adapter. [answer] gets each command and the last ATSP command.
_Run _run({
  required OBDProtocol? remembered,
  required _Answer Function(String command, String current) answer,
}) {
  final _Run run = _Run(NegotiationMachine(remembered: remembered));
  String current = '';
  NegotiationStep step = run.machine.start();
  int rounds = 0;
  while (step is NegotiationSend && rounds < 200) {
    rounds += 1;
    final String command = step.command;
    run.sent.add(command);
    run.timeouts.add(step.timeout);
    if (command.startsWith('ATSP')) current = command;
    step = run.machine.next(answer(command, current));
  }
  run.last = step;
  return run;
}

void main() {
  group('NegotiationMachineTests', () {
    test('initSequenceOrder', () {
      final NegotiationMachine m = NegotiationMachine(remembered: null);
      NegotiationStep step = m.start();
      expect(_command(step), 'ATZ');
      step = m.next(_text('ELM327 v1.5'));
      expect(_command(step), 'ATE0');
      step = m.next(_ok);
      expect(_command(step), 'ATL0');
      step = m.next(_ok);
      expect(_command(step), 'ATS0');
      step = m.next(_ok);
      expect(_command(step), 'ATH0');
      step = m.next(_ok);
      expect(_command(step), 'ATSP0');
      step = m.next(_ok);
      expect(_command(step), '0100');
      step = m.next(_positive0100);
      expect(_command(step), 'ATDPN');
      expect(m.next(_text('A6')), const NegotiationSucceeded(OBDProtocol.can11x500));
    });

    test('atdpnIsAlwaysAsked', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => _positive0100,
          'ATDPN' => _text('A3'),
          _ => _ok,
        },
      );
      expect(r.sent.last, 'ATDPN');
      expect(r.last, const NegotiationSucceeded(OBDProtocol.iso9141));
    });

    test('atzTimeoutTolerated', () {
      final NegotiationMachine m = NegotiationMachine(remembered: null);
      m.start();
      expect(_command(m.next(_timeout)), 'ATE0');
    });

    test('silentAdapterFailsAtATE0', () {
      final NegotiationMachine m = NegotiationMachine(remembered: null);
      m.start();
      m.next(_timeout);
      expect(m.next(_timeout), isA<NegotiationFailed>());
    });

    test('linkLossFailsImmediately', () {
      final NegotiationMachine m = NegotiationMachine(remembered: null);
      m.start();
      expect(
        m.next(const ELMFailure<ELMResponse>(ELMError(ELMErrorKind.disconnected))),
        isA<NegotiationFailed>(),
      );
    });

    test('fallbackOrderIs3To9', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => _success(const ELMUnableToConnect()),
          _ => _ok,
        },
      );
      expect(
        r.protocolCommands,
        <String>['ATSP0', 'ATSP3', 'ATSP4', 'ATSP5', 'ATSP6', 'ATSP7', 'ATSP8', 'ATSP9'],
      );
      expect(r.last, isA<NegotiationFailed>());
    });

    test('fallbackFindsKLine', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => current == 'ATSP5' ? _positive0100 : _success(const ELMBusInitError()),
          _ => _ok,
        },
      );
      expect(r.last, const NegotiationSucceeded(OBDProtocol.kwpFast));
      expect(r.protocolCommands, <String>['ATSP0', 'ATSP3', 'ATSP4', 'ATSP5']);
    });

    test('fallbackAfterTimeoutsOnKLine', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => current == 'ATSP8' ? _positive0100 : _timeout,
          _ => _ok,
        },
      );
      expect(r.last, const NegotiationSucceeded(OBDProtocol.can11x250));
    });

    test('kLineProbesGetLongTimeout', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => _success(const ELMNoData()),
          _ => _ok,
        },
      );
      int longProbes = 0;
      for (int i = 0; i < r.sent.length; i++) {
        if (r.sent[i] == '0100' && r.timeouts[i] >= const Duration(seconds: 10)) longProbes += 1;
      }
      // Auto and protocols 3, 4 and 5 all need at least 10 s.
      expect(longProbes, greaterThanOrEqualTo(4));
    });

    test('rememberedProtocolTriedFirst', () {
      final _Run r = _run(
        remembered: OBDProtocol.kwpFast,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => _positive0100,
          _ => _ok,
        },
      );
      expect(r.sent, <String>['ATZ', 'ATE0', 'ATL0', 'ATS0', 'ATH0', 'ATSP5', '0100']);
      expect(r.last, const NegotiationSucceeded(OBDProtocol.kwpFast));
    });

    test('rememberedFailureFallsBackToAuto', () {
      final _Run r = _run(
        remembered: OBDProtocol.kwpFast,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => current == 'ATSP0' ? _positive0100 : _success(const ELMUnableToConnect()),
          'ATDPN' => _text('A6'),
          _ => _ok,
        },
      );
      expect(r.sent, contains('ATSP5'));
      expect(r.sent, contains('ATSP0'));
      expect(r.last, const NegotiationSucceeded(OBDProtocol.can11x500));
    });

    test('rememberedAutoIsIgnored', () {
      final NegotiationMachine m = NegotiationMachine(remembered: OBDProtocol.auto);
      m.start();
      m.next(_text('v'));
      for (int i = 0; i < 3; i++) {
        m.next(_ok);
      }
      expect(_command(m.next(_ok)), 'ATSP0');
    });

    test('atdpnGarbageDefaultsToAuto', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v1.5'),
          '0100' => _positive0100,
          'ATDPN' => _text('???'),
          _ => _ok,
        },
      );
      expect(r.last, const NegotiationSucceeded(OBDProtocol.auto));
    });

    test('zeroBitmapOnProtocol3FallsThroughTo5', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v2.3'),
          '0100' => switch (current) {
              'ATSP3' => _zero0100,
              'ATSP5' => _positive0100,
              _ => _success(const ELMNoData()),
            },
          _ => _ok,
        },
      );
      expect(r.last, const NegotiationSucceeded(OBDProtocol.kwpFast));
      expect(r.protocolCommands, <String>['ATSP0', 'ATSP3', 'ATSP4', 'ATSP5']);
      expect(r.machine.emptyBitmapProtocols, <OBDProtocol>[OBDProtocol.iso9141]);
    });

    test('zeroBitmapOnRememberedProtocolRestartsWithAuto', () {
      final _Run r = _run(
        remembered: OBDProtocol.iso9141,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('ELM327 v2.3'),
          '0100' => current == 'ATSP0' ? _positive0100 : _zero0100,
          'ATDPN' => _text('A6'),
          _ => _ok,
        },
      );
      expect(r.sent, contains('ATSP3'));
      expect(r.last, const NegotiationSucceeded(OBDProtocol.can11x500));
    });

    test('allZeroBitmapsFailButReportCandidates', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          '0100' => _zero0100,
          'ATZ' => _text('v'),
          _ => _ok,
        },
      );
      expect(r.last, isA<NegotiationFailed>());
      expect(r.machine.emptyBitmapProtocols.length, 7);
    });

    test('rejectedATSP0Fails', () {
      final _Run r = _run(
        remembered: null,
        answer: (String c, String current) => switch (c) {
          'ATZ' => _text('v'),
          'ATSP0' => _success(const ELMUnknownCommand()),
          _ => _ok,
        },
      );
      expect(r.last, isA<NegotiationFailed>());
    });
  });
}
