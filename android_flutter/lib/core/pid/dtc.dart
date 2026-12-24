// dtc.dart. Diagnostic trouble codes from modes 03 / 07 (Swift: PIDDecoding/DTC.swift).

import '../interfaces.dart';
import 'core_types.dart';

abstract final class DTCDecoder {
  static const List<String> _letters = <String>['P', 'C', 'B', 'U'];

  /// Decodes two bytes (letter from the top 2 bits, SAE J2012). 0x0000 gives null.
  static DTC? decode(int hi, int lo, {required DTCKind kind}) {
    final h = hi & 0xFF;
    final l = lo & 0xFF;
    if (h == 0 && l == 0) return null;
    final letter = _letters[h >> 6];
    final first = (h >> 4) & 0x03;
    final second = (h & 0x0F).toRadixString(16).toUpperCase();
    return DTC('$letter$first$second${hexByte(l)}', kind);
  }

  /// Decodes one mode 03 / 07 payload, echo byte included. CAN payloads carry a count byte after the
  /// echo; K-line payloads do not and are padded with zeros. They are told apart by parity.
  /// Zero pairs are skipped; duplicates are removed, order kept.
  static List<DTC> decodeResponse(List<int> payload, {required DTCKind kind}) {
    if (payload.length < 2) return <DTC>[];
    var body = payload.sublist(1);
    if (body.length.isOdd) {
      final count = body[0];
      body = body.sublist(1);
      if (count * 2 < body.length) body = body.sublist(0, count * 2);
    }
    final result = <DTC>[];
    for (var i = 0; i + 1 < body.length; i += 2) {
      final dtc = decode(body[i], body[i + 1], kind: kind);
      if (dtc != null && !result.contains(dtc)) result.add(dtc);
    }
    return result;
  }

  /// Decodes several payloads (one per ECU line) and removes duplicates across them.
  static List<DTC> decodeResponses(
    List<List<int>> payloads, {
    required DTCKind kind,
  }) {
    final result = <DTC>[];
    for (final payload in payloads) {
      for (final dtc in decodeResponse(payload, kind: kind)) {
        if (!result.contains(dtc)) result.add(dtc);
      }
    }
    return result;
  }
}
