// Port of ConsultProbe.swift. Pure logic for the read-only "Nissan Consult II probe": script, safety filter, reply
// classification and log formatting. Nothing here talks to hardware.
import '../interfaces.dart';

sealed class ProbeRejection extends Value {
  const ProbeRejection();
}

final class ProbeMalformed extends ProbeRejection {
  const ProbeMalformed();

  @override
  List<Object?> get props => const <Object?>[];
}

final class ProbeForbiddenAT extends ProbeRejection {
  const ProbeForbiddenAT(this.command);

  final String command;

  @override
  List<Object?> get props => <Object?>[command];
}

final class ProbeForbiddenService extends ProbeRejection {
  const ProbeForbiddenService(this.service);

  final int service;

  @override
  List<Object?> get props => <Object?>[service];
}

final class ProbeForbiddenSubFunction extends ProbeRejection {
  const ProbeForbiddenSubFunction(this.subFunction);

  final int subFunction;

  @override
  List<Object?> get props => <Object?>[subFunction];
}

/// Swift `Result<String, ProbeRejection>`.
sealed class ProbeValidation extends Value {
  const ProbeValidation();
}

final class ProbeAllowed extends ProbeValidation {
  const ProbeAllowed(this.command);

  /// The normalised text, which is what gets sent.
  final String command;

  @override
  List<Object?> get props => <Object?>[command];
}

final class ProbeRefused extends ProbeValidation {
  const ProbeRefused(this.reason);

  final ProbeRejection reason;

  @override
  List<Object?> get props => <Object?>[reason];
}

final RegExp _whitespace = RegExp(r'\s+');
final RegExp _newline = RegExp(r'[\r\n\u000B\u000C\u0085\u2028\u2029]');

String _compact(String s) => s.toUpperCase().replaceAll(_whitespace, '');

/// Probe-only safety filter. Allowed hex requests: services 01, 03, 09, 1A, 21, 22, 3E, StartCommunication 81 and
/// 10 with sub-function 81/C0/85. Allowed AT commands: ATZ, ATE0, ATL0, ATS1, ATH1, ATAL, ATST, ATSP, ATFI, ATSH,
/// ATIIA (2 hex digits), ATPC, ATDPN, ATI.
abstract final class ProbeSafety {
  static const Set<int> allowedReadServices = <int>{0x01, 0x03, 0x09, 0x1A, 0x21, 0x22, 0x3E};
  static const Set<int> allowedDiagSubFunctions = <int>{0x81, 0xC0, 0x85};
  static const int maxHexDigits = 16;

  static const Set<String> _exactAT = <String>{'Z', 'E0', 'L0', 'S1', 'H1', 'AL', 'FI', 'DPN', 'I', 'PC'};

  /// Prefix, then the shortest and longest allowed number of hex digits after it.
  static const List<(String, int, int)> _prefixAT = <(String, int, int)>[
    ('ST', 1, 2),
    ('SP', 1, 1),
    ('SH', 6, 6),
    ('IIA', 2, 2),
  ];

  static final RegExp _alphanumeric = RegExp(r'^[A-Z0-9]+$');
  static final RegExp _hex = RegExp(r'^[0-9A-Fa-f]+$');

  static const ProbeValidation _malformed = ProbeRefused(ProbeMalformed());

  /// Whitespace removed, uppercased. The normalised text is what gets sent.
  static ProbeValidation validate(String cmd) {
    final String text = _compact(cmd);
    if (!_alphanumeric.hasMatch(text)) return _malformed;

    if (text.startsWith('AT')) {
      final String rest = text.substring(2);
      if (_exactAT.contains(rest)) return ProbeAllowed(text);
      for (final (String prefix, int min, int max) in _prefixAT) {
        if (!rest.startsWith(prefix)) continue;
        final String arg = rest.substring(prefix.length);
        final bool ok = arg.length >= min && arg.length <= max && isHex(arg);
        return ok ? ProbeAllowed(text) : _malformed;
      }
      return ProbeRefused(ProbeForbiddenAT(text));
    }

    if (text.length < 2 || text.length > maxHexDigits || text.length.isOdd || !isHex(text)) return _malformed;
    final int service = int.parse(text.substring(0, 2), radix: 16);
    if (service == 0x81) return text.length == 2 ? ProbeAllowed(text) : _malformed;
    if (service == 0x10) {
      if (text.length != 4) return _malformed;
      final int sub = int.parse(text.substring(2), radix: 16);
      return allowedDiagSubFunctions.contains(sub)
          ? ProbeAllowed(text)
          : ProbeRefused(ProbeForbiddenSubFunction(sub));
    }
    if (!allowedReadServices.contains(service)) return ProbeRefused(ProbeForbiddenService(service));
    return ProbeAllowed(text);
  }

  static bool isHex(String s) => _hex.hasMatch(s);
}

final class ProbeStep extends Value {
  const ProbeStep({required this.command, required this.isRequest, required this.timeout});

  final String command;

  /// True for diagnostic requests (hex), false for AT/setup commands.
  final bool isRequest;

  /// Seconds.
  final double timeout;

  /// A positive reply to a Consult-type request (1A, 21, 22, 3E) ends the probe.
  bool get isConsultRequest {
    final String t = _compact(command);
    if (!isRequest || t.length < 2) return false;
    return const <String>{'1A', '21', '22', '3E'}.contains(t.substring(0, 2));
  }

  @override
  List<Object?> get props => <Object?>[command, isRequest, timeout];
}

final class ProbeBlock extends Value {
  const ProbeBlock({required this.title, required this.steps, required this.stopOnNoData});

  final String title;
  final List<ProbeStep> steps;

  /// Step 3 rule: stop the block after 2 consecutive NO DATA.
  final bool stopOnNoData;

  @override
  List<Object?> get props => <Object?>[title, steps, stopOnNoData];
}

/// Probe 2: ISO 9141-2 (ATSP3) only. Short, ordered, stops at the first positive Consult reply.
abstract final class ProbeScript {
  static const List<String> initCommands = <String>[
    'ATZ', 'ATE0', 'ATL0', 'ATS1', 'ATH1', 'ATAL', 'ATSTFF', 'ATSP3', //
  ];
  static const List<String> baseline = <String>['0100', 'ATDPN', '0900', '0902', '03'];
  static const List<String> defaultHeaderRequests = <String>[
    '1A 80', '1A 81', '21 01', '21 02', '21 03', '21 10', '21 11', '21 12', '21 20', '21 01', '22 12 01', '3E 01', //
  ];
  static const List<String> targets = <String>['10', '12', '01', '11'];
  static const List<String> headerForms = <String>['68', 'C1'];
  static const List<String> targetRequests = <String>['1A 80', '21 01', '21 02', '21 10', '22 12 01', '3E 01'];
  static const List<String> iiaAddresses = <String>['10', '12', '01'];
  static const List<String> iiaRequests = <String>['0100', '1A 80', '21 01', '21 10', '22 12 01'];
  static const String restoreIIA = 'ATIIA33';
  static const double normalTimeout = 3;
  static const double reinitTimeout = 8;

  /// "ATSH 68 10 F1" style header (spaces are removed by the safety filter).
  static String headerCommand({required String form, required String target}) => 'ATSH $form $target F1';

  static ProbeStep _setup(String c, [double t = normalTimeout]) =>
      ProbeStep(command: c, isRequest: false, timeout: t);

  static ProbeStep _request(String c, [double t = normalTimeout]) =>
      ProbeStep(command: c, isRequest: true, timeout: t);

  static List<ProbeBlock> blocks() => <ProbeBlock>[
    ProbeBlock(
      title: 'Init',
      steps: <ProbeStep>[for (final String c in initCommands) _setup(c, c == 'ATZ' ? 5 : 3)],
      stopOnNoData: false,
    ),
    ProbeBlock(
      title: 'Baseline',
      steps: <ProbeStep>[
        for (int i = 0; i < baseline.length; i++)
          baseline[i].startsWith('AT')
              ? _setup(baseline[i])
              : _request(baseline[i], i == 0 ? reinitTimeout : normalTimeout),
      ],
      stopOnNoData: false,
    ),
    ProbeBlock(
      title: 'Default header 68 6A F1',
      steps: <ProbeStep>[for (final String c in defaultHeaderRequests) _request(c)],
      stopOnNoData: false,
    ),
    for (final String t in targets)
      for (final String f in headerForms)
        ProbeBlock(
          title: 'Header $f $t F1',
          steps: <ProbeStep>[
            _setup(headerCommand(form: f, target: t)),
            for (final String c in targetRequests) _request(c),
          ],
          stopOnNoData: true,
        ),
    for (final String a in iiaAddresses)
      ProbeBlock(
        title: '5-baud init address $a',
        steps: <ProbeStep>[
          _setup('ATIIA $a'),
          _setup('ATPC', reinitTimeout),
          for (int i = 0; i < iiaRequests.length; i++)
            _request(iiaRequests[i], i == 0 ? reinitTimeout : normalTimeout),
        ],
        stopOnNoData: false,
      ),
    ProbeBlock(title: 'Restore', steps: <ProbeStep>[_setup(restoreIIA)], stopOnNoData: false),
  ];

  /// Planned number of steps (the "N of M" counter).
  static int get totalSteps => fullSequence().length;

  /// Every command of the full plan, in order (an upper bound; the runner stops early).
  static List<String> fullSequence() => <String>[
    for (final ProbeBlock b in blocks())
      for (final ProbeStep s in b.steps) s.command,
  ];
}

/// Per-block skip rules: 2 consecutive "BUS INIT: ...ERROR" skips the block; 2 consecutive NO DATA (or timeouts)
/// stop it when [stopOnNoData] is set.
final class ProbeBlockTracker {
  ProbeBlockTracker({required this.stopOnNoData});

  final bool stopOnNoData;
  int _busErrors = 0;
  int _noData = 0;

  /// Records a reply (null = timeout). Returns true when the rest of the block should be skipped.
  bool record({required String? raw}) {
    final String upper = (raw ?? '').toUpperCase();
    _busErrors = upper.contains('BUS INIT') && upper.contains('ERROR') ? _busErrors + 1 : 0;
    _noData = raw == null || upper.contains('NO DATA') ? _noData + 1 : 0;
    return _busErrors >= 2 || (stopOnNoData && _noData >= 2);
  }
}

sealed class ProbeReplyKind extends Value {
  const ProbeReplyKind();

  @override
  List<Object?> get props => const <Object?>[];
}

final class ProbePositive extends ProbeReplyKind {
  const ProbePositive();
}

final class ProbeNegative extends ProbeReplyKind {
  const ProbeNegative({required this.code});

  final int code;

  @override
  List<Object?> get props => <Object?>[code];
}

final class ProbeNoReply extends ProbeReplyKind {
  const ProbeNoReply();
}

final class ProbeOther extends ProbeReplyKind {
  const ProbeOther();
}

abstract final class ProbeReply {
  static const List<String> noReplyMarkers = <String>[
    'NO DATA', 'BUS INIT: ERROR', 'BUS INIT:ERROR', 'UNABLE TO CONNECT', 'CAN ERROR', //
    'BUS ERROR', 'DATA ERROR', 'FB ERROR', 'TIMEOUT',
  ];

  static final RegExp _gap = RegExp(r'[ \t]+');
  static final RegExp _hexByte = RegExp(r'^[0-9A-Fa-f]{2}$');

  /// Hex bytes of a line made only of 2-digit hex tokens; null otherwise.
  static List<int>? bytes({required String ofLine}) {
    final List<int> out = <int>[];
    for (final String t in ofLine.split(_gap)) {
      if (t.isEmpty) continue;
      if (!_hexByte.hasMatch(t)) return null;
      out.add(int.parse(t, radix: 16));
    }
    return out.isEmpty ? null : out;
  }

  /// [request] is hex text (spaces allowed). Positive means the first data byte is request service + 0x40.
  static ProbeReplyKind classify({required String request, required String raw}) {
    final String req = _compact(request);
    if (req.length < 2 || !_hexByte.hasMatch(req.substring(0, 2))) return const ProbeOther();
    final int service = int.parse(req.substring(0, 2), radix: 16);
    final int expected = (service + 0x40) & 0xFF;
    int? negative;
    for (final String line in raw.split(_newline)) {
      final List<int>? b = bytes(ofLine: line);
      if (b == null) continue;
      final List<int> candidates = <int>[
        if (b[0] >= 0x80)
          (b[0] & 0x3F) == 0 ? 4 : 3
        else if (b[0] == 0x48 || b[0] == 0x68)
          3, // ISO 9141-2: 3 header bytes then data
        0,
      ];
      for (final int o in candidates) {
        if (o >= b.length) continue;
        if (b[o] == expected) return const ProbePositive();
        if (b[o] == 0x7F && o + 1 < b.length && b[o + 1] == service) {
          negative = o + 2 < b.length ? b[o + 2] : 0;
        }
      }
    }
    if (negative != null) return ProbeNegative(code: negative);
    if (raw.trim().isEmpty || isFailureText(raw)) return const ProbeNoReply();
    return const ProbeOther();
  }

  /// Reply to an AT/other command that means "skip quickly".
  static bool isFailureText(String raw) {
    final String upper = raw.toUpperCase();
    return noReplyMarkers.any(upper.contains) || upper.split(_newline).any((String l) => l.trim() == '?');
  }
}

enum ProbeLogKind {
  tx('>'),
  rx('<'),
  note('#');

  const ProbeLogKind(this.marker);

  final String marker;
}

final class ProbeLogEntry extends Value {
  const ProbeLogEntry({required this.kind, required this.offset, required this.text});

  final ProbeLogKind kind;

  /// Seconds since the probe started.
  final double offset;
  final String text;

  @override
  List<Object?> get props => <Object?>[kind, offset, text];
}

abstract final class ProbeLogFormatter {
  static String line(ProbeLogEntry e) =>
      '[+${e.offset.toStringAsFixed(3).padLeft(8)}s] ${e.kind.marker} ${e.text}';

  static String format({
    required List<ProbeLogEntry> entries,
    required DateTime startedAt,
    required double totalSeconds,
    required String outcome,
  }) {
    // ISO8601DateFormatter prints whole seconds in UTC.
    final String started = '${startedAt.toUtc().toIso8601String().split('.').first}Z';
    return <String>[
      'Nissan Consult II probe (read-only)',
      'Started: $started',
      'Outcome: $outcome',
      'Total time: ${totalSeconds.toStringAsFixed(1)} s',
      '',
      ...entries.map(line),
    ].join('\n');
  }
}
