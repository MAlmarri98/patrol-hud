// Consult-II frames, values, safety filter and session (Swift: ELM327Tests/ConsultIILiveTests.swift).

import 'dart:async';

import 'package:app/core/elm/consult_ii_live.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/consult_replies.dart';
import '../support/mock_transport_b.dart';

ConsultIIFrame? _frame(String text) {
  final ConsultIIParseResult result = ConsultIIParser.parse(text);
  return result is ConsultIIPositive ? result.frame : null;
}

MockTransport _makeTransport({bool startOK = true}) {
  int starts = 0;
  return MockTransport((String cmd) {
    if (cmd == 'ATZ') return MockTransport.reply('ELM327 v2.3');
    if (cmd.startsWith('AT')) return MockTransport.reply('OK');
    if (cmd == ConsultIISession.startRequest) {
      starts += 1;
      if (startOK && starts >= 2) return MockTransport.reply('BUS INIT: OK\r85FC10621201006A70');
      return MockTransport.reply('BUS INIT: ERROR');
    }
    return MockTransport.reply(consultReplies[cmd] ?? consultGenericReply(cmd));
  });
}

final int _initCount = ConsultIISession.initCommands.length + 2 + 2;

void main() {
  group('ConsultIIParserTests', () {
    test('real frames from the log', () {
      const List<(String, int, List<int>, int)> cases = <(String, int, List<int>, int)>[
        ('84FC106211021A1F', 0x1102, <int>[0x1A], 0x1A),
        ('85FC10621201006369', 0x1201, <int>[0x00, 0x63], 0x63),
        ('84FC10621101888C', 0x1101, <int>[0x88], 0x88),
        ('84FC10621103AFB5', 0x1103, <int>[0xAF], 0xAF),
        ('85FC10621209053346', 0x1209, <int>[0x05, 0x33], 0x0533),
        ('85FC1062130220BFE7', 0x1302, <int>[0x20, 0xBF], 0x20BF),
        ('85FC10621201006A70', 0x1201, <int>[0x00, 0x6A], 0x6A),
      ];
      for (final (String text, int id, List<int> data, int value) in cases) {
        final ConsultIIFrame? f = _frame(text);
        expect(f?.id, id, reason: text);
        expect(f?.data, data, reason: text);
        expect(f?.rawValue, value, reason: text);
      }
      expect(_frame('85FC10621201006369')?.hex, '0063');
    });

    test('adapter text around the frame', () {
      expect(_frame('BUS INIT: OK\r85FC10621201006A70\r\r>')?.rawValue, 0x6A);
      expect(_frame('BUS INIT: OK85FC10621201006A70')?.rawValue, 0x6A);
      expect(_frame('SEARCHING...\n85 FC 10 62 12 01 00 6A 70\n')?.rawValue, 0x6A);
    });

    test('checksum and length rejected', () {
      final ConsultIIParseResult badSum = ConsultIIParser.parse('84FC10621101888D');
      expect(badSum is ConsultIIInvalid && badSum.why.contains('checksum'), isTrue);
      expect(ConsultIIParser.parse('85FC10621101888C'), isA<ConsultIIInvalid>());
      expect(ConsultIIParser.parse('84FC10621101 88'), isA<ConsultIIInvalid>());
      expect(ConsultIIParser.parse('NO DATA'), const ConsultIIInvalid('NO DATA'));
      expect(ConsultIIParser.parse('BUS INIT: ERROR'), isA<ConsultIIInvalid>());
    });

    test('negative reply', () {
      const ConsultIINegative rejected = ConsultIINegative(service: 0x22, code: 0x12);
      expect(ConsultIIParser.parse('83FC107F221242'), rejected);
      expect(ConsultIIParser.parse('83FC107F2212'), rejected);
      expect(ConsultIIParser.parse('83FC107F221243'), isA<ConsultIIInvalid>());
    });

    test('candidate math', () {
      double? v(int id, int raw) => ConsultIICandidates.candidate(id).value(raw);
      expect(v(0x1201, 0x65), 1262.5);
      expect(v(0x1101, 0x88), 86);
      expect(v(0x1103, 0xAF), closeTo(14.0, 1e-9));
      expect(v(0x1102, 0x1A), 52);
      expect(v(0x110D, 66), 825);
      expect(v(0x1123, 100), 0);
      expect(v(0x1119, 45), closeTo(0.45, 1e-9));
      expect(v(0x1204, 200), closeTo(1.0, 1e-9));
      expect(v(0x1209, 0x0533), closeTo(13.31, 1e-9)); // MAF g/s x0.01, not injection
      expect(ConsultIICandidates.candidate(0x1302).label, 'bit flags');
      expect(ConsultIICandidates.candidate(0x1302).kind, ConsultIIKind.bitFlags);
      expect(ConsultIICandidates.candidate(0x1100).kind, ConsultIIKind.staticInfo);
      expect(ConsultIICandidates.candidate(0x112D).kind, ConsultIIKind.unknown);
      for (final int id in ConsultIICandidates.pollIDs) {
        expect(ConsultIICandidates.all.containsKey(id), isTrue);
      }
      expect(ConsultIICandidates.pollIDs.length, 48);
      expect(ConsultIICandidates.pollIDs.toSet().length, 48);
      expect(const ConsultIIRow(id: 0x120F, label: 'unknown').idHex, '120F');
    });

    test('sections and binary', () {
      ConsultIILiveSection section(int id) => ConsultIICandidates.candidate(id).section;
      expect(section(0x1201), ConsultIILiveSection.confirmed);
      expect(section(0x1102), ConsultIILiveSection.confirmed);
      expect(section(0x1209), ConsultIILiveSection.confirmed);
      expect(section(0x1118), ConsultIILiveSection.unconfirmed);
      expect(section(0x1108), ConsultIILiveSection.unconfirmed);
      expect(section(0x1302), ConsultIILiveSection.raw);
      expect(section(0x1300), ConsultIILiveSection.raw);
      expect(section(0x1106), ConsultIILiveSection.raw);
      expect(ConsultIICandidates.binary('20BF'), '0010 0000 1011 1111');
      expect(ConsultIICandidates.binary('05'), '0000 0101');
      expect(ConsultIICandidates.binary(''), '');
      expect(const ConsultIIRow(id: 0x1302, label: 'bit flags', rawHex: '20BF').rawBinary, '0010 0000 1011 1111');
    });

    test('poll cycle schedule', () {
      const List<int> fast = <int>[0x1201, 0x1101];
      const List<int> slow = <int>[0x1103];
      expect(
        ConsultIISession.pollIDs(cycle: 0, fast: fast, slow: slow, once: const <int>[0x1100, 0x1201]),
        <int>[0x1201, 0x1101, 0x1103, 0x1100],
      );
      expect(
        ConsultIISession.pollIDs(cycle: 1, fast: fast, slow: slow, once: const <int>[]),
        <int>[0x1201, 0x1101, 0x1103],
      );
      // Round-robin: one slow id per cycle, in order, wrapping.
      const List<int> rr = <int>[0x1209, 0x1123, 0x1125];
      for (int cycle = 0; cycle < 6; cycle++) {
        expect(
          ConsultIISession.pollIDs(cycle: cycle, fast: const <int>[0x1201], slow: rr, once: const <int>[]),
          <int>[0x1201, rr[cycle % 3]],
        );
      }
      // Nothing visible / selected: empty cycle.
      expect(
        ConsultIISession.pollIDs(cycle: 4, fast: const <int>[], slow: const <int>[], once: const <int>[]),
        isEmpty,
      );
      expect(ConsultIISession.pollIDs(cycle: 0).length, 5 + 1 + 6);
      expect(ConsultIISession.pollIDs(cycle: 3).length, 6);
    });

    test('safety filter', () {
      final List<String> accepted = <String>[
        ...ConsultIISafety.allowedAT,
        '2212011', '2212010401', '22 12 01', '221101', '2213021', //
      ];
      for (final String c in accepted) {
        expect(ConsultIISafety.isAllowed(c), isTrue, reason: c);
      }
      const List<String> refused = <String>[
        'ATFI', 'ATSP3', 'ATSH8110F1', 'ATST10', 'ATMA', 'ATWM8110FC3E', '2101', '3E01', '1081', //
        '14FF00', '04', '2E120100', '22120', '2212G1', '', 'AT Z1', '3101',
      ];
      for (final String c in refused) {
        expect(ConsultIISafety.isAllowed(c), isFalse, reason: c);
      }
      expect(ConsultIISafety.validate('22 12 01 1'), '2212011');
    });
  });

  group('ConsultIISessionTests', () {
    test('setPollIDs changes the poll set and reads once ids once', () async {
      final MockTransport transport = _makeTransport();
      final ConsultIISession session = ConsultIISession(
        transport: transport,
        time: SteppingTime(),
        fastIDs: const <int>[0x1201],
        slowIDs: const <int>[],
        onceIDs: const <int>[0x1300],
      );
      session.start();
      expect(await waitFor(() => transport.sent.length >= _initCount + 6), isTrue);
      session.setPollIDs(fast: const <int>[0x1101], slow: const <int>[], once: const <int>[0x1300, 0x1100]);
      final int mark = transport.sent.length;
      expect(await waitFor(() => transport.sent.length >= mark + 12), isTrue);
      await session.stop();
      final List<String> reads =
          transport.sent.skip(_initCount).where((String c) => c.startsWith('22')).toList();
      expect(reads.where((String c) => c == '2213001').length, 1); // static: read once
      expect(reads.where((String c) => c == '2211001').length, 1); // newly visible static: read once
      expect(reads.toSet(), <String>{'2212011', '2213001', '2211011', '2211001'});
      expect(reads.sublist(reads.length - 5), List<String>.filled(5, '2211011')); // only the new poll set
      expect(session.snapshot().map((ConsultIIRow r) => r.id).toList(), <int>[0x1101, 0x1300, 0x1100]);
      expect(session.pollLists().fast, <int>[0x1101]);
      expect(session.pollLists().slow, isEmpty);
    });

    // Acceleration test lists: speed every cycle, coolant by the clock, then back to the normal lists.
    test('timed coolant is read every five seconds between speed reads', () async {
      final MockTransport transport = _makeTransport();
      final SteppingTime time = SteppingTime(); // stands still until moved
      final ConsultIISession session = ConsultIISession(
        transport: transport,
        time: time,
        fastIDs: const <int>[0x1102],
        slowIDs: const <int>[],
        onceIDs: const <int>[],
      );
      session.start();
      expect(await waitFor(() => transport.sent.contains('2211021')), isTrue);

      session.setPollIDs(fast: const <int>[0x1102], slow: const <int>[], timed: const <int>[0x1101]);
      final int mark = transport.sent.length;
      int coolantReads() => transport.sent.skip(mark).where((String c) => c == '2211011').length;
      for (int expected = 1; expected <= 3; expected++) {
        expect(await waitFor(() => coolantReads() == expected), isTrue);
        time.move(4.9);
        final int early = transport.sent.length;
        expect(await waitFor(() => transport.sent.length >= early + 20), isTrue);
        expect(coolantReads(), expected); // not due yet: speed only
        if (expected < 3) time.move(0.2);
      }
      final ConsultIIRow coolant = session.snapshot().firstWhere((ConsultIIRow r) => r.id == 0x1101);
      expect(coolant.sampleCount, 3); // the app gets the value from the snapshot
      expect(transport.sent.skip(mark).toSet(), <String>{'2211021', '2211011'});

      session.setPollIDs(fast: const <int>[0x1201, 0x1102], slow: const <int>[0x1101, 0x1103]);
      final int restored = transport.sent.length;
      expect(await waitFor(() => transport.sent.length >= restored + 24), isTrue);
      await session.stop();
      final List<String> tail = transport.sent.skip(restored + 3).take(18).toList();
      // One slow id per 3-request cycle, alternating with voltage.
      expect(tail.where((String c) => c == '2211011').length, 3);
      expect(tail.toSet(), <String>{'2212011', '2211021', '2211011', '2211031'});
    });

    test('scripted init, retry, keep-alive and poll cadence', () async {
      final MockTransport transport = _makeTransport();
      // Live-screen style lists: every value id each cycle, static ids once.
      final List<int> all = <int>[...ConsultIICandidates.fastIDs, ...ConsultIICandidates.slowIDs];
      final ConsultIISession session = ConsultIISession(
        transport: transport,
        time: SteppingTime(),
        fastIDs: all,
        slowIDs: const <int>[],
        onceIDs: ConsultIICandidates.staticIDs,
      );
      final List<ConsultIIState> seen = <ConsultIIState>[];
      final StreamSubscription<ConsultIIState> collector = session.stateStream.listen(seen.add);

      session.start();
      const int pollTarget = 261; // cycles 0..5 (258) plus part of cycle 6
      expect(await waitFor(() => transport.sent.length >= _initCount + pollTarget), isTrue);
      await session.stop();
      expect(session.state, const ConsultIdle());

      final List<String> sent = transport.sent;
      expect(sent.take(_initCount).toList(), <String>[
        ...ConsultIISession.initCommands,
        '2212010401', '2212010401', 'ATWM221201', 'ATST64', //
      ]);
      expect(sent.contains('ATFI'), isFalse);
      for (final String c in sent) {
        expect(ConsultIISafety.isAllowed(c), isTrue, reason: c);
      }

      final List<String> expectedPoll = <String>[];
      for (int cycle = 0; cycle < 6; cycle++) {
        final List<int> ids = ConsultIISession.pollIDs(
          cycle: cycle,
          fast: all,
          slow: const <int>[],
          once: cycle == 0 ? ConsultIICandidates.staticIDs : const <int>[],
        );
        expectedPoll.addAll(ids.map(ConsultIISession.pollCommand));
      }
      expect(expectedPoll.length, 258); // 48 + 5 x 42
      expect(sent.skip(_initCount).take(258).toList(), expectedPoll);
      expect(expectedPoll.take(5).toList(), <String>['2212011', '2211011', '2211031', '2211021', '2212091']);

      final List<ConsultIIRow> rows = session.snapshot();
      final Map<int, ConsultIIRow> byID = <int, ConsultIIRow>{for (final ConsultIIRow r in rows) r.id: r};
      final ConsultIIRow? rpm = byID[0x1201];
      expect(rpm?.rawDecimal, 0x63);
      expect(rpm?.rawHex, '0063');
      expect(rpm?.candidateValue, 1237.5);
      expect(rpm?.status, 'ok');
      expect(rpm?.sampleCount ?? 0, greaterThanOrEqualTo(6));
      expect(rpm?.lastUpdate, isNotNull);
      expect(byID[0x1101]?.candidateValue, 86);
      expect(byID[0x1302]?.rawHex, '20BF');
      expect(byID[0x1302]?.candidateValue, isNull);
      expect(byID[0x1302]?.rawBinary, '0010 0000 1011 1111');
      expect(byID[0x1209]?.candidateValue, closeTo(13.31, 1e-9));
      expect(byID[0x1300]?.sampleCount, 1); // static: read once
      expect(byID[0x1100]?.status, 'rejected');
      expect(byID[0x1118]?.status, 'invalid');
      expect(byID[0x110D]?.status, 'no reply');
      expect(byID[0x110D]?.sampleCount, 0);
      expect(rows.map((ConsultIIRow r) => r.id).toList(), ConsultIICandidates.pollIDs);

      final String text = session.tableText();
      expect(text, startsWith('Consult II values'));
      expect(text, contains('verify on drive'));
      expect(text, contains('1201'));
      expect(text, contains('0010 0000 1011 1111'));

      await Future<void>.delayed(Duration.zero);
      await collector.cancel();
      expect(seen.first, const ConsultConnecting());
      expect(seen, contains(const ConsultRunning()));
      expect(seen.last, const ConsultIdle());
    });

    test('bus init fails three times', () async {
      final MockTransport transport = _makeTransport(startOK: false);
      final ConsultIISession session = ConsultIISession(transport: transport, time: SteppingTime());
      session.start();
      expect(await waitFor(() => session.state is ConsultFailed), isTrue);
      final List<String> sent = transport.sent;
      expect(sent.where((String c) => c == ConsultIISession.startRequest).length, 3);
      expect(sent.contains('ATWM221201'), isFalse);
      expect(sent.any((String c) => c.endsWith('1') && c.startsWith('22') && c.length == 7), isFalse);
    });

    test('open fails once, then the retry succeeds', () async {
      final MockTransport transport = _makeTransport();
      transport.failOpens(
        1,
        const TransportError(TransportErrorKind.openFailed, message: 'Peer removed pairing information'),
      );
      final ManualTimeSource time = ManualTimeSource();
      final ConsultIISession session = ConsultIISession(transport: transport, time: time);
      session.start();
      expect(await waitFor(() => session.state is ConsultRunning, time: time), isTrue);
      expect(transport.openCount, 2);
      await session.stop();
    });

    test('open always fails: reports the error and the elapsed time', () async {
      final MockTransport transport = _makeTransport();
      transport.failOpens(
        1000,
        const TransportError(TransportErrorKind.unavailable, unavailable: TransportUnavailable.unsupported),
      );
      final ManualTimeSource time = ManualTimeSource();
      final ConsultIISession session = ConsultIISession(transport: transport, time: time);
      session.start();
      expect(await waitFor(() => session.state is ConsultFailed, time: time), isTrue);
      final ConsultIIState state = session.state;
      final String text = state is ConsultFailed ? state.why : '';
      expect(text, contains('Could not open the adapter'));
      expect(text, contains('unsupported'));
      expect(text, contains('after'));
      expect(transport.openCount, 2);
      expect(transport.sent, isEmpty);
    });

    test('a started session reaches running and stops to idle', () async {
      final MockTransport transport = _makeTransport();
      final ConsultIISession session = ConsultIISession(transport: transport, time: SteppingTime());
      session.start();
      expect(await waitFor(() => session.state is ConsultRunning), isTrue);
      expect(transport.openCount, 1);
      await session.stop();
      expect(session.state, const ConsultIdle());
    });

    test('stop while waiting for a reply', () async {
      // Adapter goes silent after init: stop must still return promptly.
      final MockTransport transport = MockTransport((String cmd) {
        if (cmd == 'ATZ') return MockTransport.reply('ELM327 v2.3');
        if (cmd.startsWith('AT')) return MockTransport.reply('OK');
        if (cmd == ConsultIISession.startRequest) return MockTransport.reply('85FC10621201006A70');
        return null;
      });
      final ConsultIISession session = ConsultIISession(
        transport: transport,
        time: SteppingTime(), // the request timeout never fires
        requestTimeout: const Duration(seconds: 30),
      );
      session.start();
      expect(await waitFor(() => transport.sent.contains('2212011')), isTrue);
      await session.stop().timeout(const Duration(seconds: 5));
      expect(session.state, const ConsultIdle());
    });
  });
}
