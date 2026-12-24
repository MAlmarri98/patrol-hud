// Read-only Nissan Consult II (KWP2000 service 22 over ISO 14230, ATSP5) live session.
// Port of PatrolCore/Sources/ELM327/ConsultIILive.swift.
// The init sequence comes from a working scanner log on the same adapter type. Every command passes
// [ConsultIISafety] before it reaches the transport. Each candidate carries a confidence level.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../interfaces.dart';
import 'poll_scheduler.dart';
import 'response_accumulator.dart';

// ---------------------------------------------------------------------------------------------------------------
// Safety (the only gate between this file and the car)
// ---------------------------------------------------------------------------------------------------------------

/// Thrown for a command that is not on the allow-list. It never reaches the adapter.
final class ConsultIISafetyError extends Value implements Exception {
  final String command;

  const ConsultIISafetyError(this.command);

  @override
  List<Object?> get props => <Object?>[command];

  @override
  String toString() => 'ConsultIISafetyError.refused($command)';
}

/// Read-only filter: only the listed AT commands and service 22 requests (`^22[0-9A-F]{4}[0-9A-F]*$`).
abstract final class ConsultIISafety {
  static const Set<String> allowedAT = <String>{
    'ATZ',
    'ATD0',
    'ATE0',
    'ATH1',
    'ATM0',
    'ATS0',
    'ATAT1',
    'ATSP5',
    'ATAL',
    'ATIB10',
    'ATSH8110FC',
    'ATST20',
    'ATST64',
    'ATSW05',
    'ATWM221201',
  };

  static final RegExp _whitespace = RegExp(r'\s');
  static final RegExp _service22 = RegExp(r'^22[0-9A-F]{4}[0-9A-F]*$');

  /// Returns the normalised command (uppercase, whitespace removed) or throws [ConsultIISafetyError].
  static String validate(String command) {
    final String text = command.toUpperCase().replaceAll(_whitespace, '');
    if (allowedAT.contains(text) || _service22.hasMatch(text)) return text;
    throw ConsultIISafetyError(command);
  }

  static bool isAllowed(String command) {
    try {
      validate(command);
      return true;
    } on ConsultIISafetyError {
      return false;
    }
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Frames and parsing
// ---------------------------------------------------------------------------------------------------------------

/// One positive service 22 reply. `data` excludes the 62, the 2-byte id and the checksum.
final class ConsultIIFrame extends Value {
  final int id;
  final List<int> data;

  const ConsultIIFrame({required this.id, required this.data});

  /// Big-endian integer of `data` (0 when empty).
  int get rawValue {
    int value = 0;
    for (final int byte in data) {
      value = (value << 8) | (byte & 0xFF);
    }
    return value;
  }

  /// Hex of `data`, uppercase, no spaces (e.g. "0065").
  String get hex => data.map(ConsultIIHex.byte).join();

  @override
  List<Object?> get props => <Object?>[id, data];
}

sealed class ConsultIIParseResult extends Value {
  const ConsultIIParseResult();
}

final class ConsultIIPositive extends ConsultIIParseResult {
  final ConsultIIFrame frame;

  const ConsultIIPositive(this.frame);

  @override
  List<Object?> get props => <Object?>[frame];
}

final class ConsultIINegative extends ConsultIIParseResult {
  final int service;
  final int code;

  const ConsultIINegative({required this.service, required this.code});

  @override
  List<Object?> get props => <Object?>[service, code];
}

final class ConsultIIInvalid extends ConsultIIParseResult {
  final String why;

  const ConsultIIInvalid(this.why);

  @override
  List<Object?> get props => <Object?>[why];
}

/// Parses one adapter reply (ATH1, ATS0): "85FC10" + "62" + id(2) + data + checksum. Low 6 bits of byte 1 =
/// byte count from 62 through data. Checksum = sum of all previous bytes mod 256. Ignores spaces, "SEARCHING...",
/// "BUS INIT: OK" (with or without a line break after it) and a trailing ">".
abstract final class ConsultIIParser {
  static const List<String> _noise = <String>['SEARCHING', 'BUS INIT', 'OK', '>', '.', ':'];
  static final RegExp _lineBreaks = RegExp(r'[\r\n]+');
  static final RegExp _whitespace = RegExp(r'\s');
  static final RegExp _hexOnly = RegExp(r'^[0-9A-Fa-f]*$');

  static ConsultIIParseResult parse(String text) {
    final String upper = text.toUpperCase();
    if (upper.contains('ERROR')) return ConsultIIInvalid(_firstLine(upper));
    if (upper.contains('NO DATA')) return const ConsultIIInvalid('NO DATA');
    ConsultIIParseResult? negative;
    String? firstProblem;
    for (final String piece in upper.split(_lineBreaks)) {
      String line = piece;
      for (final String noise in _noise) {
        line = line.replaceAll(noise, '');
      }
      line = line.replaceAll(_whitespace, '');
      if (line.isEmpty) continue;
      final ConsultIIParseResult result = parseFrame(line);
      switch (result) {
        case ConsultIIPositive():
          return result;
        case ConsultIINegative():
          negative ??= result;
        case ConsultIIInvalid(:final String why):
          firstProblem ??= why;
      }
    }
    return negative ?? ConsultIIInvalid(firstProblem ?? 'empty reply');
  }

  /// `hex` is compact uppercase text of one frame.
  static ConsultIIParseResult parseFrame(String hex) {
    if (hex.length % 2 != 0 || !_hexOnly.hasMatch(hex)) {
      return ConsultIIInvalid('not hex: $hex');
    }
    final List<int> bytes = <int>[
      for (int i = 0; i + 2 <= hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
    ];
    if (bytes.length < 4 || (bytes[0] & 0xC0) != 0x80) return ConsultIIInvalid('bad header: $hex');
    final int count = bytes[0] & 0x3F;
    final int payloadEnd = 3 + count;
    final bool hasChecksum = bytes.length == payloadEnd + 1;
    if (count < 1 || !(hasChecksum || bytes.length == payloadEnd)) {
      return ConsultIIInvalid('bad length: $hex');
    }
    if (hasChecksum) {
      int sum = 0;
      for (int i = 0; i < payloadEnd; i++) {
        sum = (sum + bytes[i]) & 0xFF;
      }
      if (sum != bytes[payloadEnd]) return ConsultIIInvalid('bad checksum: $hex');
    }
    final List<int> payload = bytes.sublist(3, payloadEnd);
    if (payload[0] == 0x7F) {
      if (payload.length < 3) return ConsultIIInvalid('short negative reply: $hex');
      return ConsultIINegative(service: payload[1], code: payload[2]);
    }
    // A positive frame must carry its checksum.
    if (!hasChecksum) return ConsultIIInvalid('missing checksum: $hex');
    if (payload[0] != 0x62 || payload.length < 3) return ConsultIIInvalid('not a service 22 reply: $hex');
    final int id = (payload[1] << 8) | payload[2];
    return ConsultIIPositive(ConsultIIFrame(id: id, data: payload.sublist(3)));
  }

  static String _firstLine(String text) {
    for (final String piece in text.split(_lineBreaks)) {
      final String line = piece.trim();
      if (line.isNotEmpty) return line;
    }
    return text;
  }
}

abstract final class ConsultIIHex {
  static String byte(int value) => (value & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0');

  static String id(int value) => value.toRadixString(16).toUpperCase().padLeft(4, '0');
}

// ---------------------------------------------------------------------------------------------------------------
// Candidates
// ---------------------------------------------------------------------------------------------------------------

extension ConsultIIConfidenceText on ConsultIIConfidence {
  String get text => switch (this) {
        ConsultIIConfidence.confirmed => 'confirmed',
        ConsultIIConfidence.verifyOnDrive => 'verify on drive',
        ConsultIIConfidence.unconfirmed => 'unconfirmed',
      };
}

/// What a Consult id carries. Only `value` rows have a numeric conversion.
enum ConsultIIKind {
  /// Numeric value with a formula (see `confidence`).
  value,

  /// Status/switch bit-flag word: shown as hex + binary, no names.
  bitFlags,

  /// Static information, read once per session.
  staticInfo,

  /// Meaning not known: raw only.
  unknown,
}

/// Live screen grouping.
enum ConsultIILiveSection {
  confirmed,
  unconfirmed,
  raw;

  String get title => switch (this) {
        ConsultIILiveSection.confirmed => 'Confirmed',
        ConsultIILiveSection.unconfirmed => 'Unconfirmed',
        ConsultIILiveSection.raw => 'Raw (bit flags, static, unknown)',
      };
}

typedef ConsultIITransform = double Function(int raw);

/// `transform` is null for ids with no hypothesis (candidate value null).
final class ConsultIICandidate {
  final int id;
  final String label;
  final String unit;
  final ConsultIITransform? transform;
  final ConsultIIConfidence confidence;
  final ConsultIIKind kind;

  ConsultIICandidate({
    required this.id,
    required this.label,
    required this.unit,
    required this.transform,
    this.confidence = ConsultIIConfidence.unconfirmed,
    ConsultIIKind? kind,
  }) : kind = kind ?? (transform == null ? ConsultIIKind.unknown : ConsultIIKind.value);

  double? value(int raw) => transform?.call(raw);

  /// Confirmed = value confirmed or verify-on-drive; Unconfirmed = value unconfirmed; Raw = everything else.
  ConsultIILiveSection get section {
    if (kind != ConsultIIKind.value) return ConsultIILiveSection.raw;
    return confidence == ConsultIIConfidence.unconfirmed
        ? ConsultIILiveSection.unconfirmed
        : ConsultIILiveSection.confirmed;
  }
}

abstract final class ConsultIICandidates {
  /// Polled every cycle, in this order.
  static const List<int> fastIDs = <int>[0x1201, 0x1101, 0x1103, 0x1102, 0x1209];

  static const List<int> valueSlowIDs = <int>[
    0x110D, 0x1123, 0x1124, 0x1125, 0x1126, 0x1147, 0x1148, 0x1150, //
    0x1204, 0x1206, 0x1207, 0x1208, 0x121B, 0x121C, //
    0x120D, 0x120E, 0x120F, 0x1210, 0x1221, 0x1222,
  ];
  static const List<int> unconfirmedIDs = <int>[0x1118, 0x1119, 0x1108, 0x1110];
  static const List<int> unknownIDs = <int>[0x1106, 0x112D, 0x112E];
  static const List<int> bitFlagIDs = <int>[
    0x1302, 0x1303, 0x1304, 0x1305, 0x1306, 0x1307, 0x1308, 0x130A, 0x130B, 0x130F, //
  ];

  /// Polled one per cycle (round robin) after the fast ids, in this order.
  static const List<int> slowIDs = <int>[...valueSlowIDs, ...unconfirmedIDs, ...unknownIDs, ...bitFlagIDs];

  /// Read once per session.
  static const List<int> staticIDs = <int>[0x1100, 0x1120, 0x1140, 0x1200, 0x1220, 0x1300];

  /// Every id the live screen reads, in row order.
  static const List<int> pollIDs = <int>[...fastIDs, ...slowIDs, ...staticIDs];

  static double _halfHundredths(int raw) => raw * 0.005;
  static double _hundredths(int raw) => raw * 0.01;
  static double _per2048(int raw) => raw / 2048;
  static double _minus100(int raw) => (raw - 100).toDouble();
  static double _times12Half(int raw) => raw * 12.5;
  static double _plain(int raw) => raw.toDouble();

  static ConsultIICandidate _known(
    int id,
    String label,
    String unit,
    ConsultIIConfidence confidence,
    ConsultIITransform transform,
  ) =>
      ConsultIICandidate(id: id, label: label, unit: unit, transform: transform, confidence: confidence);

  static const ConsultIIConfidence _confirmed = ConsultIIConfidence.confirmed;
  static const ConsultIIConfidence _unconfirmed = ConsultIIConfidence.unconfirmed;

  static final List<ConsultIICandidate> _values = <ConsultIICandidate>[
    // Confirmed against a reference scanner (raw -> value in the comments).
    _known(0x1201, 'Engine speed', 'rpm', _confirmed, _times12Half), // 69 -> 862.5
    _known(0x1101, 'Coolant temp', 'C', _confirmed, (int raw) => (raw - 50).toDouble()), // 129 -> 79
    _known(0x1103, 'Battery voltage', 'V', _confirmed, (int raw) => raw * 0.08), // 175 -> 14.0
    _known(0x1204, 'MAF voltage', 'V', _confirmed, _halfHundredths), // 330 -> 1.65
    _known(0x1209, 'MAF air flow', 'g/s', _confirmed, _hundredths), // 868 -> 8.68
    _known(0x1206, 'Injection pulse #1', 'ms', _confirmed, _hundredths), // 342 -> 3.42
    _known(0x1207, 'Injection pulse #2', 'ms', _confirmed, _hundredths), // 343 -> 3.43
    _known(0x1208, 'Base injection', 'ms', _confirmed, _per2048), // 12629 -> 6.17
    _known(0x121B, 'Base inj. high threshold', 'ms', _confirmed, _per2048), // 9175 -> 4.48
    _known(0x121C, 'Base inj. low threshold', 'ms', _confirmed, _per2048), // 11346 -> 5.54
    _known(0x120D, 'Accel pedal sensor 1', 'V', _confirmed, _halfHundredths), // 101 -> 0.505
    _known(0x120E, 'Accel pedal sensor 2', 'V', _confirmed, _halfHundredths), // 102 -> 0.51
    _known(0x120F, 'Throttle sensor 1', 'V', _confirmed, _halfHundredths), // 138 -> 0.69
    _known(0x1210, 'Throttle sensor 2', 'V', _confirmed, _halfHundredths), // 123 -> 0.615
    _known(0x1221, 'Lowest MAF voltage', 'V', _confirmed, _halfHundredths), // 276 -> 1.38
    _known(0x1222, 'Highest MAF voltage', 'V', _confirmed, _halfHundredths), // 294 -> 1.47
    _known(0x1123, 'Short fuel trim B1', '%', _confirmed, _minus100), // 95 -> -5
    _known(0x1124, 'Short fuel trim B2', '%', _confirmed, _minus100),
    _known(0x1125, 'Long fuel trim B1', '%', _confirmed, _minus100), // 93 -> -7
    _known(0x1126, 'Long fuel trim B2', '%', _confirmed, _minus100), // 94 -> -6
    _known(0x1147, 'Lowest STFT B1', '%', _confirmed, _minus100), // 75 -> -25
    _known(0x1148, 'Highest STFT B1', '%', _confirmed, _minus100), // 125 -> 25
    _known(0x1150, 'O2 heater duty', '%', _confirmed, (int raw) => (raw * 10).toDouble()), // 11 -> 110
    _known(0x110D, 'Idle RPM setpoint', 'rpm', _confirmed, _times12Half), // 66 -> 825
    // Checked on a drive: raw x1 read half the speedometer, so raw x2.
    _known(0x1102, 'Vehicle speed', 'km/h', _confirmed, (int raw) => (raw * 2).toDouble()), // 30 -> 60
    // Likely, not yet confirmed.
    _known(0x1118, 'O2 sensor 1 B1', 'V', _unconfirmed, _hundredths),
    _known(0x1119, 'O2 sensor 1 B2', 'V', _unconfirmed, _hundredths),
    _known(0x1108, 'Ignition timing (raw)', '', _unconfirmed, _plain),
    _known(0x1110, 'Idle corr. / EVAP (raw)', '', _unconfirmed, _plain),
  ];

  /// Formulas keyed by id. Every polled id has an entry.
  static final Map<int, ConsultIICandidate> all = Map<int, ConsultIICandidate>.unmodifiable(<int, ConsultIICandidate>{
    for (final int id in unknownIDs)
      id: ConsultIICandidate(id: id, label: 'unknown', unit: '', transform: null, kind: ConsultIIKind.unknown),
    for (final int id in bitFlagIDs)
      id: ConsultIICandidate(id: id, label: 'bit flags', unit: '', transform: null, kind: ConsultIIKind.bitFlags),
    for (final int id in staticIDs)
      id: ConsultIICandidate(id: id, label: 'static', unit: '', transform: null, kind: ConsultIIKind.staticInfo),
    for (final ConsultIICandidate candidate in _values) candidate.id: candidate,
  });

  static ConsultIICandidate candidate(int id) =>
      all[id] ?? ConsultIICandidate(id: id, label: 'unknown', unit: '', transform: null);

  static final RegExp _hexOnly = RegExp(r'^[0-9A-Fa-f]+$');

  /// "20BF" as 4-bit binary groups: "0010 0000 1011 1111" (width follows the hex length). '' when not hex or
  /// wider than 64 bits.
  static String binary(String hex) {
    if (!_hexOnly.hasMatch(hex)) return '';
    final BigInt value = BigInt.parse(hex, radix: 16);
    if (value.bitLength > 64) return '';
    final String bits = value.toRadixString(2).padLeft(math.max(4, hex.length * 4), '0');
    return <String>[
      for (int i = 0; i < bits.length; i += 4) bits.substring(i, math.min(i + 4, bits.length)),
    ].join(' ');
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Rows
// ---------------------------------------------------------------------------------------------------------------

extension ConsultIIRowInfo on ConsultIIRow {
  /// "1201".
  String get idHex => ConsultIIHex.id(id);

  /// What this id carries (value / bit flags / static / unknown).
  ConsultIIKind get kind => ConsultIICandidates.candidate(id).kind;

  /// Raw data as binary groups ('' until the first reply).
  String get rawBinary => ConsultIICandidates.binary(rawHex);
}

// ---------------------------------------------------------------------------------------------------------------
// Session
// ---------------------------------------------------------------------------------------------------------------

/// Single-consumer stream that keeps only the newest `capacity` events while nobody listens (or while paused).
final class _NewestStream<T> {
  final int capacity;
  final List<T> _waiting = <T>[];
  final StreamController<T> _controller = StreamController<T>();

  _NewestStream(this.capacity) {
    _controller.onListen = _flush;
    _controller.onResume = _flush;
  }

  Stream<T> get stream => _controller.stream;

  void add(T event) {
    if (_controller.hasListener && !_controller.isPaused) {
      _controller.add(event);
      return;
    }
    _waiting.add(event);
    if (_waiting.length > capacity) _waiting.removeAt(0);
  }

  void _flush() {
    final List<T> events = List<T>.of(_waiting);
    _waiting.clear();
    events.forEach(_controller.add);
  }
}

/// Ends the run with a failure text for the user.
final class _StopRun implements Exception {
  final String message;

  const _StopRun(this.message);
}

sealed class _OpenOutcome {
  const _OpenOutcome();
}

final class _Opened extends _OpenOutcome {
  const _Opened();
}

final class _OpenFailed extends _OpenOutcome {
  final TransportError error;

  const _OpenFailed(this.error);
}

final class _OpenTimedOut extends _OpenOutcome {
  const _OpenTimedOut();
}

String _transportErrorText(TransportError error) => switch (error.kind) {
      TransportErrorKind.notConnected => 'not connected',
      TransportErrorKind.unavailable => 'Bluetooth unavailable (${error.unavailable?.name ?? 'unknown'})',
      TransportErrorKind.noSerialCharacteristic => 'no serial characteristic',
      TransportErrorKind.writeFailed => 'write failed: ${error.message ?? ''}',
      TransportErrorKind.openFailed => error.message ?? 'open failed',
      TransportErrorKind.cancelled => 'cancelled',
    };

double _secondsBetween(DateTime later, DateTime earlier) => later.difference(earlier).inMicroseconds / 1e6;

Duration _durationOf(double seconds) => Duration(microseconds: (seconds * 1e6).round());

/// Polls a Nissan ECU over Consult II. Read-only. `transport.inbound` has a single consumer, so use one session per
/// transport instance; the session may be started again after it stopped.
final class ConsultIISession implements ConsultSession {
  static const List<String> initCommands = <String>[
    'ATZ', 'ATD0', 'ATE0', 'ATH1', 'ATM0', 'ATS0', 'ATAT1', 'ATSP5', 'ATAL', 'ATIB10', 'ATSH8110FC', 'ATST20', //
    'ATSW05',
  ];
  static const String startRequest = '2212010401';
  static const int startAttempts = 3;
  static const List<String> keepAliveCommands = <String>['ATWM221201', 'ATST64'];

  /// Pause when a cycle has nothing to poll (no visible rows); the adapter keepalive covers the ECU.
  static const Duration idlePause = Duration(milliseconds: 100);

  /// This many consecutive non-ok replies in the poll loop ends the session as failed.
  static const int maxConsecutiveFailures = 20;
  static const int maxSilentTries = 3;

  /// Seconds.
  static const double rateWindow = 10;

  /// "22" + id + "1" (trailing 1 = expected reply count).
  static String pollCommand(int id) => '22${ConsultIIHex.id(id)}1';

  /// Ids polled in cycle `cycle` (0-based), in order: all `fast` ids, then ONE `slow` id round-robin, then every
  /// `once` id (the session passes only the once ids not read yet). Duplicates are dropped. Without lists the
  /// default ones are used, with the static ids in cycle 0.
  static List<int> pollIDs({required int cycle, List<int>? fast, List<int>? slow, List<int>? once}) {
    final List<int> fastList = fast ?? ConsultIICandidates.fastIDs;
    final List<int> slowList = slow ?? ConsultIICandidates.slowIDs;
    final List<int> onceList = once ?? (cycle == 0 ? ConsultIICandidates.staticIDs : const <int>[]);
    final Set<int> ids = <int>{...fastList};
    if (slowList.isNotEmpty) ids.add(slowList[cycle % slowList.length]);
    ids.addAll(onceList);
    return ids.toList();
  }

  /// Seconds between two reads of the same background id: at most 0.5 requests/s for all of them together.
  static double backgroundInterval(int count) => math.max(10, 2 * count).toDouble();

  /// The background id to read now, or null. Reads are spread evenly; the id read longest ago goes first.
  static int? backgroundDue({
    required List<int> ids,
    required Map<int, DateTime> lastRead,
    required DateTime? lastAny,
    required DateTime now,
  }) {
    if (ids.isEmpty) return null;
    final double spacing = backgroundInterval(ids.length) / ids.length;
    if (lastAny != null && _secondsBetween(now, lastAny) < spacing) return null;
    int? oldest;
    DateTime? oldestDate;
    for (final int id in ids) {
      final DateTime? date = lastRead[id];
      if (date == null) return id;
      if (oldestDate == null || date.isBefore(oldestDate)) {
        oldest = id;
        oldestDate = date;
      }
    }
    return oldest;
  }

  /// Plain text table of `rows` (shared from the live screen).
  static String tableTextFor(List<ConsultIIRow> rows) {
    String pad(String text, int width) => text.length >= width ? '$text ' : text.padRight(width);
    final List<String> lines = <String>[
      'Consult II values (level per row: confirmed / verify on drive / unconfirmed)',
      '${pad('ID', 6)}${pad('RAW HEX', 10)}${pad('RAW DEC', 9)}${pad('LABEL', 20)}${pad('LEVEL', 17)}VALUE',
    ];
    for (final ConsultIIRow row in rows) {
      final String dec = row.rawDecimal?.toString() ?? '-';
      final String hex = row.rawHex.isEmpty ? '-' : row.rawHex;
      final double? candidate = row.candidateValue;
      final String value;
      if (candidate != null) {
        value = '${candidate.toStringAsFixed(2)}${row.unit.isEmpty ? '' : ' ${row.unit}'}';
      } else if (row.kind == ConsultIIKind.bitFlags && row.rawHex.isNotEmpty) {
        value = row.rawBinary;
      } else {
        value = '-';
      }
      final String status = row.status == 'ok' ? '' : '  (${row.status})';
      lines.add('${pad(row.idHex, 6)}${pad(hex, 10)}${pad(dec, 9)}${pad(row.label, 20)}'
          '${pad(row.confidence.text, 17)}$value$status');
    }
    return lines.join('\n');
  }

  static ConsultIIRow _freshRow(int id) {
    final ConsultIICandidate candidate = ConsultIICandidates.candidate(id);
    return ConsultIIRow(
      id: id,
      label: candidate.label,
      unit: candidate.unit,
      confidence: candidate.confidence,
      status: 'waiting',
    );
  }

  final OBDTransport _transport;
  final TimeSource _time;
  final Duration _requestTimeout;
  final Duration _openTimeout;

  List<int> _fastIDs;
  List<int> _slowIDs;
  List<int> _onceIDs;

  /// Ids read once every `PollScheduler.focusCoolantInterval`, between cycles.
  List<int> _timedIDs = <int>[];
  final Map<int, DateTime> _timedLast = <int, DateTime>{};

  /// Once ids already attempted this session (not polled again).
  final Set<int> _onceDone = <int>{};

  /// Ids behind graphs that are not on screen: at most one read between cycles, <= 0.5 requests/s in total.
  List<int> _backgroundIDs = <int>[];
  final Map<int, DateTime> _backgroundLast = <int, DateTime>{};
  DateTime? _backgroundLastAny;

  /// Ids the ECU rejected, and unanswered tries per id, while the id never gave a value in this session.
  final Set<int> _rejectedIDs = <int>{};
  final Map<int, int> _silentTries = <int, int>{};

  /// Completion times of the answered requests of the last `rateWindow` seconds.
  final List<DateTime> _completions = <DateTime>[];

  final _NewestStream<List<ConsultIIRow>> _updates = _NewestStream<List<ConsultIIRow>>(1);
  final _NewestStream<ConsultIIState> _states = _NewestStream<ConsultIIState>(8);
  ConsultIIState _state = const ConsultIdle();
  final Map<int, ConsultIIRow> _rowsByID = <int, ConsultIIRow>{};

  Future<void>? _run;
  CancelToken? _runToken;

  // Reply plumbing.
  final ResponseAccumulator _accumulator = ResponseAccumulator();
  final List<String> _pending = <String>[];
  Completer<String?>? _waiter;
  StreamSubscription<Uint8List>? _inbound;

  /// `fastIDs` are polled every cycle, `slowIDs` one per cycle round-robin, `onceIDs` once per session.
  /// Defaults: the full candidate list.
  ConsultIISession({
    required OBDTransport transport,
    required TimeSource time,
    Duration requestTimeout = const Duration(seconds: 2),
    Duration openTimeout = const Duration(seconds: 20),
    List<int>? fastIDs,
    List<int>? slowIDs,
    List<int>? onceIDs,
  })  : _transport = transport,
        _time = time,
        _requestTimeout = requestTimeout,
        _openTimeout = openTimeout,
        _fastIDs = List<int>.of(fastIDs ?? ConsultIICandidates.fastIDs),
        _slowIDs = List<int>.of(slowIDs ?? ConsultIICandidates.slowIDs),
        _onceIDs = List<int>.of(onceIDs ?? ConsultIICandidates.staticIDs) {
    _resetRows();
  }

  // Public API

  ConsultIIState get state => _state;

  @override
  Stream<List<ConsultIIRow>> get updates => _updates.stream;

  @override
  Stream<ConsultIIState> get stateStream => _states.stream;

  /// Opens the transport and starts init + polling in the background. Returns immediately.
  @override
  void start() {
    if (_run != null) return;
    _resetRows();
    _onceDone.clear();
    _backgroundLast.clear();
    _backgroundLastAny = null;
    _rejectedIDs.clear();
    _silentTries.clear();
    _completions.clear();
    _updates.add(snapshot());
    _setState(const ConsultConnecting());
    final CancelToken token = CancelToken();
    _runToken = token;
    _run = _runSession(token);
  }

  /// Cancels polling, closes the transport and waits for the run to end. State becomes idle (unless failed).
  @override
  Future<void> stop() async {
    final Future<void>? run = _run;
    if (run == null) return;
    _runToken?.cancel();
    await run;
  }

  /// Replaces the poll lists (takes effect from the next cycle). New ids get fresh rows; existing rows are kept.
  /// `once` null keeps the current once list; once ids already read are not read again.
  /// `timed` ids are read right away and then every 5 s, whatever the cycle length.
  /// `background` ids are read rarely (see [backgroundInterval]); calling this again does not make them due.
  @override
  void setPollIDs({
    required List<int> fast,
    required List<int> slow,
    List<int>? once,
    List<int> timed = const <int>[],
    List<int> background = const <int>[],
  }) {
    _backgroundIDs = List<int>.of(background);
    _fastIDs = List<int>.of(fast);
    _slowIDs = List<int>.of(slow);
    _timedIDs = List<int>.of(timed);
    _timedLast.clear();
    if (once != null) _onceIDs = List<int>.of(once);
    for (final int id in _orderedIDs) {
      _rowsByID.putIfAbsent(id, () => _freshRow(id));
    }
  }

  /// Ids that never gave a value in this session and were rejected or stayed silent [maxSilentTries] times.
  @override
  Set<int> refusedIDs() => <int>{
        ..._rejectedIDs,
        for (final MapEntry<int, int> entry in _silentTries.entries)
          if (entry.value >= maxSilentTries) entry.key,
      };

  /// Answered requests per second over the last 10 s. Null until 2 s were measured.
  @override
  double? requestRate() {
    final DateTime now = _time.now();
    final List<DateTime> recent =
        _completions.where((DateTime date) => _secondsBetween(now, date) <= rateWindow).toList();
    if (recent.length < 2) return null;
    final double span = _secondsBetween(now, recent.first);
    return span >= 2 ? recent.length / span : null;
  }

  /// Current poll lists (fast, slow).
  @override
  ({List<int> fast, List<int> slow}) pollLists() => (fast: List<int>.of(_fastIDs), slow: List<int>.of(_slowIDs));

  /// Rows in poll order.
  @override
  List<ConsultIIRow> snapshot() {
    final List<ConsultIIRow> rows = <ConsultIIRow>[];
    for (final int id in _orderedIDs) {
      final ConsultIIRow? row = _rowsByID[id];
      if (row != null) rows.add(row);
    }
    return rows;
  }

  @override
  String tableText() => tableTextFor(snapshot());

  // Run

  Set<int> get _orderedIDs => <int>{..._fastIDs, ..._slowIDs, ..._timedIDs, ..._onceIDs, ..._backgroundIDs};

  void _resetRows() {
    _rowsByID.clear();
    for (final int id in _orderedIDs) {
      _rowsByID[id] = _freshRow(id);
    }
  }

  void _setState(ConsultIIState state) {
    _state = state;
    _states.add(state);
  }

  Future<void> _runSession(CancelToken token) async {
    final String? failure = await _openTransportWithRetry(token);
    if (failure != null) {
      await _closeTransport();
      _finish(token.isCancelled ? const ConsultIdle() : ConsultFailed(failure));
      return;
    }
    // The inbound stream can be listened to only once, so the subscription lives as long as the session.
    _inbound ??= _transport.inbound.listen(_feed);
    ConsultIIState outcome;
    try {
      await _initialise(token);
      _setState(const ConsultRunning());
      await _pollLoop(token);
      outcome = const ConsultIdle();
    } on _StopRun catch (stop) {
      outcome = ConsultFailed(stop.message);
    } on Object catch (error) {
      outcome = ConsultFailed('$error');
    }
    await _closeTransport();
    _finish(token.isCancelled ? const ConsultIdle() : outcome);
  }

  Future<void> _closeTransport() async {
    try {
      await _transport.close();
    } on Object {
      // Closing is best effort: the run ends either way.
    }
  }

  void _finish(ConsultIIState state) {
    final Completer<String?>? waiter = _waiter;
    if (waiter != null) _resolve(waiter, null);
    _run = null;
    _runToken = null;
    _setState(state);
  }

  /// Opens the transport, retrying once after 2 s. Returns null on success, otherwise the failure text.
  Future<String?> _openTransportWithRetry(CancelToken token) async {
    String failure = 'Could not open the adapter';
    for (int attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) {
        await _closeTransport();
        try {
          await _time.sleep(const Duration(seconds: 2), cancel: token);
        } on CancelledException {
          return 'Cancelled';
        }
      }
      if (token.isCancelled) return 'Cancelled';
      final DateTime started = _time.now();
      final _OpenOutcome outcome = await _openTransport(token);
      if (token.isCancelled) return 'Cancelled';
      final String elapsed = _secondsBetween(_time.now(), started).toStringAsFixed(1);
      switch (outcome) {
        case _Opened():
          return null;
        case _OpenFailed(:final TransportError error):
          failure = 'Could not open the adapter: ${_transportErrorText(error)} after $elapsed s';
        case _OpenTimedOut():
          failure = 'Could not open the adapter: timed out after $elapsed s';
      }
    }
    return failure;
  }

  /// First of: opened, failed, time limit, cancelled. The caller closes the transport unless it is opened, which
  /// ends an open that is still pending; its late result is ignored.
  Future<_OpenOutcome> _openTransport(CancelToken token) async {
    final Completer<_OpenOutcome> result = Completer<_OpenOutcome>();
    final CancelToken timer = CancelToken();
    void finish(_OpenOutcome outcome) {
      if (!result.isCompleted) result.complete(outcome);
    }

    final void Function() removeCancel = token.onCancel(() => finish(const _OpenTimedOut()));
    unawaited(Future<void>.sync(_transport.open).then<void>(
      (void value) => finish(const _Opened()),
      onError: (Object error, StackTrace stack) => finish(
        _OpenFailed(error is TransportError ? error : const TransportError(TransportErrorKind.notConnected)),
      ),
    ));
    unawaited(_time.sleep(_openTimeout, cancel: timer).then<void>(
          (void value) => finish(const _OpenTimedOut()),
          onError: (Object error, StackTrace stack) {},
        ));
    final _OpenOutcome outcome = await result.future;
    timer.cancel();
    removeCancel();
    return outcome;
  }

  Future<void> _initialise(CancelToken token) async {
    for (final String command in initCommands) {
      await _setup(command, command == 'ATZ' ? const Duration(seconds: 5) : _requestTimeout, token);
    }
    bool started = false;
    for (int attempt = 0; attempt < startAttempts && !started; attempt++) {
      final String? raw = await _exchange(startRequest, const Duration(seconds: 8), token);
      if (raw == null) continue;
      final ConsultIIParseResult reply = ConsultIIParser.parse(raw);
      if (reply is ConsultIIPositive && reply.frame.id == 0x1201) {
        _apply(0x1201, raw);
        started = true;
      }
    }
    if (!started) throw const _StopRun('ECU did not answer (BUS INIT failed $startAttempts times)');
    for (final String command in keepAliveCommands) {
      await _setup(command, _requestTimeout, token);
    }
  }

  Future<void> _setup(String command, Duration timeout, CancelToken token) async {
    final String? raw = await _exchange(command, timeout, token);
    if (raw == null) throw _StopRun('Adapter did not answer $command');
    if (raw.contains('?')) throw _StopRun('Adapter refused $command');
  }

  Future<void> _pollLoop(CancelToken token) async {
    int cycle = 0;
    int failures = 0;
    while (!token.isCancelled) {
      final List<int> pendingOnce = _onceIDs.where((int id) => !_onceDone.contains(id)).toList();
      final DateTime now = _time.now();
      final List<int> due =
          _timedIDs.where((int id) => PollScheduler.focusCoolantDue(last: _timedLast[id], now: now)).toList();
      for (final int id in due) {
        _timedLast[id] = now;
      }
      final List<int> ids =
          pollIDs(cycle: cycle, fast: _fastIDs, slow: _slowIDs, once: <int>[...due, ...pendingOnce]);
      _onceDone.addAll(pendingOnce);
      if (ids.isEmpty) await _time.sleep(idlePause, cancel: token);
      for (final int id in ids) {
        final String? raw = await _exchange(pollCommand(id), _requestTimeout, token);
        final bool answered = _apply(id, raw);
        _noteReply(id: id, answered: answered, linkWasUp: failures == 0);
        failures = answered ? 0 : failures + 1;
        if (failures >= maxConsecutiveFailures) {
          throw _StopRun('Lost ECU connection ($failures requests without a reply)');
        }
      }
      await _pollBackground(linkIsUp: failures == 0, token: token);
      cycle += 1;
    }
  }

  /// At most one background read per cycle. A silent background id never counts as a lost connection.
  Future<void> _pollBackground({required bool linkIsUp, required CancelToken token}) async {
    if (!linkIsUp) return;
    final Set<int> refused = refusedIDs();
    final List<int> ids = _backgroundIDs.where((int id) => !refused.contains(id)).toList();
    final DateTime now = _time.now();
    final DateTime? lastAny = _backgroundLastAny;
    final int? id = backgroundDue(ids: ids, lastRead: _backgroundLast, lastAny: lastAny, now: now);
    if (id == null) return;
    _backgroundLast[id] = now;
    // Count from the planned time, not the slightly later cycle, so reads do not drift apart.
    final double spacing = backgroundInterval(ids.length) / ids.length;
    final DateTime planned = lastAny == null ? now : lastAny.add(_durationOf(spacing));
    _backgroundLastAny = _secondsBetween(now, planned) < spacing ? planned : now;
    final String? raw = await _exchange(pollCommand(id), _requestTimeout, token);
    _noteReply(id: id, answered: _apply(id, raw), linkWasUp: true);
  }

  /// Request rate and refused bookkeeping. Silence only counts against an id while the link works.
  void _noteReply({required int id, required bool answered, required bool linkWasUp}) {
    if (answered) {
      final DateTime now = _time.now();
      _completions.add(now);
      _completions.removeWhere((DateTime date) => _secondsBetween(now, date) > rateWindow);
    }
    final ConsultIIRow? row = _rowsByID[id];
    if (row == null) return;
    if (row.sampleCount > 0) {
      _rejectedIDs.remove(id);
      _silentTries.remove(id);
    } else if (row.status == 'rejected') {
      _rejectedIDs.add(id);
    } else if (!answered && linkWasUp) {
      _silentTries[id] = (_silentTries[id] ?? 0) + 1;
    }
  }

  /// Updates the row for `id`. Returns true for a positive or negative (rejected) reply.
  bool _apply(int id, String? raw) {
    final ConsultIIRow? row = _rowsByID[id];
    if (row == null) return false;
    ConsultIIFrame? frame;
    bool answered = false;
    String status = 'no reply';
    if (raw != null) {
      switch (ConsultIIParser.parse(raw)) {
        case ConsultIIPositive(frame: final ConsultIIFrame received):
          if (received.id == id) {
            frame = received;
            status = 'ok';
            answered = true;
          } else {
            status = 'invalid';
          }
        case ConsultIINegative():
          status = 'rejected';
          answered = true;
        case ConsultIIInvalid(:final String why):
          status = why == 'NO DATA' || why.contains('ERROR') ? 'no reply' : 'invalid';
      }
    }
    final ConsultIIFrame? value = frame;
    _rowsByID[id] = ConsultIIRow(
      id: id,
      rawHex: value == null ? row.rawHex : value.hex,
      rawDecimal: value == null ? row.rawDecimal : value.rawValue,
      label: row.label,
      candidateValue:
          value == null ? row.candidateValue : ConsultIICandidates.candidate(id).value(value.rawValue),
      unit: row.unit,
      confidence: row.confidence,
      lastUpdate: value == null ? row.lastUpdate : _time.now(),
      sampleCount: value == null ? row.sampleCount : row.sampleCount + 1,
      status: status,
    );
    _updates.add(snapshot());
    return answered;
  }

  // Exchange

  /// Safety-checked send; returns the reply text (without '>') or null on timeout.
  Future<String?> _exchange(String command, Duration timeout, CancelToken token) async {
    final String text = ConsultIISafety.validate(command);
    token.throwIfCancelled();
    _pending.clear();
    _accumulator.reset();
    try {
      await _transport.send('$text\r'.codeUnits);
    } on Object catch (error) {
      throw _StopRun('Send failed: $error');
    }
    final String? reply = await _waitReply(timeout, token);
    token.throwIfCancelled();
    return reply;
  }

  void _feed(Uint8List bytes) {
    if (_run == null) return;
    for (final String raw in _accumulator.append(bytes)) {
      if (raw.trim().isEmpty) continue;
      final Completer<String?>? waiter = _waiter;
      if (waiter != null) {
        _resolve(waiter, raw);
      } else {
        _pending.add(raw);
      }
    }
  }

  Future<String?> _waitReply(Duration timeout, CancelToken token) async {
    if (_pending.isNotEmpty) return _pending.removeAt(0);
    final Completer<String?> waiter = Completer<String?>();
    _waiter = waiter;
    final CancelToken timer = CancelToken();
    final void Function() removeCancel = token.onCancel(() => _resolve(waiter, null));
    unawaited(_time.sleep(timeout, cancel: timer).then<void>(
          (void value) => _resolve(waiter, null),
          onError: (Object error, StackTrace stack) {},
        ));
    final String? reply = await waiter.future;
    timer.cancel();
    removeCancel();
    return reply;
  }

  void _resolve(Completer<String?> waiter, String? value) {
    if (!identical(_waiter, waiter)) return;
    _waiter = null;
    waiter.complete(value);
  }
}
