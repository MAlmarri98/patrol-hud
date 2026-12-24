// Port of ReadingFormatter.swift. The decimal point is always a point.
import 'dart:math' as math;

import '../interfaces.dart';

abstract final class ReadingFormatter {
  static const String placeholder = '--';

  static String string(Reading reading, {required int decimals}) {
    final double? value = reading.value;
    if (reading.status != ReadingStatus.fresh || value == null) {
      return placeholder;
    }
    return number(value, decimals: decimals) ?? placeholder;
  }

  /// Null when the value is not finite.
  static String? number(double v, {required int decimals}) {
    if (!v.isFinite) return null;
    final int d = decimals < 0 ? 0 : (decimals > 6 ? 6 : decimals);
    final double scale = math.pow(10, d).toDouble();
    final double scaled = v * scale;
    // roundToDouble rounds half away from zero, like Swift.
    double rounded = scaled.isFinite ? scaled.roundToDouble() / scale : v;
    if (rounded == 0) rounded = 0; // Removes a negative zero.
    return rounded.toStringAsFixed(d);
  }
}
