// hero_collapse.dart. Pure scroll-linked collapse progress for the dashboard hero gauge.
import 'dart:math' as math;

abstract final class HeroCollapse {
  /// Progress below this is snapped to exactly 0 so the idle top is always crisp.
  static const double snapBelow = 0.02;

  /// Collapse progress 0...1. 0 = hero fully visible (not collapsed), 1 = fully collapsed.
  /// Anything non-finite, a non-positive distance, no travel or overscroll returns 0.
  static double progress({
    required double offset,
    required double baseline,
    required double distance,
  }) {
    if (!offset.isFinite ||
        !baseline.isFinite ||
        !distance.isFinite ||
        distance <= 0) {
      return 0;
    }
    final double travelled = offset - baseline;
    if (travelled <= 0) return 0;
    final double raw = _clamp(travelled / distance);
    return raw < snapBelow ? 0 : raw;
  }

  /// Hero visuals derived from progress only (never from the header latch). Progress 0 gives exactly
  /// blur 0, opacity 1, scale 1.
  static double heroBlur({required double progress}) =>
      _clamp(progress) < snapBelow ? 0 : 6 * _clamp(progress);
  static double heroOpacity({required double progress}) =>
      _clamp(progress) < snapBelow ? 1 : 1 - 0.9 * _clamp(progress);
  static double heroScale({required double progress}) =>
      _clamp(progress) < snapBelow ? 1 : 1 - 0.14 * _clamp(progress);

  static double _clamp(double p) =>
      p.isFinite ? math.min(math.max(p, 0.0), 1.0) : 0;

  /// Collapse distance from the hero size; never below [minimum]. Non-finite or non-positive size gives [minimum].
  static double distance({
    required double heroSize,
    double factor = 0.6,
    double minimum = 120,
  }) {
    if (!heroSize.isFinite || heroSize <= 0) return minimum;
    return math.max(heroSize * factor, minimum);
  }

  /// Content-top baseline. The first report may lower it to the observed offset. After that only the
  /// resting offset can lower it: overscroll offsets are ignored.
  static double baseline({
    required double? current,
    required double offset,
    required double restingOffset,
  }) {
    double b = restingOffset.isFinite ? restingOffset : offset;
    if (current != null && current.isFinite) {
      b = math.min(b, current);
    } else if (offset.isFinite) {
      b = math.min(b, offset);
    }
    return b;
  }

  /// Compact header visibility with hysteresis. Shows once progress reaches [showAt], hides at [hideAt]
  /// or below; in between the previous state is kept. Non-finite progress hides it.
  static bool headerVisible({
    required double progress,
    required bool wasVisible,
    double showAt = 0.5,
    double hideAt = 0.3,
  }) {
    if (!progress.isFinite) return false;
    if (progress >= showAt) return true;
    if (progress <= hideAt) return false;
    return wasVisible;
  }
}
