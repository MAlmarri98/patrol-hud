import 'dart:math' as math;

import '../kit/hud_fonts.dart';
import '../kit/material.dart';

/// Round speed limit sign. A broken ring means the limit is a guess from the road type.
class SpeedLimitSignView extends StatelessWidget {
  const SpeedLimitSignView({
    super.key,
    required this.limitKmh,
    this.size = 44,
    this.approximate = false,
  });

  final int limitKmh;
  final double size;
  final bool approximate;

  @override
  Widget build(BuildContext context) {
    final ring = size * 0.14;
    return Semantics(
      label: '${approximate ? 'Approximate speed limit' : 'Speed limit'} '
          '$limitKmh kilometres per hour',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _SignPainter(ring: ring, approximate: approximate),
          child: Padding(
            padding: EdgeInsets.all(ring + 2),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$limitKmh',
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: HUDFonts.digits(
                          size * (limitKmh >= 100 ? 0.34 : 0.42),
                          FontWeight.w800)
                      .copyWith(color: const Color(0xFF000000)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SignPainter extends CustomPainter {
  const _SignPainter({required this.ring, required this.approximate});

  final double ring;
  final bool approximate;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    canvas.drawCircle(
        centre, outer, Paint()..color = const Color(0xFFFFFFFF));
    final radius = outer - ring / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ring
      ..color = Color.fromRGBO(217, 26, 26, approximate ? 0.75 : 1);
    if (!approximate || radius <= 0) {
      canvas.drawCircle(centre, math.max(radius, 0), paint);
      return;
    }
    final rect = Rect.fromCircle(center: centre, radius: radius);
    final dash = 1.1 * ring / radius;
    final step = 1.8 * ring / radius;
    for (var a = 0.0; a < 2 * math.pi; a += step) {
      canvas.drawArc(rect, a, math.min(dash, 2 * math.pi - a), false, paint);
    }
  }

  @override
  bool shouldRepaint(_SignPainter oldDelegate) =>
      oldDelegate.ring != ring || oldDelegate.approximate != approximate;
}
