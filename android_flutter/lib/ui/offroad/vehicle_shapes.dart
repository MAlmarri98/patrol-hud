// Off-road drawing: the vehicle from the rear and from the side, over the ground.
import 'dart:math' as math;

import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'tilt_instrument.dart';

/// Colours of one drawing, so the painters can compare themselves.
@immutable
class TiltSceneColors {
  const TiltSceneColors({
    required this.palette,
    required this.isStale,
  });

  final HUDPalette palette;
  final bool isStale;

  bool get showsGround => !palette.isHighContrast && !isStale;

  Color edge(Color normal) {
    if (isStale) return palette.stale;
    return palette.isHighContrast ? palette.needle : normal;
  }

  Color fill(Color normal) => palette.isHighContrast ? palette.bg : normal;

  @override
  bool operator ==(Object other) =>
      other is TiltSceneColors &&
      other.palette == palette &&
      other.isStale == isStale;

  @override
  int get hashCode => Object.hash(palette, isStale);
}

/// The rotating part: ground and vehicle.
class TiltScenePainter extends CustomPainter {
  const TiltScenePainter({required this.axis, required this.colors});

  final TiltAxis axis;
  final TiltSceneColors colors;

  static const List<List<Offset>> _facets = <List<Offset>>[
    <Offset>[Offset(-1, 0), Offset(-0.45, 0), Offset(-0.75, 0.5)],
    <Offset>[Offset(-0.45, 0), Offset(0.05, 0), Offset(-0.2, 0.62)],
    <Offset>[Offset(0.3, 0), Offset(0.85, 0), Offset(0.45, 0.55)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = math.min(size.width, size.height) / 2 - 14;
    if (radius <= 4) return;
    final Offset centre = Offset(size.width / 2, size.height / 2);
    final HUDPalette p = colors.palette;

    if (colors.showsGround) {
      final Path half = Path()
        ..addArc(Rect.fromCircle(center: centre, radius: radius), 0, math.pi)
        ..close();
      canvas.drawPath(half, Paint()..color = p.ridgeLo);
      canvas.save();
      canvas.clipPath(half);
      final Paint facet = Paint()..color = p.ridgeMid;
      for (final List<Offset> points in _facets) {
        canvas.drawPath(
          Path()
            ..addPolygon(
              <Offset>[for (final Offset o in points) centre + o * radius],
              true,
            ),
          facet,
        );
      }
      canvas.restore();
    }

    canvas.drawLine(
      centre - Offset(radius, 0),
      centre + Offset(radius, 0),
      Paint()
        ..color = colors.isStale ? p.stale : p.accent
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );

    final bool isRear = axis == TiltAxis.roll;
    final double height = radius * (isRear ? 0.82 : 0.66);
    final double width = height * (isRear ? 1 / 0.95 : 1.6 / 0.8);
    final Rect box = Rect.fromLTWH(
      centre.dx - width / 2,
      centre.dy - 1 - height,
      width,
      height,
    );
    if (isRear) {
      _rear(canvas, box);
    } else {
      _side(canvas, box);
    }
  }

  void _shape(Canvas canvas, Path path, Color fill, Color edge, double width) {
    canvas.drawPath(path, Paint()..color = colors.fill(fill));
    canvas.drawPath(
      path,
      Paint()
        ..color = colors.edge(edge)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = width,
    );
  }

  void _wheel(Canvas canvas, Path path) =>
      _shape(canvas, path, colors.palette.segOff, colors.palette.hairline, 1);

  void _body(Canvas canvas, Path path) =>
      _shape(canvas, path, colors.palette.surfaceHi, colors.palette.needle, 2);

  void _window(Canvas canvas, Path path) =>
      _shape(canvas, path, colors.palette.bg, colors.palette.hairline, 1);

  static Path _rounded(
          Rect box, double x, double y, double w, double h, double r) =>
      Path()
        ..addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(
            box.left + x * box.width,
            box.top + y * box.height,
            w * box.width,
            h * box.height,
          ),
          Radius.circular(r * box.height),
        ));

  static Path _circle(Rect box, double x, double y, double r) => Path()
    ..addOval(Rect.fromCircle(
      center: Offset(box.left + x * box.width, box.top + y * box.height),
      radius: r * box.height,
    ));

  static Path _polygon(Rect box, List<Offset> points) => Path()
    ..addPolygon(
      <Offset>[
        for (final Offset o in points)
          Offset(box.left + o.dx * box.width, box.top + o.dy * box.height),
      ],
      true,
    );

  void _rear(Canvas canvas, Rect box) {
    _wheel(canvas, _rounded(box, 0.09, 0.72, 0.18, 0.28, 0.05));
    _wheel(canvas, _rounded(box, 0.73, 0.72, 0.18, 0.28, 0.05));
    _body(
      canvas,
      _polygon(box, const <Offset>[
        Offset(0.13, 0.46),
        Offset(0.19, 0.07),
        Offset(0.24, 0.02),
        Offset(0.76, 0.02),
        Offset(0.81, 0.07),
        Offset(0.87, 0.46),
      ]),
    );
    _body(canvas, _rounded(box, 0.05, 0.42, 0.90, 0.42, 0.07));
    _window(canvas, _rounded(box, 0.26, 0.10, 0.48, 0.25, 0.04));
    _wheel(canvas, _circle(box, 0.62, 0.60, 0.17));
  }

  void _side(Canvas canvas, Rect box) {
    _wheel(canvas, _rounded(box, 0, 0.34, 0.075, 0.38, 0.05));
    _body(
      canvas,
      _polygon(box, const <Offset>[
        Offset(0.07, 0.82),
        Offset(0.07, 0.40),
        Offset(0.085, 0.07),
        Offset(0.11, 0.03),
        Offset(0.60, 0.03),
        Offset(0.635, 0.07),
        Offset(0.715, 0.40),
        Offset(0.94, 0.44),
        Offset(0.97, 0.52),
        Offset(0.97, 0.82),
      ]),
    );
    const List<List<Offset>> windows = <List<Offset>>[
      <Offset>[
        Offset(0.13, 0.38),
        Offset(0.135, 0.12),
        Offset(0.275, 0.12),
        Offset(0.275, 0.38),
      ],
      <Offset>[
        Offset(0.305, 0.38),
        Offset(0.305, 0.12),
        Offset(0.445, 0.12),
        Offset(0.445, 0.38),
      ],
      <Offset>[
        Offset(0.475, 0.38),
        Offset(0.475, 0.12),
        Offset(0.60, 0.12),
        Offset(0.655, 0.38),
      ],
    ];
    for (final List<Offset> points in windows) {
      _window(canvas, _polygon(box, points));
    }
    _wheel(canvas, _circle(box, 0.24, 0.79, 0.21));
    _wheel(canvas, _circle(box, 0.79, 0.79, 0.21));
  }

  @override
  bool shouldRepaint(TiltScenePainter oldDelegate) =>
      oldDelegate.axis != axis || oldDelegate.colors != colors;
}

/// The fixed part: scale, level line and warning mark.
class TiltRingPainter extends CustomPainter {
  const TiltRingPainter({required this.palette, required this.warnAt});

  final HUDPalette palette;
  final double? warnAt;

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = math.min(size.width, size.height) / 2 - 2;
    if (radius <= 12) return;
    final Offset centre = Offset(size.width / 2, size.height / 2);
    final Paint line = Paint()
      ..color = palette.hairline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final Paint zero = Paint()
      ..color = palette.textSecondary
      ..strokeWidth = 1.5;
    for (final double middle in const <double>[0, 180]) {
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: radius),
        _radians(middle - 45),
        _radians(90),
        false,
        line,
      );
      for (int degree = -40; degree <= 40; degree += 10) {
        final bool isZero = degree == 0;
        final Offset way =
            Offset.fromDirection(_radians(middle + degree.toDouble()));
        canvas.drawLine(
          centre + way * (radius - (isZero ? 10 : 6)),
          centre + way * radius,
          isZero ? zero : line,
        );
      }
    }

    final Paint dash = Paint()
      ..color = palette.hairline
      ..strokeWidth = 1;
    final double end = centre.dx + radius - 12;
    for (double x = centre.dx - radius + 12; x < end; x += 8) {
      canvas.drawLine(
        Offset(x, centre.dy),
        Offset(math.min(x + 4, end), centre.dy),
        dash,
      );
    }

    final double? warn = warnAt;
    if (warn == null) return;
    final Paint mark = Paint()
      ..color = palette.reference
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final double degree in <double>[-warn, warn]) {
      final Offset way = Offset.fromDirection(_radians(degree));
      canvas.drawLine(
          centre + way * (radius - 10), centre + way * (radius + 1), mark);
    }
  }

  static double _radians(double degrees) => degrees * math.pi / 180;

  @override
  bool shouldRepaint(TiltRingPainter oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.warnAt != warnAt;
}
