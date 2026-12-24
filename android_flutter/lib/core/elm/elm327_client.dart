// elm327_client.dart. One request in flight, always (Swift: ELM327/ELM327Client.swift).

import 'dart:async';
import 'dart:convert';

import '../interfaces.dart';
import 'elm_result.dart';
import 'response_accumulator.dart';
import 'response_parser.dart';

/// A parsed response with the raw text (without the '>' prompt).
class ELMReply extends Value {
  const ELMReply({required this.raw, required this.response});

  final String raw;
  final ELMResponse response;

  @override
  List<Object?> get props => [raw, response];
}

sealed class _Outcome {
  const _Outcome();
}

class _Answer extends _Outcome {
  const _Answer(this.raw);

  final String raw;
}

class _TimedOut extends _Outcome {
  const _TimedOut();
}

class _Closed extends _Outcome {
  const _Closed();
}

/// Rules: clear the accumulator before each send; append "\r"; retry STOPPED once; on timeout wait up
/// to 1 s for a late '>' and discard it. Late or mismatched responses never answer the next request.
///
/// The client does not listen to the transport itself (single stream): the owner feeds [receive].
class ELM327Client {
  ELM327Client({
    required OBDTransport transport,
    required TimeSource time,
    required LogSink log,
  })  : _transport = transport,
        _time = time,
        _log = log;

  final OBDTransport _transport;
  final TimeSource _time;
  final LogSink _log;
  final ResponseAccumulator _accumulator = ResponseAccumulator();

  // One-request-at-a-time gate, first come first served.
  bool _busy = false;
  final List<Completer<void>> _gate = <Completer<void>>[];

  // Response delivery.
  final List<String> _completed = <String>[];
  Completer<_Outcome>? _waiter;
  bool _linkClosed = false;

  /// Sends one command and waits for its response. Throws [ELMError].
  Future<ELMResponse> send(String command, {required Duration timeout}) async {
    final result = await request(command, timeout: timeout);
    return switch (result) {
      ELMSuccess<ELMReply>(:final value) => value.response,
      ELMFailure<ELMReply>(:final error) => throw error,
    };
  }

  Future<ELMResult<ELMReply>> request(String command, {required Duration timeout}) async {
    await _acquire();
    try {
      var stoppedCount = 0;
      while (true) {
        final result = await _attempt(command, timeout);
        if (result is ELMSuccess<ELMReply> && result.value.response is ELMStopped) {
          stoppedCount += 1;
          if (stoppedCount >= 2) {
            return const ELMFailure<ELMReply>(ELMError(ELMErrorKind.stoppedTwice));
          }
          _note('STOPPED, retrying once');
          continue;
        }
        return result;
      }
    } finally {
      _release();
    }
  }

  /// Feeds bytes received from the transport.
  void receive(List<int> bytes) {
    for (final raw in _accumulator.append(bytes)) {
      if (!_busy) continue; // nothing in flight: a stray response is dropped
      if (raw.trim().isEmpty) continue;
      if (!_resolve(_Answer(raw))) _completed.add(raw);
    }
  }

  /// The link is gone: the pending request fails with disconnected, as do new ones until [reset].
  void abort() {
    _linkClosed = true;
    _resolve(const _Closed());
  }

  /// Clears buffers and re-arms the client after a (re)connect.
  void reset() {
    _linkClosed = false;
    _accumulator.reset();
    _completed.clear();
  }

  bool _resolve(_Outcome outcome) {
    final waiter = _waiter;
    if (waiter == null) return false;
    _waiter = null;
    waiter.complete(outcome);
    return true;
  }

  Future<void> _acquire() async {
    if (!_busy) {
      _busy = true;
      return;
    }
    final turn = Completer<void>();
    _gate.add(turn);
    await turn.future;
  }

  void _release() {
    if (_gate.isEmpty) {
      _busy = false;
    } else {
      _gate.removeAt(0).complete();
    }
  }

  Future<ELMResult<ELMReply>> _attempt(String command, Duration timeout) async {
    const disconnected = ELMFailure<ELMReply>(ELMError(ELMErrorKind.disconnected));
    if (_linkClosed) return disconnected;
    _completed.clear();
    _accumulator.reset();
    _note('> $command');
    final error = await _write(ascii.encode('${_asciiOnly(command)}\r'));
    if (error != null) {
      if (error.kind == TransportErrorKind.notConnected ||
          error.kind == TransportErrorKind.cancelled) {
        return disconnected;
      }
      return ELMFailure<ELMReply>(ELMError(ELMErrorKind.transport, error));
    }

    final deadline = _time.now().add(timeout);
    while (true) {
      final remaining = deadline.difference(_time.now());
      if (remaining <= Duration.zero) return _timedOut(command);
      final outcome = await _wait(remaining);
      switch (outcome) {
        case _Closed():
          return disconnected;
        case _TimedOut():
          return _timedOut(command);
        case _Answer(:final raw):
          final parsed = ResponseParser.parse(raw, command: command);
          final shown = const LineSplitter()
              .convert(raw)
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .join(' | ');
          if (parsed == const ELMErrorResponse(ResponseParser.mismatchMessage)) {
            _note('< (ignored, does not answer $command) $shown');
            continue;
          }
          _note('< $shown');
          return ELMSuccess<ELMReply>(ELMReply(raw: raw, response: parsed));
      }
    }
  }

  Future<ELMResult<ELMReply>> _timedOut(String command) async {
    _note('timeout waiting for $command', level: LogLevel.warning);
    // Give a late '>' up to 1 s to arrive so it cannot be attributed to the next request.
    final lateReply = await _wait(const Duration(seconds: 1));
    _accumulator.reset();
    _completed.clear();
    return ELMFailure<ELMReply>(
      ELMError(lateReply is _Closed ? ELMErrorKind.disconnected : ELMErrorKind.timeout),
    );
  }

  Future<TransportError?> _write(List<int> bytes) async {
    try {
      await _transport.send(bytes);
      return null;
    } on TransportError catch (error) {
      return error;
    } on Object {
      return const TransportError(TransportErrorKind.notConnected);
    }
  }

  Future<_Outcome> _wait(Duration timeout) async {
    if (_completed.isNotEmpty) return _Answer(_completed.removeAt(0));
    if (_linkClosed) return const _Closed();
    final waiter = Completer<_Outcome>();
    _waiter = waiter;
    final cancel = CancelToken();
    unawaited(_startTimer(waiter, timeout, cancel));
    final outcome = await waiter.future;
    cancel.cancel();
    return outcome;
  }

  Future<void> _startTimer(
    Completer<_Outcome> waiter,
    Duration timeout,
    CancelToken cancel,
  ) async {
    try {
      await _time.sleep(timeout, cancel: cancel);
    } on CancelledException {
      return;
    }
    if (identical(_waiter, waiter)) _resolve(const _TimedOut());
  }

  static String _asciiOnly(String command) => command.replaceAll(RegExp(r'[^\x20-\x7E]'), '');

  void _note(String message, {LogLevel level = LogLevel.debug}) {
    _log.log(LogEntry(_time.now(), level, LogCategory.elm, message));
  }
}
