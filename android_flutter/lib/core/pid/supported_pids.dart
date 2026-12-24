// supported_pids.dart. Mode 01 support bitmaps (Swift: PIDDecoding/SupportedPIDs.swift).

class SupportedPIDs {
  SupportedPIDs() : _codes = <int>{};

  SupportedPIDs._(this._codes);

  /// Null when [json] is not `{"codes":[...]}`.
  static SupportedPIDs? fromJson(Object? json) {
    if (json is! Map) return null;
    final codes = json['codes'];
    if (codes is! List) return null;
    return SupportedPIDs._(<int>{
      for (final code in codes)
        if (code is int && code >= 0 && code <= 0xFF) code,
    });
  }

  final Set<int> _codes;

  Map<String, Object?> toJson() => <String, Object?>{'codes': allCodes};

  /// Merges a 4-byte bitmap returned for `01{base}`; base is a multiple of 0x20. Extra bytes are
  /// ignored; a short bitmap or a wrong base is ignored. Merging is a union (multi-ECU safe).
  void merge({required int base, required List<int> bitmap}) {
    if (bitmap.length < 4 || base % 0x20 != 0) return;
    for (var i = 0; i < 32; i++) {
      final mask = 0x80 >> (i % 8);
      if (bitmap[i ~/ 8] & mask == 0) continue;
      final code = base + i + 1;
      if (code <= 0xFF) _codes.add(code);
    }
  }

  /// Marks one PID as supported (it answered a direct probe).
  void insert(int code) => _codes.add(code & 0xFF);

  bool supports(int code) => _codes.contains(code);

  /// True if `01{base}` should be asked: always for 0x00, otherwise when the previous bitmap says so.
  bool shouldQuery({required int nextBase}) {
    if (nextBase % 0x20 != 0) return false;
    return nextBase == 0 || _codes.contains(nextBase);
  }

  /// All supported codes, ascending.
  List<int> get allCodes => _codes.toList()..sort();

  bool get isEmpty => _codes.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is SupportedPIDs &&
      other._codes.length == _codes.length &&
      other._codes.containsAll(_codes);

  @override
  int get hashCode => Object.hashAllUnordered(_codes);
}
