// Port of ConsultProbeTests.swift.
import 'package:app/core/elm/consult_probe.dart';
import 'package:flutter_test/flutter_test.dart';

ProbeReplyKind _classify(String request, String raw) => ProbeReply.classify(request: request, raw: raw);

void main() {
  test('scriptCommandsAllPassSafetyFilter', () {
    final List<String> all = ProbeScript.fullSequence();
    expect(all.length, ProbeScript.totalSteps);
    for (final String c in all) {
      expect(ProbeSafety.validate(c), isA<ProbeAllowed>(), reason: 'rejected: $c');
    }
  });

  test('scriptStructure', () {
    // init 8 + baseline 5 + default 12 + 4 targets x 2 forms x (1+6) + 3 IIA x (2+5) + restore 1
    expect(ProbeScript.totalSteps, 8 + 5 + 12 + 56 + 21 + 1);
    final List<String> all = ProbeScript.fullSequence();
    expect(all.sublist(0, 8), <String>['ATZ', 'ATE0', 'ATL0', 'ATS1', 'ATH1', 'ATAL', 'ATSTFF', 'ATSP3']);
    expect(all.sublist(8, 13), <String>['0100', 'ATDPN', '0900', '0902', '03']);
    expect(all.last, 'ATIIA33');
    for (final String c in <String>['ATSP5', 'ATSP4', 'ATFI']) {
      expect(all, isNot(contains(c)));
    }
    expect(
      ProbeSafety.validate(ProbeScript.headerCommand(form: '68', target: '10')),
      const ProbeAllowed('ATSH6810F1'),
    );
    final List<ProbeBlock> blocks = ProbeScript.blocks();
    expect(blocks[1].steps[0].timeout, 8); // first request after ATSP3
    expect(blocks[2].steps[0].timeout, 3);
    expect(blocks.where((ProbeBlock b) => b.stopOnNoData), hasLength(8));
    expect(
      blocks.any((ProbeBlock b) => b.title == '5-baud init address 12' && b.steps[1].command == 'ATPC'),
      isTrue,
    );
    expect(blocks[2].steps[0].isConsultRequest, isTrue);
    expect(blocks[1].steps[0].isConsultRequest, isFalse);
  });

  test('blockTrackerRules', () {
    final ProbeBlockTracker t = ProbeBlockTracker(stopOnNoData: true);
    expect(t.record(raw: 'NO DATA'), isFalse);
    expect(t.record(raw: null), isTrue);
    final ProbeBlockTracker u = ProbeBlockTracker(stopOnNoData: false);
    expect(u.record(raw: 'NO DATA'), isFalse);
    expect(u.record(raw: 'NO DATA'), isFalse);
    expect(u.record(raw: 'BUS INIT: ...ERROR'), isFalse);
    expect(u.record(raw: 'BUS INIT: ...ERROR'), isTrue);
    final ProbeBlockTracker v = ProbeBlockTracker(stopOnNoData: true);
    expect(v.record(raw: 'NO DATA'), isFalse);
    expect(v.record(raw: '61 01 00'), isFalse);
    expect(v.record(raw: 'NO DATA'), isFalse);
  });

  test('safetyRejectsWriteServices', () {
    for (final String hex in <String>[
      '04', '14', '2E 01', '2F 01', '30 01', '31 01', '3B 01', '27 01', '11 01', '10 02', '10 03', '10', //
    ]) {
      expect(ProbeSafety.validate(hex), isA<ProbeRefused>(), reason: 'should reject $hex');
    }
    for (final String hex in <String>['01 00', '03', '09 00', '09 02', '1A 80', '21 01', '22 12 01', '3E 01']) {
      expect(ProbeSafety.validate(hex), isA<ProbeAllowed>(), reason: 'should allow $hex');
    }
    const ProbeValidation malformed = ProbeRefused(ProbeMalformed());
    expect(ProbeSafety.validate('2E01'), const ProbeRefused(ProbeForbiddenService(0x2E)));
    expect(ProbeSafety.validate('1085'), const ProbeAllowed('1085'));
    expect(ProbeSafety.validate('1002'), const ProbeRefused(ProbeForbiddenSubFunction(0x02)));
    expect(ProbeSafety.validate('8101'), malformed);
    expect(ProbeSafety.validate(''), malformed);
    expect(ProbeSafety.validate('2'), malformed);
  });

  test('safetyATAllowlist', () {
    for (final String ok in <String>[
      'ATZ', 'atz', 'ATE0', 'ATL0', 'ATS1', 'ATH1', 'ATAL', 'ATST FF', 'ATSTFF', 'ATSP3', 'ATSP5', //
      'ATFI', 'ATSH 68 10 F1', 'ATSH C1 12 F1', 'ATDPN', 'ATI', 'ATIIA 10', 'ATIIA33', 'ATPC',
    ]) {
      expect(ProbeSafety.validate(ok), isA<ProbeAllowed>(), reason: 'should allow $ok');
    }
    for (final String bad in <String>[
      'ATPP 0C SV 00', 'ATBRD 23', 'ATMA', 'ATWM 1234', 'ATRV', 'ATIIA 1', 'ATIIA 123', 'ATIIAZZ', //
      'ATSH12', 'ATSP', 'ATWS', 'ATD', 'ATPCX',
    ]) {
      expect(ProbeSafety.validate(bad), isA<ProbeRefused>(), reason: 'should reject $bad');
    }
  });

  test('positiveDetectionObdServices', () {
    expect(_classify('0100', '41 00 00 00 00 00'), const ProbePositive());
    expect(_classify('0100', '48 6B 33 41 00 00 00 00 00 AA'), const ProbePositive());
    expect(_classify('03', '48 6B 33 43 00 00 AA'), const ProbePositive());
    expect(_classify('09 02', '49 02 01 41 42'), const ProbePositive());
    expect(_classify('21 01', '48 6B 33 41 00 00'), const ProbeOther());
  });

  test('positiveDetectionWithHeaders', () {
    expect(_classify('1A 80', '83 F1 10 5A 80 01 6B'), const ProbePositive());
    expect(_classify('81', '83 F1 10 C1 E9 8F 3B'), const ProbePositive());
    expect(_classify('21 01', 'SEARCHING...\n84 F1 10 61 01 00 00 AA'), const ProbePositive());
    expect(_classify('3E 01', '82 F1 10 7E 01 00'), const ProbePositive());
    expect(_classify('22 12 01', '61 01 00'), const ProbeOther());
  });

  test('positiveDetectionWithoutHeadersAndLongFormat', () {
    expect(_classify('21 01', '61 01 AA BB'), const ProbePositive());
    expect(_classify('10 81', '50 81'), const ProbePositive());
    expect(_classify('10 C0', '80 F1 10 05 50 C0 01 02 03 00'), const ProbePositive());
  });

  test('negativeAndNoReply', () {
    expect(_classify('21 01', '83 F1 10 7F 21 12 00'), const ProbeNegative(code: 0x12));
    expect(_classify('21 01', 'NO DATA'), const ProbeNoReply());
    expect(_classify('81', 'BUS INIT: ERROR'), const ProbeNoReply());
    expect(_classify('81', '?'), const ProbeNoReply());
    expect(_classify('81', ''), const ProbeNoReply());
    expect(_classify('81', 'BUS INIT: ...OK'), const ProbeOther());
  });

  test('logFormatting', () {
    const List<ProbeLogEntry> entries = <ProbeLogEntry>[
      ProbeLogEntry(kind: ProbeLogKind.tx, offset: 0.5, text: 'ATZ'),
      ProbeLogEntry(kind: ProbeLogKind.rx, offset: 1.25, text: 'ELM327 v2.3'),
      ProbeLogEntry(kind: ProbeLogKind.note, offset: 2, text: 'skip'),
    ];
    expect(ProbeLogFormatter.line(entries[0]), '[+   0.500s] > ATZ');
    final String text = ProbeLogFormatter.format(
      entries: entries,
      startedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      totalSeconds: 12.34,
      outcome: 'no positive reply',
    );
    expect(text, contains('Outcome: no positive reply'));
    expect(text, contains('Started: 1970-01-01T00:00:00Z'));
    expect(text, contains('Total time: 12.3 s'));
    expect(text, contains('< ELM327 v2.3'));
    expect(text, contains('# skip'));
  });
}
