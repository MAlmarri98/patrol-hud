// Page 2 graph reads on the Patrol, counted over 60 s of a clock that each request moves by 0.1 s
// (Swift: ELM327Tests/ConsultBackgroundPollTests.swift).

import 'package:app/core/elm/consult_ii_live.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/consult_replies.dart';
import '../support/mock_transport_b.dart';

const List<int> _fast = <int>[0x1201, 0x1102];
const List<int> _slow = <int>[0x1101, 0x1103];
final List<int> _twelve = List<int>.generate(12, (int i) => 0x1210 + i);

String _command(int id) => '22${id.toRadixString(16).padLeft(4, '0').toUpperCase()}1';

MockTransport _transport(
  SteppingTime time, {
  Set<String> rejecting = const <String>{},
  Set<String> silent = const <String>{},
}) {
  bool started = false;
  return MockTransport((String cmd) {
    if (cmd == 'ATZ') return MockTransport.reply('ELM327 v2.3');
    if (cmd.startsWith('AT')) return MockTransport.reply('OK');
    if (cmd == ConsultIISession.startRequest && !started) {
      started = true;
      return MockTransport.reply('BUS INIT: OK\r85FC10621201006A70');
    }
    time.request(cmd);
    if (rejecting.contains(cmd)) return MockTransport.reply('83FC107F221242');
    if (silent.contains(cmd)) return MockTransport.reply('NO DATA');
    return MockTransport.reply(consultGenericReply(cmd));
  });
}

/// Requests sent in 60 s after the background list was set.
Future<List<String>> _minute(List<int> background, {bool resend = false}) async {
  final SteppingTime time = SteppingTime();
  final ConsultIISession session = ConsultIISession(
    transport: _transport(time),
    time: time,
    fastIDs: _fast,
    slowIDs: _slow,
    onceIDs: const <int>[],
  );
  session.setPollIDs(fast: _fast, slow: _slow, background: background);
  session.start();
  final DateTime start = time.now();
  final bool done = await waitFor(() {
    if (resend) session.setPollIDs(fast: _fast, slow: _slow, background: background);
    return time.now().timeIntervalSince(start) >= 61;
  });
  await session.stop();
  expect(done, isTrue);
  return <String>[
    for (final (DateTime date, String command) in time.requests)
      if (date.timeIntervalSince(start) < 60) command,
  ];
}

void main() {
  for (final (int ids, int expected) in <(int, int)>[(1, 6), (3, 18), (12, 30)]) {
    test('reads per minute with $ids background ids', () async {
      final List<int> list = _twelve.take(ids).toList();
      final Set<String> names = list.map(_command).toSet();
      final List<String> sent = await _minute(list);
      final int reads = sent.where(names.contains).length;
      expect((reads - expected).abs(), lessThanOrEqualTo(1));
      expect(reads, lessThanOrEqualTo(30));
      // Never two in one cycle.
      for (int i = 1; i < sent.length; i++) {
        expect(names.contains(sent[i - 1]) && names.contains(sent[i]), isFalse);
      }
      // Every id gets its turn.
      expect(sent.where(names.contains).toSet(), names);
    });
  }

  test('no graphs means no extra requests', () async {
    final List<String> sent = await _minute(const <int>[]);
    expect(sent.toSet(), <int>[..._fast, ..._slow].map(_command).toSet());
  });

  test('sending the same list again adds no reads', () async {
    final List<String> sent = await _minute(const <int>[0x1210], resend: true);
    final int reads = sent.where((String c) => c == _command(0x1210)).length;
    expect((reads - 6).abs(), lessThanOrEqualTo(1));
  });

  test('refused ids', () async {
    final SteppingTime time = SteppingTime();
    final ConsultSession session = ConsultIISession(
      transport: _transport(time, rejecting: <String>{'2212101'}, silent: <String>{'2212111'}),
      time: time,
      fastIDs: const <int>[0x1201],
      slowIDs: const <int>[0x1210, 0x1211, 0x1101],
      onceIDs: const <int>[],
    );
    session.start();
    expect(await waitFor(() => deepEquals(session.refusedIDs(), <int>{0x1210, 0x1211})), isTrue);
    expect(await waitFor(() => session.requestRate() != null), isTrue);
    await session.stop();
  });
}
