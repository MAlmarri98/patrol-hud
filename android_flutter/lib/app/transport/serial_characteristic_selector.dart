// serial_characteristic_selector.dart. Pure ranking of GATT characteristics for the ELM327 serial
// link (Swift: SerialCharacteristicSelector.swift).

import '../../core/interfaces.dart';

enum CharacteristicProp { read, write, writeWithoutResponse, notify, indicate }

class CharacteristicInfo extends Value {
  const CharacteristicInfo({
    required this.service,
    required this.uuid,
    required this.properties,
  });

  final String service;
  final String uuid;
  final Set<CharacteristicProp> properties;

  bool get canWrite =>
      properties.contains(CharacteristicProp.write) ||
      properties.contains(CharacteristicProp.writeWithoutResponse);

  bool get canNotify =>
      properties.contains(CharacteristicProp.notify) ||
      properties.contains(CharacteristicProp.indicate);

  @override
  List<Object?> get props => [service, uuid, properties];
}

class SerialCandidate extends Value {
  const SerialCandidate({
    required this.service,
    required this.write,
    required this.notify,
  });

  final String service;
  final CharacteristicInfo write;
  final CharacteristicInfo notify;

  @override
  List<Object?> get props => [service, write, notify];
}

class _Ranked {
  const _Ranked(this.candidate, this.tier, this.hint, this.order);

  final SerialCandidate candidate;
  final int tier;
  final int hint;
  final int order;
}

abstract final class SerialCharacteristicSelector {
  /// Standard services that are never the serial link.
  static const Set<String> skippedServices = {'1800', '1801', '180A', '180F'};

  /// Services used by known ELM327 adapters.
  static const Set<String> hintServices = {
    'FFF0',
    'FFE0',
    '18F0',
    'E7810A71-73AE-499D-8C15-FAA9AEF0C3F2',
  };

  static const String _baseSuffix = '-0000-1000-8000-00805F9B34FB';

  /// Upper case, and the 4-digit form for Bluetooth SIG base ids.
  static String normalized(String uuid) {
    final upper = uuid.toUpperCase();
    if (upper.length == 36 &&
        upper.startsWith('0000') &&
        upper.endsWith(_baseSuffix)) {
      return upper.substring(4, 8);
    }
    return upper;
  }

  /// Best candidate first: one characteristic for both directions, then pairs in one service;
  /// known services before unknown ones; then discovery order.
  static List<SerialCandidate> rank(List<CharacteristicInfo> characteristics) {
    final groups = <String, List<CharacteristicInfo>>{};
    for (final c in characteristics) {
      final service = normalized(c.service);
      if (skippedServices.contains(service)) continue;
      groups.putIfAbsent(service, () => <CharacteristicInfo>[]).add(c);
    }

    final ranked = <_Ranked>[];
    void add(SerialCandidate candidate, int tier, int hint) {
      ranked.add(_Ranked(candidate, tier, hint, ranked.length));
    }

    for (final entry in groups.entries) {
      final hint = hintServices.contains(entry.key) ? 0 : 1;
      final members = entry.value;
      final singles =
          members.where((c) => c.canWrite && c.canNotify).toList();
      if (singles.isNotEmpty) {
        for (final c in singles) {
          add(SerialCandidate(service: c.service, write: c, notify: c), 0, hint);
        }
        continue;
      }
      bool quick(CharacteristicInfo c) =>
          c.properties.contains(CharacteristicProp.writeWithoutResponse);
      final writers = <CharacteristicInfo>[
        ...members.where((c) => c.canWrite && quick(c)),
        ...members.where((c) => c.canWrite && !quick(c)),
      ];
      for (final n in members.where((c) => c.canNotify)) {
        for (final w in writers) {
          if (w.uuid == n.uuid) continue;
          add(SerialCandidate(service: n.service, write: w, notify: n), 1, hint);
        }
      }
    }

    ranked.sort((a, b) {
      if (a.tier != b.tier) return a.tier.compareTo(b.tier);
      if (a.hint != b.hint) return a.hint.compareTo(b.hint);
      return a.order.compareTo(b.order);
    });
    return [for (final r in ranked) r.candidate];
  }
}
