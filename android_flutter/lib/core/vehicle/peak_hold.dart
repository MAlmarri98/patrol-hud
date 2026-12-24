// Port of PeakHold.swift.
import '../pid/core_types.dart';

/// Holds the highest value for a while so that short peaks stay readable.
class PeakHold {
  PeakHold({this.hold = const Duration(seconds: 3)});

  final Duration hold;
  double? _peak;
  DateTime? _peakAt;

  double? update(double? v, {required DateTime at}) {
    if (v == null || !v.isFinite) {
      reset();
      return null;
    }
    final double? peak = _peak;
    final DateTime? peakAt = _peakAt;
    if (peak != null && peakAt != null && v < peak) {
      final double age = at.timeIntervalSince(peakAt);
      if (age >= 0 && age < hold.timeInterval) return peak;
    }
    _peak = v;
    _peakAt = at;
    return v;
  }

  void reset() {
    _peak = null;
    _peakAt = null;
  }
}
