// Port of SimulatedELM327.swift. A text-level ELM327 simulator with time-based physical scenarios.
//
// It behaves like a real adapter on the wire: commands end with CR, replies end with "\r\r>" (or CRLF with
// linefeeds on), echo is on until ATE0, SEARCHING... / BUS INIT lines appear on the first bus request, unknown
// commands answer "?", unsupported PIDs answer NO DATA, and replies arrive split into small random chunks.
// All delays use the injected TimeSource, so tests with ManualTimeSource are fully deterministic.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../elm/obd_protocol.dart';
import '../interfaces.dart';
import '../pid/core_types.dart';
import 'sim_physics.dart';
import 'sim_support.dart';

final class SimOptions {
  const SimOptions({
    this.failAutoDetect = false,
    this.workingProtocol = OBDProtocol.can11x500,
    this.kLineInitDelay = const Duration(seconds: 3),
    this.supportsPID42 = true,
    this.splitChunkMin = 1,
    this.splitChunkMax = 20,
    this.responseLatency = const Duration(milliseconds: 60),
    this.seed = 1,
  });

  /// ATSP0 + first request answers SEARCHING... / UNABLE TO CONNECT (the K-line-only variant uses this).
  final bool failAutoDetect;

  /// The one protocol the imaginary car speaks. `auto` is treated as `can11x500`.
  final OBDProtocol workingProtocol;

  /// Time the first request takes when a K-line (3/4/5) init or a failing auto-search happens.
  final Duration kLineInitDelay;

  /// false: 0142 is NO DATA and not in the bitmaps (so the app must fall back to ATRV).
  final bool supportsPID42;

  /// Swift `splitChunkSize` lower and upper bound.
  final int splitChunkMin;
  final int splitChunkMax;
  final Duration responseLatency;
  final int seed;
}

final class _Reply {
  const _Reply(this.lines, {this.extraDelay = Duration.zero});

  final List<String> lines;
  final Duration extraDelay;
}

final class SimulatedELM327 implements OBDTransport {
  SimulatedELM327({required Scenario scenario, SimOptions options = const SimOptions(), TimeSource? time})
    : this._(scenario, options, time ?? const SystemTimeSource());

  SimulatedELM327._(this._scenario, this._options, this._time)
    : _scenarioStart = _time.now(),
      _rng = SplitMix64(seed: _options.seed);

  static const String adapterName = 'Simulated ELM327';
  static const String version = 'ELM327 v1.5';
  static const _Reply _ok = _Reply(<String>['OK']);
  static const _Reply _unknown = _Reply(<String>['?']);

  // Both stay open across close() and open(), like the Swift actor's streams.
  final StreamController<TransportState> _states = StreamController<TransportState>();
  final StreamController<Uint8List> _inbound = StreamController<Uint8List>();
  final SimOptions _options;
  final TimeSource _time;

  Scenario _scenario;
  DateTime _scenarioStart;
  final SplitMix64 _rng;

  // Link state
  bool _isOpen = false;
  int _generation = 0;
  int _pendingOpenFailures = SimTiming.openFailuresBeforeSuccess;
  String _rxBuffer = '';
  final List<String> _queue = <String>[];
  bool _draining = false;
  CancelToken? _drainToken;
  CancelToken? _dropToken;

  // ELM327 state (reset by ATZ / ATD / open)
  bool _echoOn = true;
  bool _linefeeds = true;
  bool _spaces = true;
  bool _headersOn = false;
  OBDProtocol _selected = OBDProtocol.auto;
  OBDProtocol? _active; // set once the bus is initialised
  List<String> _storedDTCs = SimDemoData.storedDTCs;
  List<String> _pendingDTCs = SimDemoData.pendingDTCs;

  @override
  Stream<TransportState> get states => _states.stream;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  /// Live switch. The scenario's own clock restarts from the moment of the switch.
  void setScenario(Scenario s) {
    _scenario = s;
    _scenarioStart = _time.now();
    _scheduleDropIfNeeded();
  }

  // OBDTransport

  @override
  Future<void> open() async {
    if (_isOpen) return;
    _states.add(const TransportConnecting());
    if (_scenario == Scenario.disconnection && _pendingOpenFailures > 0) {
      _pendingOpenFailures -= 1;
      _states.add(const TransportDisconnected('Simulated open failure'));
      throw const TransportError(TransportErrorKind.notConnected);
    }
    _resetLink();
    _resetELM();
    _isOpen = true;
    _states.add(const TransportConnected(adapterName));
    _scheduleDropIfNeeded();
  }

  @override
  Future<void> close() async {
    _resetLink();
    _states.add(const TransportDisconnected());
  }

  @override
  Future<void> send(List<int> bytes) async {
    if (!_isOpen) throw const TransportError(TransportErrorKind.notConnected);
    for (final int b in bytes) {
      switch (b) {
        case 13:
          if (_rxBuffer.isNotEmpty) {
            _queue.add(_rxBuffer);
            _rxBuffer = '';
          }
        case 10 || 0:
          break;
        default:
          _rxBuffer += String.fromCharCode(b & 0xFF);
      }
    }
    _startDrainIfNeeded();
  }

  // Link lifecycle

  void _resetLink() {
    _isOpen = false;
    _generation += 1;
    _drainToken?.cancel();
    _drainToken = null;
    _dropToken?.cancel();
    _dropToken = null;
    _queue.clear();
    _draining = false;
    _rxBuffer = '';
  }

  void _resetELM() {
    _echoOn = true;
    _linefeeds = true;
    _spaces = true;
    _headersOn = false;
    _selected = OBDProtocol.auto;
    _active = null;
  }

  void _scheduleDropIfNeeded() {
    _dropToken?.cancel();
    _dropToken = null;
    if (_scenario != Scenario.disconnection || !_isOpen) return;
    final CancelToken token = CancelToken();
    _dropToken = token;
    unawaited(_dropLater(_generation, token));
  }

  Future<void> _dropLater(int generation, CancelToken token) async {
    try {
      await _time.sleep(SimTiming.dropInterval, cancel: token);
    } on CancelledException {
      return;
    }
    if (token.isCancelled || generation != _generation || !_isOpen || _scenario != Scenario.disconnection) return;
    _resetLink();
    _pendingOpenFailures = SimTiming.openFailuresBeforeSuccess;
    _states.add(const TransportDisconnected('Simulated link loss'));
  }

  // Command queue (one command at a time, like the real chip)

  void _startDrainIfNeeded() {
    if (_draining || _queue.isEmpty) return;
    _draining = true;
    final CancelToken token = CancelToken();
    _drainToken = token;
    unawaited(_drain(token));
  }

  Future<void> _drain(CancelToken token) async {
    final int generation = _generation;
    while (generation == _generation && _queue.isNotEmpty) {
      final String typed = _queue.removeAt(0);
      final (List<int> bytes, Duration extra) = _handle(typed);
      try {
        await _time.sleep(_options.responseLatency + extra, cancel: token);
      } on CancelledException {
        return;
      }
      if (generation != _generation || !_isOpen) return;
      _emit(bytes);
    }
    if (generation == _generation) _draining = false;
  }

  /// Splits [bytes] into random chunks (deterministic for a given seed) and delivers them.
  void _emit(List<int> bytes) {
    final int lo = math.max(1, _options.splitChunkMin);
    final int hi = math.max(lo, _options.splitChunkMax);
    int i = 0;
    while (i < bytes.length) {
      final int n = math.min(_rng.nextInRange(lo, hi), bytes.length - i);
      _inbound.add(Uint8List.fromList(bytes.sublist(i, i + n)));
      i += n;
    }
  }

  // Reply construction

  (List<int>, Duration) _handle(String typed) {
    final bool echoed = _echoOn;
    final _Reply reply = _respond(typed.toUpperCase().replaceAll(' ', ''));
    final String eol = _linefeeds ? '\r\n' : '\r';
    final StringBuffer text = StringBuffer();
    if (echoed) text.write('$typed\r');
    for (final String line in reply.lines) {
      text.write('$line$eol');
    }
    text.write('$eol>');
    return (utf8.encode(text.toString()), reply.extraDelay);
  }

  static final RegExp _hexRequest = RegExp(r'^([0-9A-F]{2})+$');

  _Reply _respond(String cmd) {
    if (cmd.startsWith('AT')) return _respondAT(cmd.substring(2));
    if (!_hexRequest.hasMatch(cmd)) return _unknown;
    return _respondOBD(SimHex.parse(cmd));
  }

  SimPhysical _physical() => SimModel.state(_scenario, t: _time.now().timeIntervalSince(_scenarioStart));

  OBDProtocol get _workingProtocol =>
      _options.workingProtocol == OBDProtocol.auto ? OBDProtocol.can11x500 : _options.workingProtocol;

  static const List<String> _acceptedATPrefixes = <String>[
    'SH', 'CAF', 'AT', 'ST', 'CFC', 'AL', 'NL', 'AR', 'FE', 'SS', 'SW', 'CRA', 'CF', 'CM', 'FC', 'JE', //
    'M0', 'M1', 'R0', 'R1', 'PC', 'LP', 'CV', 'IB', 'SD', 'SR', 'KW', 'JS', 'JHF', 'D0', 'D1', 'DM', 'V0', 'V1',
  ];

  _Reply _respondAT(String arg) {
    switch (arg) {
      case 'Z':
        _resetELM();
        return const _Reply(<String>['', version], extraDelay: Duration(milliseconds: 300));
      case 'WS':
        _active = null;
        return const _Reply(<String>['', version], extraDelay: Duration(milliseconds: 150));
      case 'D':
        _resetELM();
        return _ok;
      case 'I':
        return const _Reply(<String>[version]);
      case 'E0':
        _echoOn = false;
        return _ok;
      case 'E1':
        _echoOn = true;
        return _ok;
      case 'L0':
        _linefeeds = false;
        return _ok;
      case 'L1':
        _linefeeds = true;
        return _ok;
      case 'S0':
        _spaces = false;
        return _ok;
      case 'S1':
        _spaces = true;
        return _ok;
      case 'H0':
        _headersOn = false;
        return _ok;
      case 'H1':
        _headersOn = true;
        return _ok;
      case 'RV':
        return _Reply(<String>['${_physical().volts.toStringAsFixed(1)}V']);
      case 'DPN':
        final OBDProtocol? active = _active;
        final String digit = (active ?? _selected).index.toString();
        if (_selected == OBDProtocol.auto) return _Reply(<String>[active == null ? 'A0' : 'A$digit']);
        return _Reply(<String>[digit]);
      case 'DP':
        final String desc = describe(_active ?? _selected);
        return _Reply(<String>[_selected == OBDProtocol.auto ? 'AUTO, $desc' : desc]);
    }
    if (arg.startsWith('SP') || arg.startsWith('TP')) {
      String rest = arg.substring(2);
      if (rest.startsWith('A')) rest = rest.substring(1); // ATTPA6 = "try, auto"
      final int? n = rest.length == 1 ? int.tryParse(rest) : null;
      final OBDProtocol? p = n == null ? null : obdProtocolFromNumber(n);
      if (p == null) return _unknown;
      _selected = p;
      _active = null;
      return _ok;
    }
    return _acceptedATPrefixes.any(arg.startsWith) ? _ok : _unknown;
  }

  static String describe(OBDProtocol p) => switch (p) {
    OBDProtocol.auto => 'N/A',
    OBDProtocol.j1850pwm => 'SAE J1850 PWM',
    OBDProtocol.j1850vpw => 'SAE J1850 VPW',
    OBDProtocol.iso9141 => 'ISO 9141-2',
    OBDProtocol.kwpSlow => 'ISO 14230-4 (KWP 5BAUD)',
    OBDProtocol.kwpFast => 'ISO 14230-4 (KWP FAST)',
    OBDProtocol.can11x500 => 'ISO 15765-4 (CAN 11/500)',
    OBDProtocol.can29x500 => 'ISO 15765-4 (CAN 29/500)',
    OBDProtocol.can11x250 => 'ISO 15765-4 (CAN 11/250)',
    OBDProtocol.can29x250 => 'ISO 15765-4 (CAN 29/250)',
  };

  // OBD requests

  /// Tries to bring the bus up (first OBD request after ATZ / ATSP). Returns the status lines and the time taken.
  ({List<String> lines, bool ok, Duration delay}) _connectBus() {
    final OBDProtocol working = _workingProtocol;
    final Duration slow = _options.kLineInitDelay;
    if (_selected == OBDProtocol.auto) {
      if (_options.failAutoDetect) {
        return (lines: const <String>['SEARCHING...', 'UNABLE TO CONNECT'], ok: false, delay: slow);
      }
      _active = working;
      if (working.isKLine) {
        return (lines: const <String>['SEARCHING...', 'BUS INIT: ...OK'], ok: true, delay: slow);
      }
      return (lines: const <String>['SEARCHING...'], ok: true, delay: const Duration(milliseconds: 300));
    }
    if (_selected == working) {
      _active = working;
      if (working.isKLine) return (lines: const <String>['BUS INIT: ...OK'], ok: true, delay: slow);
      return (lines: const <String>[], ok: true, delay: const Duration(milliseconds: 100));
    }
    if (_selected.isKLine) return (lines: const <String>['BUS INIT: ...ERROR'], ok: false, delay: slow);
    return (lines: const <String>['UNABLE TO CONNECT'], ok: false, delay: const Duration(milliseconds: 100));
  }

  _Reply _respondOBD(List<int> req) {
    List<String> prefix = const <String>[];
    Duration delay = Duration.zero;
    if (_active == null) {
      final ({List<String> lines, bool ok, Duration delay}) result = _connectBus();
      prefix = result.lines;
      delay = result.delay;
      if (!result.ok) return _Reply(prefix, extraDelay: delay);
    }
    final OBDProtocol? proto = _active;
    if (proto == null) return const _Reply(<String>['UNABLE TO CONNECT']);
    if (proto.isKLine) delay += const Duration(milliseconds: 120); // slow K-line round trip

    final List<List<int>>? groups = _payloads(req, proto);
    if (groups == null) return _Reply(<String>[...prefix, 'NO DATA'], extraDelay: delay);
    return _Reply(<String>[
      ...prefix,
      for (final List<int> payload in groups) ..._frames(payload, proto),
    ], extraDelay: delay);
  }

  /// Logical response payloads (one per ECU frame group) or null for NO DATA.
  List<List<int>>? _payloads(List<int> req, OBDProtocol proto) {
    switch (req[0]) {
      case 0x01:
        if (req.length < 2) return null;
        final int pid = req[1];
        if (pid == 0x00 || pid == 0x20 || pid == 0x40 || pid == 0x60) {
          final List<int>? map = _bitmap(pid);
          return map == null ? null : <List<int>>[<int>[0x41, pid, ...map]];
        }
        if (!SimModel.supportedPIDs.contains(pid) && pid != 0x42) return null;
        if (pid >= 0x40 && !_options.supportsPID42) return null;
        final List<int>? data = SimModel.data(pid, _physical());
        return data == null ? null : <List<int>>[<int>[0x41, pid, ...data]];
      case 0x03:
        return _dtcPayloads(0x43, _storedDTCs, proto);
      case 0x07:
        return _dtcPayloads(0x47, _pendingDTCs, proto);
      case 0x04:
        _storedDTCs = const <String>[];
        _pendingDTCs = const <String>[];
        return <List<int>>[<int>[0x44]];
      default:
        return null;
    }
  }

  /// Supported-PID bitmap for the 32 PIDs after [base], consistent with what [_payloads] answers.
  List<int>? _bitmap(int base) {
    if (base == 0x60 || (base == 0x40 && !_options.supportsPID42)) return null;
    final List<int> out = <int>[0, 0, 0, 0];
    for (int off = 1; off <= 32; off++) {
      final int pid = base + off;
      final bool on = switch (pid) {
        0x20 => true, // chain flag: 0120 exists
        0x40 || 0x42 => _options.supportsPID42, // 0x40 is the chain flag: 0140 exists
        0x60 => false,
        _ => SimModel.supportedPIDs.contains(pid),
      };
      if (on) out[(off - 1) ~/ 8] |= 0x80 >> ((off - 1) % 8);
    }
    return out;
  }

  List<List<int>> _dtcPayloads(int responseMode, List<String> codes, OBDProtocol proto) {
    final List<int> pairs = <int>[];
    for (final String code in codes) {
      final (int, int)? pair = SimDTCCodec.encode(code);
      if (pair != null) pairs.addAll(<int>[pair.$1, pair.$2]);
    }
    if (proto.isCAN) {
      // Count byte; multi-frame if > 5 bytes of codes.
      return <List<int>>[<int>[responseMode, pairs.length ~/ 2, ...pairs]];
    }
    // K-line / J1850: no count byte, three DTCs (6 bytes) per line, padded with 00.
    if (pairs.isEmpty) return <List<int>>[<int>[responseMode, 0, 0, 0, 0, 0, 0]];
    return <List<int>>[
      for (int i = 0; i < pairs.length; i += 6)
        <int>[responseMode, for (int j = i; j < i + 6; j++) j < pairs.length ? pairs[j] : 0],
    ];
  }

  // Framing

  String _hex(List<int> bytes) {
    final Iterable<String> parts = bytes.map(SimHex.byte);
    return _spaces ? '${parts.join(' ')} ' : parts.join();
  }

  List<String> _frames(List<int> payload, OBDProtocol proto) {
    if (!proto.isCAN) {
      if (!_headersOn) return <String>[_hex(payload)];
      final List<int> frame = <int>[0x48, 0x6B, 0x10, ...payload];
      final int sum = frame.fold<int>(0, (int a, int b) => a + b);
      return <String>[_hex(<int>[...frame, sum & 0xFF])];
    }
    final String gap = _spaces ? ' ' : '';
    final bool is29Bit = proto == OBDProtocol.can29x500 || proto == OBDProtocol.can29x250;
    final String header = (is29Bit ? '18DAF110' : '7E8') + gap;
    if (payload.length <= 7) {
      if (!_headersOn) return <String>[_hex(payload)];
      return <String>[
        header + _hex(<int>[payload.length, ...payload, for (int i = payload.length; i < 7; i++) 0]),
      ];
    }
    // ISO-TP multi-frame: first frame carries 6 data bytes, each consecutive frame 7.
    final int total = payload.length;
    final List<int> first = payload.sublist(0, 6);
    final List<String> lines = <String>[];
    if (_headersOn) {
      lines.add(header + _hex(<int>[0x10 | (total >> 8), total & 0xFF, ...first]));
    } else {
      lines.add(SimHex.three(total));
      lines.add('0:$gap${_hex(first)}');
    }
    int seq = 1;
    for (int i = 6; i < total; i += 7) {
      final List<int> chunk = <int>[for (int j = i; j < i + 7; j++) j < total ? payload[j] : 0];
      if (_headersOn) {
        lines.add(header + _hex(<int>[0x20 | (seq & 0x0F), ...chunk]));
      } else {
        lines.add('${SimHex.digit(seq)}:$gap${_hex(chunk)}');
      }
      seq += 1;
    }
    return lines;
  }
}
