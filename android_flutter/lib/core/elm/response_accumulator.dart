// response_accumulator.dart. Splits the ELM327 byte stream at the '>' prompt
// (Swift: ELM327/ResponseAccumulator.swift).

import 'dart:convert';

class ResponseAccumulator {
  final List<int> _buffer = <int>[];

  /// Feeds raw bytes (any chunking) and returns every completed response (up to '>'), without the
  /// prompt. "\r", "\r\n" and "\n" all become "\n"; 0x00 is dropped.
  List<String> append(List<int> bytes) {
    final out = <String>[];
    for (final raw in bytes) {
      final byte = raw & 0xFF;
      if (byte == 0x00) continue;
      if (byte == 0x3E) {
        out.add(_normalised(_buffer));
        _buffer.clear();
      } else {
        _buffer.add(byte);
      }
    }
    return out;
  }

  void reset() => _buffer.clear();

  /// Bytes received since the last prompt.
  bool get hasPartial => _buffer.isNotEmpty;

  static String _normalised(List<int> bytes) => utf8
      .decode(bytes, allowMalformed: true)
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
}
