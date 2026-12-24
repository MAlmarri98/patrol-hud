import 'dart:math' as math;

import 'material.dart';

/// Pure geometry for a segmented arc. Degrees, 0 = 3 o'clock, clockwise.
@immutable
class ArcGeometry {
  const ArcGeometry({
    required this.startAngle,
    required this.sweep,
    required this.segments,
    this.gapDegrees = 1.5,
  });

  final double startAngle;
  final double sweep;
  final int segments;
  final double gapDegrees;

  double get segmentSpan {
    final n = math.max(segments, 1);
    return math.max((sweep - gapDegrees * (n - 1)) / n, 0.1);
  }

  double segmentStart(int i) => startAngle + i * (segmentSpan + gapDegrees);

  double angle({required double at}) =>
      startAngle + sweep * (at.isNaN ? 0.0 : at.clamp(0.0, 1.0));

  static Offset point({
    required Offset center,
    required double radius,
    required double degrees,
  }) {
    final r = degrees * math.pi / 180;
    return Offset(
        center.dx + radius * math.cos(r), center.dy + radius * math.sin(r));
  }

  static Path arc({
    required Offset center,
    required double radius,
    required double from,
    required double to,
  }) =>
      Path()
        ..addArc(Rect.fromCircle(center: center, radius: radius),
            from * math.pi / 180, (to - from) * math.pi / 180);

  /// Segments [first] up to but not including [end] as separate open arcs.
  Path segmentsPath({
    required Offset center,
    required double radius,
    required int first,
    required int end,
  }) {
    final path = Path();
    final span = segmentSpan;
    for (var i = math.max(first, 0); i < math.min(end, segments); i++) {
      final a = segmentStart(i);
      path.addPath(
          arc(center: center, radius: radius, from: a, to: a + span),
          Offset.zero);
    }
    return path;
  }

  /// 0 to 1 coverage of segment [i] by the lit interval.
  double coverage(int i, {required double lo, required double hi}) {
    final n = math.max(segments, 1);
    final overlap = math.min(hi, (i + 1) / n) - math.max(lo, i / n);
    return (overlap * n).clamp(0.0, 1.0).toDouble();
  }

  @override
  bool operator ==(Object other) =>
      other is ArcGeometry &&
      other.startAngle == startAngle &&
      other.sweep == sweep &&
      other.segments == segments &&
      other.gapDegrees == gapDegrees;

  @override
  int get hashCode => Object.hash(startAngle, sweep, segments, gapDegrees);
}
