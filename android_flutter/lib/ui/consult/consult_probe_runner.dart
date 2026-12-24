// Runs the read-only Consult II probe script on its own adapter link.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/elm/consult_probe.dart';
import '../../core/elm/response_accumulator.dart';
import '../../core/interfaces.dart';
import 'transport_error_text.dart';

class ConsultProbeRunner extends ChangeNotifier {
  static const double hardCapSeconds = 150;
  static const Duration _openLimit = Duration(seconds: 20);
  static const Duration _pollGap = Duration(milliseconds: 40);

  final List<ProbeLogEntry> _entries = <ProbeLogEntry>[];
  final List<String> _inbox = <String>[];
  ResponseAccumulator _accumulator = ResponseAccumulator();
  bool _isRunning = false;
  String _progress = '';
  double _elapsed = 0;
  String _outcome = '';
  DateTime? _startedAt;
  TimeSource? _time;
  CancelToken? _cancel;
  bool _iiaDirty = false;
  bool _disposed = false;

  List<ProbeLogEntry> get entries => _entries;
  bool get isRunning => _isRunning;
  String get progress => _progress;
  double get elapsed => _elapsed;
  String get outcome => _outcome;

  String get report {
    final DateTime? startedAt = _startedAt;
    if (startedAt == null) return '';
    return ProbeLogFormatter.format(
      entries: _entries,
      startedAt: startedAt,
      totalSeconds: _elapsed,
      outcome: _outcome.isEmpty ? 'in progress' : _outcome,
    );
  }

  void start(AppController app) {
    if (_isRunning) return;
    final CancelToken cancel = CancelToken();
    _cancel = cancel;
    final TimeSource time = app.services.time;
    _time = time;
    _startedAt = time.now();
    _entries.clear();
    _outcome = '';
    _elapsed = 0;
    _progress = 'Starting';
    _iiaDirty = false;
    _isRunning = true;
    _changed();
    unawaited(_run(app, time, cancel));
  }

  void cancel() => _cancel?.cancel();

  Future<void> _run(
    AppController app,
    TimeSource time,
    CancelToken cancel,
  ) async {
    // Blocks every normal session start while the probe holds the adapter.
    app.beginDiagnosticsOwnership();
    String result;
    try {
      result = await _execute(app, time, cancel);
    } on Object catch (error) {
      result = cancel.isCancelled ? 'Cancelled' : 'Failed: $error';
    } finally {
      app.endDiagnosticsOwnership();
    }
    _outcome = result;
    _progress = 'Finished';
    _isRunning = false;
    _note('Finished: $result');
  }

  Future<String> _execute(
    AppController app,
    TimeSource time,
    CancelToken cancel,
  ) async {
    final AdapterRecord? adapter = app.settings.adapter;
    if (app.settings.transport is! BluetoothTransport || adapter == null) {
      return 'No Bluetooth adapter selected (demo mode cannot be probed)';
    }
    _note('Stopping normal OBD session');
    await app.stopSessionAndWait();
    if (cancel.isCancelled) return 'Cancelled';

    final OBDTransport transport =
        app.services.transports.create(adapter, onResolved: (_) {});
    _accumulator = ResponseAccumulator();
    _inbox.clear();
    final StreamSubscription<Uint8List> reader = transport.inbound.listen(
      (Uint8List bytes) => _inbox.addAll(_accumulator.append(bytes)),
    );
    try {
      _setProgress('Connecting to adapter');
      final String? failure =
          await _open(transport, adapter.name, time, cancel);
      if (cancel.isCancelled) return 'Cancelled';
      if (failure != null) return failure;
      final String result = await _runBlocks(transport, time, cancel);
      if (_iiaDirty) {
        _note('Restoring ATIIA33');
        await _exchange(
          transport,
          time,
          cancel,
          ProbeScript.restoreIIA,
          ProbeScript.normalTimeout,
        );
      }
      return result;
    } finally {
      unawaited(reader.cancel());
      await transport.close();
    }
  }

  /// Two attempts. Null when open, otherwise the text to show.
  Future<String?> _open(
    OBDTransport transport,
    String name,
    TimeSource time,
    CancelToken cancel,
  ) async {
    String? failure = 'Could not open the adapter';
    for (int attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) {
        await transport.close();
        _note('Retrying open in 2 s');
        await _pause(time, const Duration(seconds: 2), cancel);
      }
      if (cancel.isCancelled) break;
      _note('Opening adapter $name');
      final DateTime started = time.now();
      final TransportError? error = await _openOnce(transport, time, cancel);
      if (cancel.isCancelled) break;
      if (error == null) return null;
      final double seconds = _seconds(started, time.now());
      failure = 'Could not open the adapter: ${transportErrorText(error)} '
          'after ${seconds.toStringAsFixed(1)} s';
      _note(failure);
    }
    return failure;
  }

  static Future<TransportError?> _openOnce(
    OBDTransport transport,
    TimeSource time,
    CancelToken cancel,
  ) async {
    final Completer<TransportError?> done = Completer<TransportError?>();
    void finish(TransportError? error) {
      if (!done.isCompleted) done.complete(error);
    }

    Future<void> open() async {
      try {
        await transport.open();
        finish(null);
      } on TransportError catch (error) {
        finish(error);
      } on Object {
        finish(const TransportError(TransportErrorKind.notConnected));
      }
    }

    final CancelToken limit = CancelToken();
    Future<void> watch() async {
      try {
        await time.sleep(_openLimit, cancel: limit);
        finish(
          const TransportError(
            TransportErrorKind.openFailed,
            message: 'timed out',
          ),
        );
      } on CancelledException {
        // The open finished first.
      }
    }

    final void Function() remove = cancel.onCancel(
      () => finish(const TransportError(TransportErrorKind.cancelled)),
    );
    unawaited(open());
    unawaited(watch());
    final TransportError? result = await done.future;
    limit.cancel();
    remove();
    return result;
  }

  Future<String> _runBlocks(
    OBDTransport transport,
    TimeSource time,
    CancelToken cancel,
  ) async {
    final int total = ProbeScript.totalSteps;
    int step = 0;
    for (final ProbeBlock block in ProbeScript.blocks()) {
      _note('Block: ${block.title}');
      final ProbeBlockTracker tracker =
          ProbeBlockTracker(stopOnNoData: block.stopOnNoData);
      bool skipping = false;
      for (final ProbeStep s in block.steps) {
        step += 1;
        if (skipping && s.isRequest) continue;
        if (cancel.isCancelled) return 'Cancelled';
        if (_sinceStart() > hardCapSeconds) {
          return 'Stopped at the overall time limit';
        }
        _setProgress('Step $step of $total: ${block.title}, ${s.command}');
        if (s.command.startsWith('ATIIA')) {
          _iiaDirty = !s.command.endsWith('33');
        }
        final String? raw =
            await _exchange(transport, time, cancel, s.command, s.timeout);
        if (s.command == 'ATZ' && raw == null) {
          return cancel.isCancelled
              ? 'Cancelled'
              : 'Adapter did not answer ATZ';
        }
        if (!s.isRequest) continue;
        if (raw != null &&
            ProbeReply.classify(request: s.command, raw: raw)
                is ProbePositive) {
          _note('POSITIVE reply to ${s.command}');
          if (s.isConsultRequest) {
            return 'Positive reply to ${s.command} (${block.title})';
          }
        }
        if (tracker.record(raw: raw)) {
          _note('Skipping the rest of this block');
          skipping = true;
        }
      }
    }
    return 'Finished, no positive Consult reply';
  }

  /// Sends one safety-checked command and waits for the reply. Null on
  /// refusal, send failure or timeout.
  Future<String?> _exchange(
    OBDTransport transport,
    TimeSource time,
    CancelToken cancel,
    String command,
    double timeout,
  ) async {
    final String text;
    switch (ProbeSafety.validate(command)) {
      case ProbeRefused(reason: final ProbeRejection reason):
        _note('BLOCKED by probe safety filter: $command ($reason)');
        return null;
      case ProbeAllowed(command: final String normalised):
        text = normalised;
    }
    _inbox.clear();
    _accumulator = ResponseAccumulator();
    _add(ProbeLogKind.tx, text);
    try {
      await transport.send(ascii.encode('$text\r'));
    } on Object catch (error) {
      _note(
        'Send failed: '
        '${error is TransportError ? transportErrorText(error) : error}',
      );
      return null;
    }
    final DateTime sent = time.now();
    while (!cancel.isCancelled && _seconds(sent, time.now()) < timeout) {
      if (_inbox.isNotEmpty) {
        final String raw = _inbox.removeAt(0);
        final String shown = const LineSplitter()
            .convert(raw)
            .where((String line) => line.isNotEmpty)
            .join(' | ');
        _add(ProbeLogKind.rx, shown.isEmpty ? '(empty)' : shown);
        return raw;
      }
      await _pause(time, _pollGap, cancel);
    }
    if (!cancel.isCancelled) {
      _note('(timeout, no reply after ${timeout.toStringAsFixed(0)} s)');
    }
    return null;
  }

  static Future<void> _pause(
    TimeSource time,
    Duration duration,
    CancelToken cancel,
  ) async {
    try {
      await time.sleep(duration, cancel: cancel);
    } on CancelledException {
      // The caller checks the token.
    }
  }

  static double _seconds(DateTime from, DateTime to) =>
      to.difference(from).inMicroseconds / 1e6;

  double _sinceStart() {
    final DateTime? started = _startedAt;
    final DateTime? now = _time?.now();
    return started == null || now == null ? 0 : _seconds(started, now);
  }

  void _setProgress(String text) {
    _progress = text;
    _changed();
  }

  void _note(String text) => _add(ProbeLogKind.note, text);

  void _add(ProbeLogKind kind, String text) {
    _elapsed = _sinceStart();
    _entries.add(ProbeLogEntry(kind: kind, offset: _elapsed, text: text));
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}
