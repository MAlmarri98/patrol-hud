// Port of SimSupport.swift. Deterministic RNG, hex helpers and demo data for the simulator.

/// Fixed demo trouble codes. Mode 03 returns [storedDTCs], mode 07 returns [pendingDTCs], mode 04 clears both.
/// Three stored codes make the CAN mode 03 reply a multi-frame (ISO-TP) response on purpose.
abstract final class SimDemoData {
  static const List<String> storedDTCs = <String>['P0128', 'P0420', 'P0455'];
  static const List<String> pendingDTCs = <String>['P0171'];
}

/// SplitMix64: tiny, fast, deterministic for a given seed (used for chunk splitting).
/// Dart ints wrap at 64 bits like UInt64, but are signed: hence `>>>` and the unsigned modulo.
final class SplitMix64 {
  SplitMix64({required int seed}) : _state = seed;

  int _state;

  /// The 64 bits of the next number (may print as a negative int).
  int next() {
    _state += 0x9E3779B97F4A7C15;
    int z = _state;
    z = (z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9;
    z = (z ^ (z >>> 27)) * 0x94D049BB133111EB;
    return z ^ (z >>> 31);
  }

  /// Uniform-ish value from [lower] to [upper], both included (modulo bias is irrelevant here).
  int nextInRange(int lower, int upper) {
    final int width = upper - lower + 1;
    final int bits = next();
    return lower + ((bits >>> 1) % width * 2 + (bits & 1)) % width;
  }
}

abstract final class SimHex {
  static const String _digits = '0123456789ABCDEF';

  /// Two uppercase hex digits.
  static String byte(int b) => digit(b >> 4) + digit(b);

  /// One uppercase hex digit (low nibble of [n]).
  static String digit(int n) => _digits[n & 0x0F];

  /// Three uppercase hex digits (ISO-TP length line, for example "008").
  static String three(int n) => digit(n >> 8) + digit(n >> 4) + digit(n);

  /// Parses an even-length hex string (no separators). Invalid pairs are skipped.
  static List<int> parse(String hex) {
    final List<int> out = <int>[];
    for (int i = 0; i + 1 < hex.length; i += 2) {
      final int? hi = int.tryParse(hex[i], radix: 16);
      final int? lo = int.tryParse(hex[i + 1], radix: 16);
      if (hi != null && lo != null) out.add(hi << 4 | lo);
    }
    return out;
  }
}
