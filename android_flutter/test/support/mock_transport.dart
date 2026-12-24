// Test helpers for the ELM327 client and session tests (Swift: ELM327Tests/MockTransport.swift).
// The scripted adapter itself is shared with the Consult II tests.

import 'dart:async';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mock_transport_b.dart';

export 'mock_transport_b.dart' show MockResponder, MockTransport;

/// Collects log entries.
class LogBox implements LogSink {
  final List<LogEntry> entries = <LogEntry>[];

  List<String> get messages => <String>[for (final LogEntry entry in entries) entry.message];

  @override
  void log(LogEntry entry) => entries.add(entry);
}

/// Lets the event queue run for [turns] rounds.
Future<void> turnEventLoop([int turns = 3]) async {
  for (int turn = 0; turn < turns; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Moves [time] in small steps until [until] holds or [seconds] have passed.
Future<void> pump(
  ManualTimeSource time, {
  required double seconds,
  double step = 0.1,
  bool Function()? until,
}) async {
  final int rounds = (seconds / step).ceil();
  for (int round = 0; round < rounds; round++) {
    await turnEventLoop();
    if (until != null && until()) return;
    await time.advance(by: durationFromSeconds(step));
  }
  await turnEventLoop();
}

/// Runs a session on [time]: lets it settle, then jumps to the next deadline, at most [maxJump] ahead.
/// Fails the test when the work does not end within the caps, instead of hanging.
Future<void> pumpSession(
  ManualTimeSource time,
  MockTransport transport, {
  required double seconds,
  double step = 0.05,
  double maxJump = 0.5,
  bool Function()? until,
}) async {
  final DateTime start = time.now();
  int rounds = 0;
  while (time.now().timeIntervalSince(start) < seconds) {
    rounds += 1;
    if (rounds > 20000) {
      fail('pumpSession: 20000 rounds without reaching $seconds s');
    }
    int sent = -1;
    int sleepers = -1;
    for (int turn = 0; turn < 10; turn++) {
      await turnEventLoop();
      if (transport.sent.length == sent && time.pendingSleepers == sleepers) break;
      sent = transport.sent.length;
      sleepers = time.pendingSleepers;
    }
    if (until != null && until()) return;
    final double? jumped = await time.advanceToNextDeadline(cap: maxJump);
    if (jumped == null || jumped <= 0) {
      await time.advance(by: durationFromSeconds(step));
    }
  }
  await turnEventLoop();
}
