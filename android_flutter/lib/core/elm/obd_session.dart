// obd_session.dart. Standard OBD-II session: connect, negotiate, discover, poll, reconnect
// (Swift: ELM327/OBDSession.swift and SessionTypes.swift). Read-only except the guarded clear-codes flow.

import 'dart:async';

import '../interfaces.dart';
import '../pid/core_types.dart';
import '../pid/custom_pid.dart';
import '../pid/dtc.dart';
import '../pid/metric_spec.dart';
import '../pid/supported_pids.dart';
import 'backoff_policy.dart';
import 'clear_dtc_guard.dart';
import 'elm327_client.dart';
import 'elm_result.dart';
import 'negotiation_machine.dart';
import 'obd_protocol.dart';
import 'poll_scheduler.dart';
import 'raw_command_policy.dart';
import 'response_parser.dart';
import 'sample_rate_meter.dart';

extension SessionSettingsInitialProtocol on SessionSettings {
  /// The protocol the first negotiation attempt starts with: the one that worked this session, else the
  /// remembered one (unless forgotten), else the preferred hint. null = plain ATSP0 auto.
  OBDProtocol? initialProtocol({
    required OBDProtocol? current,
    required bool rememberedForgotten,
  }) {
    if (rememberedForgotten) return null;
    if (current != null) return current;
    final remembered = rememberedProtocol;
    if (remembered != null && remembered != OBDProtocol.auto) return remembered;
    final preferred = preferredProtocol;
    if (preferred != null && preferred != OBDProtocol.auto) return preferred;
    return remembered;
  }
}

class _EventLogSink implements LogSink {
  _EventLogSink(this._events);

  final StreamController<SessionEvent> _events;

  @override
  void log(LogEntry entry) {
    if (!_events.isClosed) _events.add(LogEvent(entry));
  }
}

// Jobs: work queued between polls.
sealed class _JobKind {
  const _JobKind();
}

class _DTCJob extends _JobKind {
  const _DTCJob();
}

class _RawJob extends _JobKind {
  const _RawJob(this.command);

  final RawCommand command;
}

class _ClearJob extends _JobKind {
  const _ClearJob({required this.confirmed});

  final bool confirmed;
}

sealed class _JobResult {
  const _JobResult();
}

class _DTCResult extends _JobResult {
  const _DTCResult(this.codes);

  final List<DTC> codes;
}

class _TextResult extends _JobResult {
  const _TextResult(this.text);

  final String text;
}

class _DoneResult extends _JobResult {
  const _DoneResult();
}

class _SessionErrorResult extends _JobResult {
  const _SessionErrorResult(this.error);

  final SessionError error;
}

class _ClearErrorResult extends _JobResult {
  const _ClearErrorResult(this.error);

  final ClearDTCError error;
}

class _Job {
  _Job(this.kind);

  final _JobKind kind;
  final Completer<_JobResult> completer = Completer<_JobResult>();
}

sealed class _NegotiationResult {
  const _NegotiationResult();
}

class _NegotiationCancelled extends _NegotiationResult {
  const _NegotiationCancelled();
}

class _AdapterSilent extends _NegotiationResult {
  const _AdapterSilent(this.reason);

  final String reason;
}

class _NoECU extends _NegotiationResult {
  const _NoECU(this.reason);

  final String reason;
}

class _EmptyBitmap extends _NegotiationResult {
  const _EmptyBitmap(this.candidates);

  final List<OBDProtocol> candidates;
}

class _Negotiated extends _NegotiationResult {
  const _Negotiated(this.protocol);

  final OBDProtocol protocol;
}

enum _PollExit { cancelled, linkLost, reinit, rebuild }

enum _PollResult { sample, noData, bad, timeout, linkLost }

class LiveOBDSession implements OBDSession {
  LiveOBDSession({
    required OBDTransport transport,
    required SessionSettings settings,
    required TimeSource time,
  }) : this._(transport, settings, time, StreamController<SessionEvent>());

  LiveOBDSession._(
    this._transport,
    this._settings,
    this._time,
    this._events,
  ) : _client = ELM327Client(
          transport: _transport,
          time: _time,
          log: _EventLogSink(_events),
        );

  final OBDTransport _transport;
  final TimeSource _time;
  final StreamController<SessionEvent> _events;
  final ELM327Client _client;
  SessionSettings _settings;

  Future<void>? _runTask;
  CancelToken _cancel = CancelToken();
  StreamSubscription<List<int>>? _inboundPump;
  StreamSubscription<TransportState>? _statePump;

  final List<_Job> _jobs = <_Job>[];
  bool _consoleMode = false;
  bool _reinitRequested = false;
  bool _rebuildRequested = false;
  bool _rawNeedsReinit = false;
  bool _ready = false;
  bool _linkDown = false;
  bool _transportOpen = false;

  OBDProtocol? _currentProtocol;

  /// In use after a direct-probe fallback (never remembered). Only for timeouts and headers.
  OBDProtocol? _probedProtocol;

  /// A remembered protocol failed: ignore it until another one works.
  bool _rememberedForgotten = false;
  String? _lastATDPN;
  SupportedPIDs? _supportedCache;

  // Diagnostics (the interface type is immutable).
  String? _adapterName;
  String? _elmVersion;
  String? _protocolDescription;
  VoltageSource _voltageSource = VoltageSource.none;
  Set<PID> _supported = const <PID>{};
  int _timeouts = 0;
  int _noData = 0;
  String? _lastError;

  final SampleRateMeter _meter = SampleRateMeter();
  PollScheduler _scheduler = PollScheduler(items: const <PollItem>[]);
  MetricKey? _pollFocus;
  final Map<MetricKey, int> _noDataCounts = <MetricKey, int>{};
  final Map<String, CustomPID> _customByID = <String, CustomPID>{};
  DateTime? _lastDiagEmit;
  int _consecutiveFailures = 0;
  BackoffPolicy _backoff = BackoffPolicy();
  int _attempt = 0;

  Completer<void>? _wakeWaiter;
  bool _wakePending = false;

  @override
  Stream<SessionEvent> get events => _events.stream;

  // Public API

  @override
  void start() {
    if (_runTask != null) return;
    _startPumps();
    _backoff = BackoffPolicy();
    _attempt = 0;
    final cancel = CancelToken();
    _cancel = cancel;
    _runTask = _guardedRun(cancel);
  }

  @override
  Future<void> stop() async {
    final task = _runTask;
    _runTask = null;
    _cancel.cancel();
    _ready = false;
    _client.abort();
    _wake();
    if (task != null) await task;
    _transportOpen = false;
    await _closeQuietly();
    _failJobs();
    _scheduler = PollScheduler(items: const <PollItem>[]);
    _emit(const StateEvent(SessionIdle()));
  }

  /// Polls [key] as fast as the adapter answers, plus coolant every 5 s, until called with null.
  /// Survives reconnects.
  @override
  void setPollFocus(MetricKey? key) {
    _pollFocus = key;
    _scheduler.focus = key;
    _wake();
  }

  /// Custom PIDs, enabled metrics.
  @override
  void update(SessionSettings settings) {
    final changed = !deepEquals(settings.customPIDs, _settings.customPIDs) ||
        !deepEquals(settings.disabledMetrics, _settings.disabledMetrics);
    _settings = settings;
    if (changed && _ready) {
      _rebuildRequested = true;
      _wake();
    }
  }

  /// Modes 03 + 07, queued between polls.
  @override
  Future<List<DTC>> readDTCs() async {
    final result = await _submit(const _DTCJob());
    if (result is _DTCResult) return result.codes;
    if (result is _SessionErrorResult) throw result.error;
    throw const SessionError(SessionErrorKind.notReady);
  }

  /// Mode 04, only after ClearDTCGuard passes (the session reads a fresh 010C first).
  @override
  Future<void> clearDTCs({required bool confirmed}) async {
    final result = await _submit(_ClearJob(confirmed: confirmed));
    if (result is _DoneResult) return;
    if (result is _ClearErrorResult) throw result.error;
    throw const ClearDTCError(ClearDTCErrorKind.engineStateUnknown);
  }

  /// Policy-checked; returns the raw text without '>'.
  @override
  Future<String> sendRaw(String text) async {
    final RawCommand command;
    try {
      command = RawCommandPolicy.validate(text);
    } on RawRejection catch (rejection) {
      throw SessionError(SessionErrorKind.rejected, rejection: rejection);
    }
    final result = await _submit(_RawJob(command));
    if (result is _TextResult) return result.text;
    if (result is _SessionErrorResult) throw result.error;
    throw const SessionError(SessionErrorKind.notReady);
  }

  /// on: pause polling; off: initialise again if a command changed adapter settings, then resume.
  @override
  void setConsoleMode(bool on) {
    _consoleMode = on;
    if (!on && _rawNeedsReinit) {
      _rawNeedsReinit = false;
      _reinitRequested = true;
    }
    _wake();
  }

  // Pumps (the transport streams have one listener; the session owns them)

  void _startPumps() {
    _inboundPump ??= _transport.inbound.listen(_client.receive);
    _statePump ??= _transport.states.listen(_handleState);
  }

  void _handleState(TransportState state) {
    switch (state) {
      case TransportIsUnavailable(:final why):
        _emit(StateEvent(SessionUnavailable(why)));
      case TransportDisconnected(:final reason):
        if (!_transportOpen) return; // late notification for a close we asked for
        _note('link lost: ${reason ?? 'unknown'}', level: LogLevel.warning);
        _linkDown = true;
        _client.abort();
        _wake();
      case TransportConnected(:final name):
        _adapterName = name;
      case TransportIdle():
      case TransportConnecting():
        break;
    }
  }

  // Main loop

  Future<void> _guardedRun(CancelToken cancel) async {
    while (!cancel.isCancelled) {
      try {
        await _run(cancel);
        return;
      } on Object catch (error) {
        // Not expected. Start over instead of leaving the screen without a running session.
        _ready = false;
        _failJobs();
        _note('session error: $error', level: LogLevel.error);
        _lastError = 'session error: $error';
        await _closeTransport();
        if (!await _reconnectWait(cancel)) return;
      }
    }
  }

  Future<void> _run(CancelToken cancel) async {
    var needOpen = true;
    var skipNegotiation = false;

    while (!cancel.isCancelled) {
      if (needOpen) {
        _emit(const StateEvent(SessionConnecting()));
        _transportOpen = false;
        _ready = false;
        final failure = await _openTransport(cancel);
        if (cancel.isCancelled) break;
        if (failure != null) {
          final why = failure.unavailable;
          if (failure.kind == TransportErrorKind.unavailable && why != null) {
            _emit(StateEvent(SessionUnavailable(why)));
            if (!await _pause(_backoff.nextDelay(), cancel)) break;
          } else {
            _note('open failed: ${failure.detail}', level: LogLevel.warning);
            if (!await _reconnectWait(cancel)) break;
          }
          continue;
        }
        _transportOpen = true;
        _linkDown = false;
        _client.reset();
        needOpen = false;
        skipNegotiation = false;
      }

      final SupportedPIDs supported;
      final cached = _supportedCache;
      if (skipNegotiation && cached != null) {
        supported = cached;
      } else {
        _emit(StateEvent(SessionInitializing(_adapterName ?? 'adapter')));
        final negotiated = await _negotiate(cancel);
        if (negotiated is _NegotiationCancelled) break;
        if (negotiated is _AdapterSilent) {
          _note('adapter silent: ${negotiated.reason}', level: LogLevel.warning);
          _lastError = negotiated.reason;
          await _closeTransport();
          needOpen = true;
          if (!await _reconnectWait(cancel)) break;
          continue;
        }
        if (negotiated is _NoECU) {
          _note('no ECU answer: ${negotiated.reason}', level: LogLevel.warning);
          _lastError = negotiated.reason;
          // Swift leaves this for the next regular update; the Android app shows it at once.
          _emitDiagnostics(force: true);
          if (!await _waitForECU(cancel)) break;
          continue;
        }

        final SupportedPIDs? found;
        if (negotiated is _EmptyBitmap) {
          _note('no protocol returned a PID bitmap, probing PIDs directly', level: LogLevel.warning);
          _currentProtocol = null;
          _emit(const StateEvent(SessionDiscovering()));
          found = await _directProbeAcrossProtocols(negotiated.candidates, cancel);
        } else {
          if (negotiated is _Negotiated) _adopt(negotiated.protocol);
          _emit(const StateEvent(SessionDiscovering()));
          found = await _discover(cancel);
        }
        if (found == null) {
          if (cancel.isCancelled) break;
          if (_linkDown) {
            await _closeTransport();
            needOpen = true;
            if (!await _reconnectWait(cancel)) break;
          } else {
            _emitDiagnostics(force: true);
            if (!await _waitForECU(cancel)) break;
          }
          continue;
        }
        supported = found;
        _supportedCache = found;
        // Android only: the shareable log names the protocol and the supported PIDs.
        final codes = found.allCodes.map(hexByte).join(' ');
        _note('protocol found: ${_protocolDescription ?? 'unknown'}');
        _note('supported PIDs (mode 01): $codes');
      }
      skipNegotiation = false;
      _supported = <PID>{for (final code in supported.allCodes) PID(1, code)};

      _buildItems(supported);
      _consecutiveFailures = 0;
      _ready = true;
      _emit(const StateEvent(SessionPolling()));
      _emitDiagnostics(force: true);

      final exit = await _pollLoop(cancel);
      _ready = false;
      _failJobs();
      if (exit == _PollExit.cancelled) break;
      if (exit == _PollExit.linkLost) {
        await _closeTransport();
        needOpen = true;
        if (!await _reconnectWait(cancel)) break;
      }
      if (exit == _PollExit.rebuild) skipNegotiation = true;
    }
    _ready = false;
    _failJobs();
  }

  void _adopt(OBDProtocol proto) {
    _rememberedForgotten = false;
    _probedProtocol = null;
    if (proto != OBDProtocol.auto) {
      if (proto != _currentProtocol) _emit(ProtocolLearnedEvent(proto));
      _currentProtocol = proto;
    }
    _setProtocolDescription(
      proto == OBDProtocol.auto ? (_currentProtocol ?? OBDProtocol.auto) : proto,
    );
  }

  /// Swift cancels the task inside open(); here the wait ends early and stop() closes the transport.
  Future<TransportError?> _openTransport(CancelToken cancel) async {
    final result = Completer<TransportError?>();
    void finish(TransportError? error) {
      if (!result.isCompleted) result.complete(error);
    }

    Future<void> open() async {
      try {
        await _transport.open();
        finish(null);
      } on TransportError catch (error) {
        finish(error);
      } on Object {
        finish(const TransportError(TransportErrorKind.notConnected));
      }
    }

    cancel.onCancel(() => finish(const TransportError(TransportErrorKind.cancelled)));
    unawaited(open());
    return result.future;
  }

  Future<void> _closeTransport() async {
    _transportOpen = false;
    _client.abort();
    await _closeQuietly();
  }

  Future<void> _closeQuietly() async {
    try {
      await _transport.close();
    } on Object catch (error) {
      _note('close failed: $error', level: LogLevel.warning);
    }
  }

  /// Emits reconnecting and sleeps the next backoff delay. False if cancelled.
  Future<bool> _reconnectWait(CancelToken cancel) {
    _attempt += 1;
    final delay = _backoff.nextDelay();
    _emit(StateEvent(SessionReconnecting(_attempt, delay)));
    return _pause(delay, cancel);
  }

  Future<bool> _waitForECU(CancelToken cancel) {
    final delay = _backoff.nextDelay();
    _emit(StateEvent(SessionWaitingForECU(delay)));
    return _pause(delay, cancel);
  }

  Future<bool> _pause(Duration duration, CancelToken cancel) async {
    try {
      await _time.sleep(duration, cancel: cancel);
      return !cancel.isCancelled;
    } on CancelledException {
      return false;
    }
  }

  // Requests

  Future<ELMResult<ELMReply>> _ask(String command, Duration timeout) async {
    final result = await _client.request(command, timeout: timeout);
    if (result is ELMFailure<ELMReply>) {
      final error = result.error;
      switch (error.kind) {
        case ELMErrorKind.timeout:
          _timeouts += 1;
          _lastError = 'timeout: $command';
        case ELMErrorKind.disconnected:
          _lastError = 'disconnected';
        case ELMErrorKind.transport:
          _lastError = 'transport: ${error.transport?.detail ?? 'unknown'}';
        case ELMErrorKind.stoppedTwice:
          _lastError = 'STOPPED: $command';
      }
    }
    return result;
  }

  // Negotiation

  Future<_NegotiationResult> _negotiate(CancelToken cancel) async {
    final remembered = _settings.initialProtocol(
      current: _currentProtocol,
      rememberedForgotten: _rememberedForgotten,
    );
    final hadRemembered = remembered != null && remembered != OBDProtocol.auto;
    final machine = NegotiationMachine(remembered: remembered);
    var step = machine.start();
    _lastATDPN = null;
    var fatal = false;
    var silent = false;
    var announced = false;
    while (true) {
      if (cancel.isCancelled) return const _NegotiationCancelled();
      switch (step) {
        case NegotiationSucceeded(:final protocol):
          if (_lastATDPN == null) await _queryATDPN();
          if (hadRemembered && protocol != remembered) _currentProtocol = null;
          return _Negotiated(protocol);
        case NegotiationFailed(:final reason):
          // A remembered protocol that did not lead to a working link is forgotten.
          if (hadRemembered) {
            _rememberedForgotten = true;
            _currentProtocol = null;
          }
          if (fatal || silent) return _AdapterSilent(reason);
          final candidates = machine.emptyBitmapProtocols;
          if (candidates.isNotEmpty) return _EmptyBitmap(candidates);
          return _NoECU(reason);
        case NegotiationSend(:final command, :final timeout):
          if (command == '0100' && !announced) {
            announced = true;
            _emit(StateEvent(
              SessionNegotiating(_currentProtocol ?? _settings.rememberedProtocol),
            ));
          }
          final result = await _ask(command, timeout);
          switch (result) {
            case ELMSuccess<ELMReply>(:final value):
              if (command == 'ATDPN') _recordATDPN(value.raw);
              step = machine.next(ELMSuccess<ELMResponse>(value.response));
            case ELMFailure<ELMReply>(:final error):
              if (_isLinkError(error)) fatal = true;
              if (error.kind == ELMErrorKind.timeout && command == 'ATE0') silent = true;
              step = machine.next(ELMFailure<ELMResponse>(error));
          }
      }
    }
  }

  Future<void> _queryATDPN() async {
    final result = await _ask('ATDPN', const Duration(seconds: 2));
    if (result is ELMSuccess<ELMReply>) _recordATDPN(result.value.raw);
  }

  void _recordATDPN(String raw) {
    final text = raw.replaceAll('\n', ' ').replaceAll('\r', ' ').trim();
    _note('ATDPN: $text');
    if (text.isNotEmpty) _lastATDPN = text;
  }

  void _setProtocolDescription(OBDProtocol proto) {
    final atdpn = _lastATDPN;
    final name = _describe(proto);
    _protocolDescription = atdpn == null ? name : '$name [ATDPN $atdpn]';
  }

  // Discovery

  static const List<int> _directProbePIDs = <int>[
    0x0C, 0x0D, 0x05, 0x04, 0x11, 0x0F, 0x10, 0x0E, 0x06, 0x07, 0x42, //
  ];

  /// Last resort when no protocol returns a PID bitmap: ask for common PIDs one by one on each
  /// candidate protocol. Any valid answer marks that PID supported. The protocol is not remembered.
  Future<SupportedPIDs?> _directProbeAcrossProtocols(
    List<OBDProtocol> candidates,
    CancelToken cancel,
  ) async {
    for (final proto in candidates) {
      if (cancel.isCancelled || _linkDown) return null;
      final set = await _ask('ATSP${proto.index}', const Duration(seconds: 2));
      if (set is! ELMSuccess<ELMReply> || set.value.response is! ELMOk) continue;
      _probedProtocol = proto;
      final supported = SupportedPIDs();
      var first = true;
      for (final code in _directProbePIDs) {
        if (cancel.isCancelled || _linkDown) return null;
        var timeout = proto.requestTimeout;
        if (first && proto.isKLine) {
          const least = Duration(seconds: 10);
          timeout = proto.initTimeout > least ? proto.initTimeout : least;
        }
        first = false;
        final result = await _ask('01${hexByte(code)}', timeout);
        if (result is! ELMSuccess<ELMReply>) continue;
        final response = result.value.response;
        if (response is! ELMData) continue;
        if (response.payloads.any((p) => p.length >= 3 && p[0] == 0x41 && p[1] == code)) {
          supported.insert(code);
        }
      }
      if (!supported.isEmpty) {
        _note('direct probe found PIDs on protocol ${proto.index}');
        await _queryATDPN();
        _setProtocolDescription(proto);
        return supported;
      }
    }
    _probedProtocol = null;
    _lastError = 'no PIDs answered direct probe';
    return null;
  }

  Future<SupportedPIDs?> _discover(CancelToken cancel) async {
    final identity = await _ask('ATI', const Duration(seconds: 2));
    if (identity is ELMSuccess<ELMReply>) {
      final response = identity.value.response;
      if (response is ELMText) _elmVersion = response.text;
    }
    final supported = SupportedPIDs();
    var base = 0x00;
    while (true) {
      if (cancel.isCancelled) return null;
      final slowInit = base == 0x00 && _protocolInUse.isKLine;
      final result = await _ask('01${hexByte(base)}', Duration(seconds: slowInit ? 10 : 5));
      if (result is! ELMSuccess<ELMReply>) return null;
      final response = result.value.response;
      if (response is! ELMData) break;
      for (final line in response.payloads) {
        if (line.length >= 6 && line[0] == 0x41 && line[1] == base) {
          supported.merge(base: base, bitmap: line.sublist(2, 6));
        }
      }
      if (base >= 0x40) break;
      final next = base + 0x20;
      if (!supported.shouldQuery(nextBase: next)) break;
      base = next;
    }
    if (supported.isEmpty) {
      _lastError = 'no supported PIDs reported';
      _note('no supported PIDs reported', level: LogLevel.warning);
      return null;
    }
    return supported;
  }

  void _buildItems(SupportedPIDs supported) {
    final items = <PollItem>[];
    var voltage = VoltageSource.none;
    for (final spec in StandardPIDs.all) {
      final key = StandardMetric(spec.id);
      if (_settings.disabledMetrics.contains(key)) continue;
      if (supported.supports(spec.pid.code)) {
        items.add(PollItem(key: key, command: spec.pid.command, pollClass: spec.pollClass));
        if (spec.id == MetricID.voltage) voltage = VoltageSource.pid0142;
      } else if (spec.id == MetricID.voltage) {
        items.add(PollItem(key: key, command: 'ATRV', pollClass: PollClass.slow));
        voltage = VoltageSource.atrv;
      } else {
        _emit(UnsupportedEvent(key));
      }
    }
    _customByID.clear();
    for (final custom in _settings.customPIDs) {
      if (!custom.enabled) continue;
      final RawCommand command;
      try {
        command = RawCommandPolicy.validate(custom.command);
      } on RawRejection catch (rejection) {
        _note('custom PID ${custom.name} rejected: $rejection', level: LogLevel.warning);
        continue;
      }
      if (command.text.startsWith('AT')) continue;
      final header = custom.header?.trim() ?? '';
      items.add(PollItem(
        key: CustomMetric(custom.id),
        command: command.text,
        header: header.isEmpty ? null : header,
        pollClass:
            custom.pollClass == PollClass.verySlow ? PollClass.verySlow : PollClass.slow,
      ));
      _customByID[custom.id] = custom;
    }
    _scheduler = PollScheduler(items: items)..focus = _pollFocus;
    _noDataCounts.clear();
    _voltageSource = voltage;
  }

  // Polling

  OBDProtocol get _protocolInUse => _currentProtocol ?? _probedProtocol ?? OBDProtocol.auto;

  Future<_PollExit> _pollLoop(CancelToken cancel) async {
    while (true) {
      if (cancel.isCancelled) return _PollExit.cancelled;
      if (_linkDown) return _PollExit.linkLost;
      if (_jobs.isNotEmpty) {
        final job = _jobs.removeAt(0);
        _JobResult result = const _SessionErrorResult(SessionError(SessionErrorKind.notReady));
        try {
          result = await _execute(job.kind);
        } finally {
          job.completer.complete(result);
        }
        continue;
      }
      if (_consoleMode) {
        await _waitForWake(cancel);
        continue;
      }
      if (_reinitRequested) {
        _reinitRequested = false;
        return _PollExit.reinit;
      }
      if (_rebuildRequested) {
        _rebuildRequested = false;
        return _PollExit.rebuild;
      }
      final item = _scheduler.next(now: _time.now());
      if (item == null) {
        if (!await _pause(const Duration(milliseconds: 250), cancel)) return _PollExit.cancelled;
        continue;
      }
      final result = await _poll(item);
      _scheduler.didComplete(item, at: _time.now());
      switch (result) {
        case _PollResult.sample:
          _consecutiveFailures = 0;
          if (_attempt != 0) {
            _backoff.reset();
            _attempt = 0;
          }
        case _PollResult.noData:
          break;
        case _PollResult.bad:
        case _PollResult.timeout:
          _consecutiveFailures += 1;
          if (_consecutiveFailures >= 3) {
            _note('3 consecutive failures, re-initialising', level: LogLevel.warning);
            _consecutiveFailures = 0;
            return _PollExit.reinit;
          }
        case _PollResult.linkLost:
          return _PollExit.linkLost;
      }
      _emitDiagnostics(force: false);
    }
  }

  Future<_PollResult> _poll(PollItem item) async {
    final proto = _protocolInUse;
    final header = item.header;
    if (header != null) {
      final set = await _ask('ATSH$header', const Duration(seconds: 2));
      if (set is ELMFailure<ELMReply>) {
        return _isLinkError(set.error) ? _PollResult.linkLost : _PollResult.timeout;
      }
      if (set is ELMSuccess<ELMReply> && set.value.response is! ELMOk) return _PollResult.bad;
    }
    final result = await _ask(item.command, proto.requestTimeout);
    if (header != null) {
      final defaultHeader = proto.defaultHeader;
      if (defaultHeader != null) {
        await _ask('ATSH$defaultHeader', const Duration(seconds: 2));
      } else {
        _reinitRequested = true;
      }
    }
    switch (result) {
      case ELMFailure<ELMReply>(:final error):
        return _isLinkError(error) ? _PollResult.linkLost : _PollResult.timeout;
      case ELMSuccess<ELMReply>(:final value):
        final response = value.response;
        switch (response) {
          case ELMData(:final payloads):
            return _accept(item, payloads, null);
          case ELMText(:final text):
            return _accept(item, const <List<int>>[], text);
          case ELMNoData():
          case ELMUnknownCommand():
          case ELMErrorResponse():
            _noData += 1;
            final count = (_noDataCounts[item.key] ?? 0) + 1;
            _noDataCounts[item.key] = count;
            if (count >= 3) {
              _scheduler.remove(item.key);
              _emit(UnsupportedEvent(item.key));
              _note('${item.command} unsupported after 3 empty answers');
            }
            return _PollResult.noData;
          case ELMUnableToConnect():
          case ELMBusInitError():
          case ELMCanError():
          case ELMStopped():
          case ELMBufferFull():
          case ELMBusBusy():
          case ELMOk():
            _lastError = '${item.command}: ${value.raw.replaceAll('\n', ' ').trim()}';
            return _PollResult.bad;
        }
    }
  }

  _PollResult _accept(PollItem item, List<List<int>> lines, String? text) {
    final key = item.key;
    double? value;
    switch (key) {
      case StandardMetric(:final id):
        final spec = StandardPIDs.spec(id);
        if (item.command == 'ATRV') {
          if (text != null) {
            final cleaned = text.replaceAll('V', '').replaceAll('v', '').trim();
            final parsed = double.tryParse(cleaned);
            if (parsed != null && spec.range.contains(parsed)) value = parsed;
          }
        } else {
          for (final line in lines) {
            if (line.length >= 2 && line[0] == 0x41 && line[1] == spec.pid.code) {
              value = spec.decode(line.sublist(2));
              break;
            }
          }
        }
      case CustomMetric(:final uuid):
        final custom = _customByID[uuid];
        if (custom != null && lines.isNotEmpty) {
          final line = lines.first;
          final start = custom.command.length ~/ 2 + custom.dataOffset;
          if (start >= 0 && line.length > start) {
            final result = custom.parsedFormula?.evaluate(line.sublist(start));
            if (result != null && custom.range.contains(result)) value = result;
          }
        }
    }
    if (value == null) {
      _note('could not decode ${item.command}', level: LogLevel.warning);
      return _PollResult.noData;
    }
    final now = _time.now();
    _meter.record(key, at: now);
    _noDataCounts[key] = 0;
    _emit(SampleEvent(Sample(key, value, now)));
    return _PollResult.sample;
  }

  static bool _isLinkError(ELMError error) => switch (error.kind) {
        ELMErrorKind.disconnected || ELMErrorKind.transport => true,
        ELMErrorKind.timeout || ELMErrorKind.stoppedTwice => false,
      };

  void _emitDiagnostics({required bool force}) {
    final now = _time.now();
    final last = _lastDiagEmit;
    if (!force && last != null && now.timeIntervalSince(last) < 1) return;
    _lastDiagEmit = now;
    final rates = <MetricKey, double>{};
    final keys = <MetricKey>[
      for (final spec in StandardPIDs.all) StandardMetric(spec.id),
      for (final id in _customByID.keys) CustomMetric(id),
    ];
    for (final key in keys) {
      final rate = _meter.rate(key, now: now);
      if (rate > 0) rates[key] = rate;
    }
    _emit(DiagnosticsEvent(Diagnostics(
      adapterName: _adapterName,
      elmVersion: _elmVersion,
      protocolDescription: _protocolDescription,
      voltageSource: _voltageSource,
      totalRateHz: _meter.rate(null, now: now),
      rateHz: rates,
      supported: _supported,
      timeouts: _timeouts,
      noData: _noData,
      lastError: _lastError,
    )));
  }

  // Jobs

  Future<_JobResult> _submit(_JobKind kind) {
    if (!_ready) {
      return Future<_JobResult>.value(
        const _SessionErrorResult(SessionError(SessionErrorKind.notReady)),
      );
    }
    final job = _Job(kind);
    _jobs.add(job);
    _wake();
    return job.completer.future;
  }

  void _failJobs() {
    final pending = List<_Job>.of(_jobs);
    _jobs.clear();
    for (final job in pending) {
      job.completer.complete(const _SessionErrorResult(SessionError(SessionErrorKind.notReady)));
    }
  }

  Future<_JobResult> _execute(_JobKind kind) => switch (kind) {
        _DTCJob() => _executeDTC(),
        _RawJob(:final command) => _executeRaw(command),
        _ClearJob(:final confirmed) => _executeClear(confirmed: confirmed),
      };

  Future<_JobResult> _executeDTC() async {
    final codes = <DTC>[];
    for (final kind in DTCKind.values) {
      final command = kind == DTCKind.stored ? '03' : '07';
      final result = await _ask(command, const Duration(seconds: 5));
      switch (result) {
        case ELMFailure<ELMReply>(:final error):
          return _jobFailure(error);
        case ELMSuccess<ELMReply>(:final value):
          final response = value.response;
          if (response is ELMData) {
            codes.addAll(DTCDecoder.decodeResponses(response.payloads, kind: kind));
          } else if (response is! ELMNoData) {
            return const _SessionErrorResult(SessionError(SessionErrorKind.noData));
          }
      }
    }
    return _DTCResult(codes);
  }

  Future<_JobResult> _executeRaw(RawCommand command) async {
    if (command.requiresReinit) _rawNeedsReinit = true;
    final result = await _ask(command.text, const Duration(seconds: 5));
    return switch (result) {
      ELMFailure<ELMReply>(:final error) => _jobFailure(error),
      ELMSuccess<ELMReply>(:final value) => _TextResult(value.raw.trim()),
    };
  }

  Future<_JobResult> _executeClear({required bool confirmed}) async {
    // Fresh RPM first: the guard rejects a stale or running-engine state.
    Sample? fresh;
    final rpm = await _ask('010C', _protocolInUse.requestTimeout);
    if (rpm is ELMSuccess<ELMReply>) {
      final response = rpm.value.response;
      if (response is ELMData) {
        for (final line in response.payloads) {
          if (line.length < 2 || line[0] != 0x41 || line[1] != 0x0C) continue;
          final value = StandardPIDs.spec(MetricID.rpm).decode(line.sublist(2));
          if (value != null) {
            fresh = Sample(const StandardMetric(MetricID.rpm), value, _time.now());
            _emit(SampleEvent(fresh));
          }
          break;
        }
      }
    }
    final refused =
        ClearDTCGuard.check(lastRPM: fresh, confirmed: confirmed, now: _time.now());
    if (refused != null) return _ClearErrorResult(refused);
    final result = await _ask('04', const Duration(seconds: 5));
    switch (result) {
      case ELMFailure<ELMReply>(:final error):
        if (_isLinkError(error)) _linkDown = true;
        return _ClearErrorResult(ClearDTCError(ClearDTCErrorKind.failed, error.kind.name));
      case ELMSuccess<ELMReply>(:final value):
        final response = value.response;
        if (response is ELMData && response.payloads.any((p) => p.isNotEmpty && p[0] == 0x44)) {
          return const _DoneResult();
        }
        return _ClearErrorResult(ClearDTCError(ClearDTCErrorKind.failed, value.raw));
    }
  }

  _JobResult _jobFailure(ELMError error) {
    if (_isLinkError(error)) _linkDown = true;
    return _SessionErrorResult(SessionError(SessionErrorKind.elm, elm: error));
  }

  // Wake signal

  Future<void> _waitForWake(CancelToken cancel) async {
    if (_wakePending) {
      _wakePending = false;
      return;
    }
    if (cancel.isCancelled) return;
    final waiter = Completer<void>();
    _wakeWaiter = waiter;
    await waiter.future;
  }

  void _wake() {
    final waiter = _wakeWaiter;
    if (waiter != null) {
      _wakeWaiter = null;
      waiter.complete();
    } else {
      _wakePending = true;
    }
  }

  // Helpers

  void _emit(SessionEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  void _note(String message, {LogLevel level = LogLevel.info}) {
    _emit(LogEvent(LogEntry(_time.now(), level, LogCategory.session, message)));
  }

  static String _describe(OBDProtocol proto) => switch (proto) {
        OBDProtocol.auto => 'Automatic',
        OBDProtocol.j1850pwm => 'SAE J1850 PWM',
        OBDProtocol.j1850vpw => 'SAE J1850 VPW',
        OBDProtocol.iso9141 => 'ISO 9141-2',
        OBDProtocol.kwpSlow => 'ISO 14230-4 KWP (5 baud init)',
        OBDProtocol.kwpFast => 'ISO 14230-4 KWP (fast init)',
        OBDProtocol.can11x500 => 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
        OBDProtocol.can29x500 => 'ISO 15765-4 CAN (29 bit, 500 kbaud)',
        OBDProtocol.can11x250 => 'ISO 15765-4 CAN (11 bit, 250 kbaud)',
        OBDProtocol.can29x250 => 'ISO 15765-4 CAN (29 bit, 250 kbaud)',
      };
}
