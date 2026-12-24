// response_parser.dart. Turns one raw ELM327 answer into a typed response
// (Swift: ELM327/ResponseParser.swift).

import '../interfaces.dart';

sealed class ELMResponse extends Value {
  const ELMResponse();

  @override
  List<Object?> get props => const [];
}

class ELMOk extends ELMResponse {
  const ELMOk();
}

class ELMText extends ELMResponse {
  const ELMText(this.text);

  final String text;

  @override
  List<Object?> get props => [text];
}

/// One payload per answering ECU, service echo included.
class ELMData extends ELMResponse {
  const ELMData(this.payloads);

  final List<List<int>> payloads;

  @override
  List<Object?> get props => [payloads];
}

class ELMNoData extends ELMResponse {
  const ELMNoData();
}

class ELMUnableToConnect extends ELMResponse {
  const ELMUnableToConnect();
}

class ELMBusInitError extends ELMResponse {
  const ELMBusInitError();
}

class ELMStopped extends ELMResponse {
  const ELMStopped();
}

class ELMCanError extends ELMResponse {
  const ELMCanError();
}

class ELMBufferFull extends ELMResponse {
  const ELMBufferFull();
}

class ELMBusBusy extends ELMResponse {
  const ELMBusBusy();
}

class ELMUnknownCommand extends ELMResponse {
  const ELMUnknownCommand();
}

class ELMErrorResponse extends ELMResponse {
  const ELMErrorResponse(this.message);

  final String message;

  @override
  List<Object?> get props => [message];
}

abstract final class ResponseParser {
  /// Message of the [ELMErrorResponse] for a well-formed answer to some other request.
  static const String mismatchMessage = 'mismatched response';

  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _lineBreak = RegExp(r'[\r\n]');
  static final RegExp _hexOnly = RegExp(r'^[0-9A-Fa-f]+$');
  static final RegExp _frameLine = RegExp(r'^[0-9A-Fa-f]{1,2}:');
  static final RegExp _lengthLine = RegExp(r'^[0-9A-Fa-f]{3}$');
  static final RegExp _questionMarks = RegExp(r'^\?+$');

  /// [command] is the request the answer belongs to.
  static ELMResponse parse(String raw, {required String command}) {
    final cmd = _compact(command).toUpperCase();
    final isAT = cmd.startsWith('AT');
    final isHexCommand = _hexOnly.hasMatch(cmd);

    final lines = <String>[];
    for (final part in raw.split(_lineBreak)) {
      final line = part.trim();
      if (line.isEmpty) continue;
      final upper = line.toUpperCase();
      if (upper.startsWith('SEARCHING')) continue;
      if (upper.contains('BUS INIT')) {
        if (upper.contains('ERROR')) return const ELMBusInitError();
        continue;
      }
      if (_compact(upper) == cmd) continue;
      lines.add(line);
    }

    for (final line in lines) {
      switch (line.toUpperCase()) {
        case 'NO DATA':
          return const ELMNoData();
        case 'UNABLE TO CONNECT':
          return const ELMUnableToConnect();
        case 'STOPPED':
          return const ELMStopped();
        case 'CAN ERROR':
          return const ELMCanError();
        case 'BUFFER FULL':
          return const ELMBufferFull();
        case 'BUS BUSY':
          return const ELMBusBusy();
      }
      if (_questionMarks.hasMatch(line)) return const ELMUnknownCommand();
    }

    if (isAT || !isHexCommand) {
      final content = lines.where((l) => l.toUpperCase() != 'OK').toList();
      if (content.isEmpty) {
        return lines.isEmpty && !isAT
            ? const ELMErrorResponse('empty response')
            : const ELMOk();
      }
      return ELMText(content.join('\n'));
    }
    return _parseOBD(lines, cmd);
  }

  static ELMResponse _parseOBD(List<String> lines, String cmd) {
    if (lines.isEmpty) return const ELMErrorResponse('empty response');
    final payloads = _hexPayloads(lines);
    final request = hexBytes(cmd.length.isEven ? cmd : cmd.substring(0, cmd.length - 1));
    if (request.isNotEmpty) {
      final idLength = request[0] == 0x22 ? 3 : (request.length >= 2 ? 2 : 1);
      final expected = <int>[
        (request[0] + 0x40) & 0xFF,
        ...request.skip(1).take(idLength - 1),
      ];
      final matching = payloads.where((p) => _startsWith(p, expected)).toList();
      if (matching.isNotEmpty) return ELMData(matching);
      for (final p in payloads) {
        if (p.length >= 3 && p[0] == 0x7F && p[1] == request[0]) {
          return ELMErrorResponse('negative response ${_hex(p.take(3))}');
        }
      }
    }
    if (payloads.isNotEmpty) return const ELMErrorResponse(mismatchMessage);
    return ELMErrorResponse(lines.first);
  }

  static bool _startsWith(List<int> payload, List<int> prefix) {
    if (payload.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (payload[i] != prefix[i]) return false;
    }
    return true;
  }

  /// Joins ISO-TP frames ("00A", "0: ...", "1: ...") and reads single lines.
  static List<List<int>> _hexPayloads(List<String> lines) {
    final out = <List<int>>[];
    var i = 0;
    while (i < lines.length) {
      final line = _compact(lines[i]);
      if (_frameLine.hasMatch(line)) {
        i += 1; // a frame without its length line
        continue;
      }
      final isLength = _lengthLine.hasMatch(line) &&
          i + 1 < lines.length &&
          _frameLine.hasMatch(_compact(lines[i + 1]));
      if (isLength) {
        final total = int.parse(line, radix: 16);
        final bytes = <int>[];
        i += 1;
        while (i < lines.length) {
          final frame = _compact(lines[i]);
          if (!_frameLine.hasMatch(frame)) break;
          bytes.addAll(hexBytes(frame.substring(frame.indexOf(':') + 1)));
          i += 1;
        }
        final cut = bytes.take(total).toList();
        if (cut.isNotEmpty) out.add(cut);
        continue;
      }
      if (line.length >= 2 && line.length.isEven && _hexOnly.hasMatch(line)) {
        out.add(hexBytes(line));
      }
      i += 1;
    }
    return out;
  }

  /// Hex digits to bytes; other characters are ignored.
  static List<int> hexBytes(String text) {
    final digits = text.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    final out = <int>[];
    for (var i = 0; i + 1 < digits.length; i += 2) {
      out.add(int.parse(digits.substring(i, i + 2), radix: 16));
    }
    return out;
  }

  static String _hex(Iterable<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0')).join(' ');

  static String _compact(String text) => text.replaceAll(_whitespace, '');
}
