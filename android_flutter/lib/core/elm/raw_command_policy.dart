// raw_command_policy.dart. Which console commands may reach the car
// (Swift: ELM327/RawCommandPolicy.swift). Read-only services only.

import '../interfaces.dart';

class RawCommand extends Value {
  const RawCommand(this.text, {this.requiresReinit = false});

  /// Upper case, without whitespace.
  final String text;

  /// The command changes adapter settings the session relies on.
  final bool requiresReinit;

  @override
  List<Object?> get props => [text, requiresReinit];
}

abstract final class RawCommandPolicy {
  static const Set<int> allowedServices = <int>{
    0x01, 0x02, 0x03, 0x05, 0x06, 0x07, 0x09, 0x0A, 0x19, 0x1A, 0x21, 0x22, 0x3E, //
  };

  static const List<String> _forbiddenAT = <String>[
    'ATPP', 'ATBRD', 'ATBRT', 'ATMA', 'ATMR', 'ATMT', 'ATWM', 'ATPB', //
  ];

  static const List<String> _reinitAT = <String>[
    'ATZ', 'ATWS', 'ATE', 'ATL', 'ATS', 'ATH', 'ATCAF', //
  ];

  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _atCharacters = RegExp(r'^[A-Z0-9@]+$');
  static final RegExp _hexCharacters = RegExp(r'^[0-9A-F]+$');

  /// Returns the normalised command, or throws the [RawRejection].
  static RawCommand validate(String command) {
    final text = command.toUpperCase().replaceAll(_whitespace, '');
    if (text.isEmpty) throw const RawMalformed();

    if (text.startsWith('AT')) {
      if (text.length <= 2 || !_atCharacters.hasMatch(text)) throw const RawMalformed();
      if (_forbiddenAT.any(text.startsWith)) throw RawForbiddenAT(text);
      final reinit = _reinitAT.any(text.startsWith) ||
          (text.startsWith('ATD') && !text.startsWith('ATDP'));
      return RawCommand(text, requiresReinit: reinit);
    }

    if (text.length < 2 || text.length > 16 || !_hexCharacters.hasMatch(text)) {
      throw const RawMalformed();
    }
    final service = int.parse(text.substring(0, 2), radix: 16);
    if (service == 0x04) throw const RawClearUseDedicatedFlow();
    if (!allowedServices.contains(service)) throw RawWriteService(service);
    return RawCommand(text);
  }
}
