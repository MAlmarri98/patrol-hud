// transport_support.dart. Small pieces shared by the Bluetooth LE and Classic transports.

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../core/interfaces.dart';
import 'ble_link.dart';

const TransportError notConnectedError =
    TransportError(TransportErrorKind.notConnected);

const TransportError cancelledError =
    TransportError(TransportErrorKind.cancelled);

const TransportError noAdapterError = TransportError(
  TransportErrorKind.unavailable,
  unavailable: TransportUnavailable.noAdapterSelected,
);

/// Wait before connect attempt number [failures] + 1.
Duration reconnectDelay(int failures) =>
    Duration(seconds: min(1 << min(failures, 5), 30));

/// Short text for the log and the connection banner.
String errorText(Object error) {
  if (error is PlatformException) return error.message ?? error.code;
  if (error is TransportError) return error.message ?? error.kind.name;
  if (error is TimeoutException) return 'Timed out';
  return error.toString();
}

/// The link went away; the retry loop goes on.
class LinkLost implements Exception {
  const LinkLost([this.reason]);

  final String? reason;
}

/// Trying again would not help; the retry loop ends and open() throws [error].
class StopConnecting implements Exception {
  const StopConnecting(this.error, this.state);

  StopConnecting.failed(String reason)
      : error = TransportError(TransportErrorKind.openFailed, message: reason),
        state = TransportDisconnected(reason);

  StopConnecting.unavailable(TransportUnavailable why)
      : error =
            TransportError(TransportErrorKind.unavailable, unavailable: why),
        state = TransportIsUnavailable(why);

  final TransportError error;
  final TransportState state;
}

/// One physical link: ends once, and fails every write that is still waiting.
class LinkSession {
  final Completer<String?> _lost = Completer<String?>();
  final Set<Completer<void>> _pending = <Completer<void>>{};
  Future<void> _tail = Future<void>.value();
  bool ready = false;

  /// The loss was already reported (Bluetooth switched off).
  bool quiet = false;

  /// Completes with the reason when the link is gone.
  Future<String?> get lost => _lost.future;
  bool get isLost => _lost.isCompleted;

  void drop([String? reason]) {
    ready = false;
    if (_lost.isCompleted) return;
    _lost.complete(reason);
    final waiting = List<Completer<void>>.of(_pending);
    _pending.clear();
    for (final completer in waiting) {
      if (!completer.isCompleted) completer.completeError(notConnectedError);
    }
  }

  /// [work], or [LinkLost] as soon as the link is gone. For the connect phase only.
  Future<T> guard<T>(Future<T> work) => Future.any<T>(<Future<T>>[
        work,
        lost.then<T>((reason) => throw LinkLost(reason)),
      ]);

  /// Runs [write] after all earlier ones. Errors become notConnected or writeFailed.
  Future<void> enqueue(Future<void> Function() write) {
    final completer = Completer<void>();
    _pending.add(completer);
    _tail = _tail.then((_) async {
      if (completer.isCompleted) return;
      try {
        if (!ready) throw notConnectedError;
        await write();
        if (!completer.isCompleted) completer.complete();
      } on TransportError catch (error) {
        if (!completer.isCompleted) completer.completeError(error);
      } catch (error) {
        if (!completer.isCompleted) {
          completer.completeError(
            TransportError(
              TransportErrorKind.writeFailed,
              message: errorText(error),
            ),
          );
        }
      } finally {
        _pending.remove(completer);
      }
    });
    return completer.future;
  }
}

/// The retry loop, the open() waiter, Bluetooth on/off and the two streams. Subclasses do one
/// connect attempt.
abstract class RetryingTransport implements OBDTransport {
  RetryingTransport({
    required this.adapter,
    required this.time,
    required this.radio,
    required this.onResolved,
    required this.mayConnect,
    this.beforeOpen,
  });

  /// How long close() waits for the connect loop to finish.
  static const Duration _closeLimit = Duration(seconds: 3);

  final AdapterRecord? adapter;
  final TimeSource time;
  final BleRadio radio;
  final void Function(AdapterRecord resolved) onResolved;

  /// Asks for the Bluetooth permission when needed.
  final Future<bool> Function() mayConnect;

  /// Runs before connecting, for example to end a scan.
  final Future<void> Function()? beforeOpen;

  final StreamController<TransportState> _states =
      StreamController<TransportState>();
  final StreamController<Uint8List> _inbound = StreamController<Uint8List>();
  StreamSubscription<BleRadioState>? _radioChanges;
  Completer<void>? _radioChanged;
  BleRadioState _radioState = BleRadioState.unknown;
  bool _reportedOff = false;
  Completer<void>? _waiter;
  CancelToken? _cancel;
  Future<void>? _loop;
  LinkSession? _session;
  int _failures = 0;

  /// The current link, or null.
  LinkSession? get session => _session;

  @override
  Stream<TransportState> get states => _states.stream;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  void emit(TransportState state) {
    if (!_states.isClosed) _states.add(state);
  }

  void deliver(Uint8List bytes) {
    if (bytes.isNotEmpty && !_inbound.isClosed) _inbound.add(bytes);
  }

  /// Connects [session] and calls [markReady]. Throws LinkLost to retry, StopConnecting to end.
  Future<void> connect(AdapterRecord adapter, LinkSession session);

  /// Ends the physical link. Never throws.
  Future<void> release(AdapterRecord adapter);

  void markReady(LinkSession session, AdapterRecord resolved) {
    if (session.isLost) throw const LinkLost();
    session.ready = true;
    _failures = 0;
    onResolved(resolved);
    emit(TransportConnected(resolved.name));
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  /// Waits [duration], or until [until] completes; throws LinkLost when the link goes first.
  Future<void> pause(
    LinkSession session,
    Duration duration, {
    Future<void>? until,
  }) async {
    final timer = CancelToken();
    try {
      await session.guard<void>(
        Future.any<void>(<Future<void>>[
          time.sleep(duration, cancel: timer),
          if (until != null) until,
        ]),
      );
    } finally {
      timer.cancel();
    }
  }

  @override
  Future<void> open() {
    final record = adapter;
    if (record == null) return Future<void>.error(noAdapterError);
    if (_session?.ready ?? false) return Future<void>.value();
    _failWaiter(cancelledError);
    final waiter = Completer<void>();
    _waiter = waiter;
    _failures = 0;
    emit(const TransportConnecting());
    if (_cancel == null) {
      final cancel = CancelToken();
      _cancel = cancel;
      _loop = _run(record, cancel, _loop);
    }
    return waiter.future;
  }

  @override
  Future<void> close() async {
    final cancel = _cancel;
    final loop = _loop;
    final record = adapter;
    _cancel = null;
    cancel?.cancel();
    _session?.drop();
    _wakeRadioWaiter();
    _failWaiter(cancelledError);
    emit(const TransportIdle());
    if (cancel == null || record == null || loop == null) return;
    // The loop releases the link itself.
    final limit = CancelToken();
    await Future.any<void>(
      <Future<void>>[loop, time.sleep(_closeLimit, cancel: limit)],
    );
    limit.cancel();
  }

  void _failWaiter(TransportError error) {
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.completeError(error);
  }

  void _stop(CancelToken cancel, StopConnecting stop) {
    if (cancel.isCancelled) return;
    _cancel = null;
    _failWaiter(stop.error);
    emit(stop.state);
  }

  Future<void> _run(
    AdapterRecord record,
    CancelToken cancel,
    Future<void>? previous,
  ) async {
    if (previous != null) await previous;
    try {
      cancel.throwIfCancelled();
      final before = beforeOpen;
      if (before != null) await before();
      if (!await mayConnect()) {
        throw StopConnecting.unavailable(TransportUnavailable.unauthorized);
      }
      cancel.throwIfCancelled();
      _reportedOff = false;
      _radioChanges = radio.radioChanges.listen(_onRadio);
      _radioState = await radio.radioState();
      while (true) {
        cancel.throwIfCancelled();
        await _waitForRadio(cancel);
        await _attempt(record, cancel);
      }
    } on CancelledException {
      // close() was called; it reports the state.
    } on StopConnecting catch (stop) {
      _stop(cancel, stop);
    } catch (error) {
      _stop(cancel, StopConnecting.failed(errorText(error)));
    }
    final changes = _radioChanges;
    _radioChanges = null;
    if (changes != null) unawaited(changes.cancel());
  }

  void _onRadio(BleRadioState state) {
    _radioState = state;
    if (state == BleRadioState.off) {
      _reportOff();
      final session = _session;
      if (session != null) {
        session.quiet = true;
        session.drop();
      }
    }
    _wakeRadioWaiter();
  }

  void _wakeRadioWaiter() {
    final waiting = _radioChanged;
    _radioChanged = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  void _reportOff() {
    if (_reportedOff) return;
    _reportedOff = true;
    emit(const TransportIsUnavailable(TransportUnavailable.bluetoothOff));
  }

  Future<void> _waitForRadio(CancelToken cancel) async {
    while (_radioState == BleRadioState.off) {
      _reportOff();
      final waiting = Completer<void>();
      _radioChanged = waiting;
      await waiting.future;
      cancel.throwIfCancelled();
    }
    if (_radioState == BleRadioState.unauthorized) {
      throw StopConnecting.unavailable(TransportUnavailable.unauthorized);
    }
    if (_radioState == BleRadioState.unsupported) {
      throw StopConnecting.unavailable(TransportUnavailable.unsupported);
    }
    if (_reportedOff) {
      _reportedOff = false;
      emit(const TransportConnecting());
    }
  }

  Future<void> _attempt(AdapterRecord record, CancelToken cancel) async {
    final session = LinkSession();
    _session = session;
    String? reason;
    var wasReady = false;
    try {
      await connect(record, session);
      wasReady = true;
      reason = await session.lost;
    } on LinkLost catch (lost) {
      reason = lost.reason;
    } finally {
      session.drop();
      if (identical(_session, session)) _session = null;
      await release(record);
    }
    cancel.throwIfCancelled();
    if (session.quiet) return;
    emit(TransportDisconnected(reason));
    if (wasReady) emit(const TransportConnecting());
    _failures += 1;
    await time.sleep(reconnectDelay(_failures), cancel: cancel);
  }
}
