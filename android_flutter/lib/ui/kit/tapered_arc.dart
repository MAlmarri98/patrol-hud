import 'dart:math' as math;

import 'material.dart';

/// Filled arc whose thickness changes along its length. Degrees, 0 = 3 o'clock, clockwise.
abstract final class TaperedArc {
  static double clamp(double f) => f.isFinite ? f.clamp(0.0, 1.0).toDouble() : 0;

  static double thickness(double at, double start, double end) =>
      start + (end - start) * clamp(at);

  static Path path({
    required Offset center,
    required double outerRadius,
    required double startAngle,
    required double sweep,
    required double from,
    required double to,
    required double thicknessStart,
    required double thicknessEnd,
    int samples = 48,
    bool roundStart = false,
  }) {
    final f0 = clamp(from);
    final f1 = clamp(to);
    final path = Path();
    if (f1 <= f0 || outerRadius <= 0) return path;
    double rad(double f) => (startAngle + sweep * f) * math.pi / 180;
    final a0 = rad(f0);
    final a1 = rad(f1);
    final outer = Rect.fromCircle(center: center, radius: outerRadius);
    path.arcTo(outer, a0, a1 - a0, true);
    final n = math.max(samples, 2);
    for (var i = n; i >= 0; i--) {
      final f = f0 + (f1 - f0) * i / n;
      final r = math.max(
          outerRadius - thickness(f, thicknessStart, thicknessEnd), 0.0);
      final a = rad(f);
      path.lineTo(center.dx + r * math.cos(a), center.dy + r * math.sin(a));
    }
    if (roundStart) {
      final t = thickness(f0, thicknessStart, thicknessEnd);
      final mid = outerRadius - t / 2;
      final cap = Rect.fromCircle(
        center: Offset(
            center.dx + mid * math.cos(a0), center.dy + mid * math.sin(a0)),
        radius: t / 2,
      );
      path.arcTo(cap, a0 + math.pi, math.pi, false);
    }
    path.close();
    return path;
  }
}
