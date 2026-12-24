// Scripted adapter and clock helpers for the session tests of part B (Swift: ELM327Tests/MockTransport.swift).

import 'dart:async';
import 'dart:typed_data';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';

/// Answers one command with chunks of bytes; null means silence.
typedef MockResponder = List<List<int>>? Function(String command);

class MockTransport implements OBDTransport {
  MockTransport([MockResponder? responder]) : _responder = responder;

  MockResponder? _responder;
  final StreamController<TransportState> _states = StreamController<TransportState>();
  final StreamController<Uint8List> _inbound = StreamController<Uint8List>();
  int _failuresLeft = 0;
  TransportError _failure = const TransportError(TransportErrorKind.notConnected);

  /// Every command sent, without the final carriage return.
  final List<String> sent = <String>[];
  int openCount = 0;

  /// The reply [text] as the adapter sends it, with the prompt.
  static List<List<int>> reply(String text) => <List<int>>['$text\r\r>'.codeUnits];

  void setResponder(MockResponder responder) => _responder = responder;

  /// The next [count] calls of [open] throw [error].
  void failOpens(int count, TransportError error) {
    _failuresLeft = count;
    _failure = error;
  }

  void inject(String text) => _inbound.add(Uint8List.fromList(text.codeUnits));

  @override
  Stream<TransportState> get states => _states.stream;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  @override
  Future<void> open() async {
    openCount += 1;
    if (_failuresLeft > 0) {
      _failuresLeft -= 1;
      throw _failure;
    }
    _states.add(const TransportConnected('Mock'));
  }

  @override
  Future<void> close() async {
    _states.add(const TransportIdle());
  }

  @override
  Future<void> send(List<int> bytes) async {
    // One turn of the event loop, so that a poll loop never starves the test.
    await Future<void>.delayed(Duration.zero);
    final String command = String.fromCharCodes(bytes).trim();
    sent.add(command);
    final List<List<int>>? chunks = _responder?.call(command);
    if (chunks == null) return;
    for (final List<int> chunk in chunks) {
      _inbound.add(Uint8List.fromList(chunk));
    }
  }
}

/// `now()` moves only when told to; sleeps never end by themselves, only by cancelling.
class SteppingTime implements TimeSource {
  DateTime _date = DateTime.fromMillisecondsSinceEpoch(1800000000000, isUtc: true);

  /// Requests noted by [request], with the time at which each was sent.
  final List<(DateTime, String)> requests = <(DateTime, String)>[];

  void move(double seconds) => _date = _date.addingTimeInterval(seconds);

  /// Notes a request and lets it take 0.1 s.
  void request(String command) {
    requests.add((_date, command));
    move(0.1);
  }

  @override
  DateTime now() => _date;

  @override
  Future<void> sleep(Duration duration, {CancelToken? cancel}) {
    final Completer<void> completer = Completer<void>();
    cancel?.onCancel(() {
      if (!completer.isCompleted) completer.completeError(const CancelledException());
    });
    return completer.future;
  }
}

/// Runs the event loop until [condition] holds. With [time], also moves that clock by 0.1 s every 10 turns.
Future<bool> waitFor(bool Function() condition, {ManualTimeSource? time, int maxTurns = 20000}) async {
  for (int turn = 1; turn <= maxTurns; turn++) {
    if (condition()) return true;
    await Future<void>.delayed(Duration.zero);
    if (time != null && turn % 10 == 0) {
      await time.advance(by: const Duration(milliseconds: 100));
    }
  }
  return condition();
}
