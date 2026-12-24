import 'dart:async';
import 'dart:math' as math;

import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// Eight-petal busy indicator. Stands still under reduce motion.
class HUDSpinner extends StatefulWidget {
  const HUDSpinner({super.key, this.size = 14, this.color});

  final double size;
  final Color? color;

  @override
  State<HUDSpinner> createState() => _HUDSpinnerState();
}

class _HUDSpinnerState extends State<HUDSpinner>
    with SingleTickerProviderStateMixin<HUDSpinner> {
  late final AnimationController _turn;

  @override
  void initState() {
    super.initState();
    _turn = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1000));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (HUDTheme.reduceMotion(context)) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      unawaited(_turn.repeat());
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _SpinnerPainter(_turn,
                widget.color ?? HUDThemeScope.of(context).textSecondary),
          ),
        ),
      );
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter(this.turn, this.color) : super(repaint: turn);

  static const int _petals = 8;

  final Animation<double> turn;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2;
    final lead = (turn.value * _petals).floor() % _petals;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * 0.26;
    final center = size.center(Offset.zero);
    for (var i = 0; i < _petals; i++) {
      final age = (lead - i + _petals) % _petals;
      final a = 2 * math.pi * i / _petals - math.pi / 2;
      final d = Offset(math.cos(a), math.sin(a));
      paint.color = color.withValues(alpha: 1 - 0.8 * age / (_petals - 1));
      canvas.drawLine(center + d * (r * 0.5), center + d * (r * 0.87), paint);
    }
  }

  @override
  bool shouldRepaint(_SpinnerPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.turn != turn;
}
