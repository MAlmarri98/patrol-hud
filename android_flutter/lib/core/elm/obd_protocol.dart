// obd_protocol.dart. ELM327 protocol numbers and timeouts (Swift: ELM327/OBDProtocol.swift). The enum
// itself is in interfaces.dart; its order is the ELM number.

import '../interfaces.dart';

/// Reads an ATDPN answer such as "A6" or "6". null when it is not a known protocol.
OBDProtocol? obdProtocolFromATDPN(String text) {
  var t = text.trim().toUpperCase();
  if (t.length == 2 && t.startsWith('A')) t = t.substring(1);
  if (t.length != 1) return null;
  final n = int.tryParse(t, radix: 16);
  return n == null ? null : obdProtocolFromNumber(n);
}

/// ELM protocol number 0...9.
OBDProtocol? obdProtocolFromNumber(int n) =>
    n >= 0 && n < OBDProtocol.values.length ? OBDProtocol.values[n] : null;

extension OBDProtocolInfo on OBDProtocol {
  bool get isCAN => index >= 6 && index <= 9;

  bool get isKLine => index >= 3 && index <= 5;

  /// Functional request header, null for automatic.
  String? get defaultHeader => switch (this) {
        OBDProtocol.auto => null,
        OBDProtocol.j1850pwm => '616AF1',
        OBDProtocol.j1850vpw || OBDProtocol.iso9141 => '686AF1',
        OBDProtocol.kwpSlow || OBDProtocol.kwpFast => 'C133F1',
        OBDProtocol.can11x500 || OBDProtocol.can11x250 => '7DF',
        OBDProtocol.can29x500 || OBDProtocol.can29x250 => '18DB33F1',
      };

  /// First request after choosing the protocol.
  Duration get initTimeout {
    if (this == OBDProtocol.auto) return const Duration(seconds: 10);
    return isKLine ? const Duration(seconds: 12) : const Duration(seconds: 5);
  }

  Duration get requestTimeout =>
      isKLine ? const Duration(seconds: 3) : const Duration(seconds: 1);
}
