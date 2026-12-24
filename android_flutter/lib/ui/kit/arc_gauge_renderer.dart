import 'dart:math' as math;

import '../../core/interfaces.dart' show Value;
import 'arc_gauge_shape.dart';
import 'hud_theme.dart';
import 'material.dart';

/// Warning or critical zone of a scale, as fractions.
class ArcBand extends Value {
  const ArcBand(this.from, this.to, this.severity);

  final double from;
  final double to;
  final HUDSeverity severity;

  @override
  List<Object?> get props => [from, to, severity];
}

/// Static description of a gauge face.
class ArcGaugeSpec extends Value {
  const ArcGaugeSpec({
    required this.geometry,
    required this.lineWidth,
    this.redlineFrom,
    this.zeroFraction,
    this.majorTicks = const <double>[],
    this.minorTicks = const <double>[],
    this.majorLabels = const <String>[],
    this.labelSize = 12,
    this.bands = const <ArcBand>[],
  });

  /// 270 degrees from 135, majors every 1000, minors every 250.
  factory ArcGaugeSpec.rpm({required double maxRPM, double? redlineRPM}) {
    final maxV = math.max(maxRPM, 1000.0);
    final majors = <double>[];
    final labels = <String>[];
    final minors = <double>[];
    for (var v = 0; v <= maxV + 0.5; v += 250) {
      if (v % 1000 == 0) {
        majors.add(v / maxV);
        labels.add('${v ~/ 1000}');
      } else {
        minors.add(v / maxV);
      }
    }
    return ArcGaugeSpec(
      geometry: const ArcGeometry(
          startAngle: 135,
          sweep: 270,
          segments: 54,
          gapDegrees: HUDTheme.segmentGap),
      lineWidth: HUDTheme.strokeMain,
      redlineFrom: redlineRPM == null
          ? 0.88
          : (redlineRPM / maxV).clamp(0.0, 1.0).toDouble(),
      majorTicks: majors,
      minorTicks: minors,
      majorLabels: labels,
      labelSize: 13,
    );
  }

  /// 240 degrees from 150.
  factory ArcGaugeSpec.mini({
    List<double> majors = const [0, 1 / 3, 2 / 3, 1],
    double? zero,
    List<ArcBand> bands = const <ArcBand>[],
    double lineWidth = HUDTheme.strokeMini,
  }) =>
      ArcGaugeSpec(
        geometry: const ArcGeometry(
            startAngle: 150,
            sweep: 240,
            segments: 32,
            gapDegrees: HUDTheme.segmentGap),
        lineWidth: lineWidth,
        zeroFraction: zero,
        majorTicks: majors,
        bands: bands,
      );

  /// 240 degrees from 150, 5 ticks.
  factory ArcGaugeSpec.strip({double? zero}) => ArcGaugeSpec(
        geometry: const ArcGeometry(
            startAngle: 150,
            sweep: 240,
            segments: 24,
            gapDegrees: HUDTheme.segmentGap),
        lineWidth: HUDTheme.strokeStrip,
        zeroFraction: zero,
        majorTicks: const [0, 0.25, 0.5, 0.75, 1],
      );

  final ArcGeometry geometry;
  final double lineWidth;
  final double? redlineFrom;
  final double? zeroFraction;
  final List<double> majorTicks;
  final List<double> minorTicks;
  final List<String> majorLabels;
  final double labelSize;
  final List<ArcBand> bands;

  @override
  List<Object?> get props => [
        geometry, lineWidth, redlineFrom, zeroFraction, majorTicks, minorTicks,
        majorLabels, labelSize, bands, //
      ];
}

/// Per-frame state. A null [fraction] draws the track only.
class ArcGaugeState extends Value {
  const ArcGaugeState({
    this.fraction,
    this.severity = HUDSeverity.normal,
    this.peakFraction,
    this.tickOpacity = 1,
    this.criticalOutline,
  });

  final double? fraction;
  final HUDSeverity severity;
  final double? peakFraction;
  final double tickOpacity;
  final double? criticalOutline;

  @override
  List<Object?> get props =>
      [fraction, severity, peakFraction, tickOpacity, criticalOutline];
}

/// Laid-out single-line labels, reused between frames.
abstract final class HUDTextCache {
  static final Map<(String, TextStyle), TextPainter> _cache = {};

  static TextPainter layout(String text, TextStyle style) {
    final key = (text, style);
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 160) {
      for (final painter in _cache.values) {
        painter.dispose();
      }
      _cache.clear();
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _cache[key] = painter;
    return painter;
  }

  static void drawCentred(
      Canvas canvas, String text, TextStyle style, Offset at) {
    final painter = layout(text, style);
    painter.paint(
        canvas, at - Offset(painter.width / 2, painter.height / 2));
  }
}

abstract final class ArcGaugeRenderer {
  static double radius(Size size, ArcGaugeSpec spec, HUDPalette palette) {
    final lw = spec.lineWidth + palette.strokeBoost;
    final outer = size.shortestSide / 2 - 1;
    final bandSpace = spec.bands.isEmpty ? 0.0 : 5.0;
    return math.max(outer - bandSpace - lw / 2 - 2, 1.0);
  }

  static void draw(Canvas canvas, Size size, ArcGaugeSpec spec,
      ArcGaugeState state, HUDPalette palette) {
    final geo = spec.geometry;
    final lw = spec.lineWidth + palette.strokeBoost;
    final center = size.center(Offset.zero);
    final r = radius(size, spec, palette);
    Paint pen(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.butt
      ..color = color;
    Path arc(double from, double to, [double? at]) => ArcGeometry.arc(
        center: center,
        radius: at ?? r,
        from: geo.angle(at: from),
        to: geo.angle(at: to));
    void radial(double f, double inner, double outer, Paint paint) {
      final a = geo.angle(at: f);
      canvas.drawLine(
          ArcGeometry.point(center: center, radius: inner, degrees: a),
          ArcGeometry.point(center: center, radius: outer, degrees: a),
          paint);
    }

    // Track.
    final red = (spec.redlineFrom ?? 1).clamp(0.0, 1.0).toDouble();
    if (red > 0) canvas.drawPath(arc(0, red), pen(palette.segOff, lw));
    if (red < 1) canvas.drawPath(arc(red, 1), pen(palette.redlineOff, lw));

    // Threshold bands outside the arc.
    for (final band in spec.bands) {
      if (band.to <= band.from) continue;
      canvas.drawPath(arc(band.from, band.to, r + lw / 2 + 3.5),
          pen(band.severity.color(palette).withValues(alpha: 0.85), 2));
    }

    // Ticks and numerals.
    if (state.tickOpacity > 0.01) {
      final o = state.tickOpacity.clamp(0.0, 1.0).toDouble();
      final tickOuter = r - lw / 2 - 3;
      final major = pen(palette.textSecondary.withValues(alpha: o), 2);
      final minor = pen(palette.textSecondary.withValues(alpha: 0.6 * o), 1);
      for (final f in spec.majorTicks) {
        radial(f, tickOuter, tickOuter - 8, major);
      }
      for (final f in spec.minorTicks) {
        radial(f, tickOuter, tickOuter - 4, minor);
      }
      if (spec.majorLabels.length == spec.majorTicks.length) {
        final lr = tickOuter - 8 - spec.labelSize * 0.95;
        final style = HUDTheme.numeral(size: spec.labelSize)
            .copyWith(color: palette.textSecondary.withValues(alpha: o));
        for (var i = 0; i < spec.majorTicks.length; i++) {
          HUDTextCache.drawCentred(
              canvas,
              spec.majorLabels[i],
              style,
              ArcGeometry.point(
                  center: center,
                  radius: lr,
                  degrees: geo.angle(at: spec.majorTicks[i])));
        }
      }
    }

    final zero = spec.zeroFraction;
    if (zero != null) {
      radial(zero, r - lw / 2 - 3, r + lw / 2 + 3,
          pen(palette.textSecondary, 2));
    }

    // Lit arc and tip, only with a real value.
    final raw = state.fraction;
    if (raw != null && raw.isFinite) {
      final f = raw.clamp(0.0, 1.0).toDouble();
      final lo = zero == null ? 0.0 : math.min(zero, f);
      final hi = zero == null ? f : math.max(zero, f);
      final tint = state.severity.color(palette);
      final normalEnd = math.min(hi, red);
      if (normalEnd > lo) {
        final paint = pen(tint, lw);
        if (state.severity == HUDSeverity.normal && zero == null) {
          final base = geo.startAngle - 20;
          paint.shader = SweepGradient(
            colors: [tint.withValues(alpha: 0.55), tint],
            stops: [
              20 / 360,
              math.max((geo.angle(at: normalEnd) - base) / 360, 20 / 360),
            ],
            transform: GradientRotation(base * math.pi / 180),
          ).createShader(Rect.fromCircle(center: center, radius: r));
        }
        canvas.drawPath(arc(lo, normalEnd), paint);
      }
      if (hi > math.max(lo, red)) {
        canvas.drawPath(arc(math.max(lo, red), hi), pen(palette.crit, lw));
      }
      radial(f, r - lw / 2 - 1, r + lw / 2 + 1, pen(palette.needle, 3));
    }

    final outline = state.criticalOutline;
    if (outline != null && outline > 0.01) {
      final paint = pen(
          palette.crit.withValues(alpha: outline.clamp(0.0, 1.0).toDouble()),
          1.5);
      canvas.drawPath(arc(0, 1, r + lw / 2 + 1.5), paint);
      canvas.drawPath(arc(0, 1, r - lw / 2 - 1.5), paint);
    }

    final peak = state.peakFraction;
    if (peak != null) radial(peak, r - 8, r + 8, pen(palette.reference, 3));
  }
}

class _ArcGaugePainter extends CustomPainter {
  const _ArcGaugePainter(this.spec, this.state, this.palette);

  final ArcGaugeSpec spec;
  final ArcGaugeState state;
  final HUDPalette palette;

  @override
  void paint(Canvas canvas, Size size) =>
      ArcGaugeRenderer.draw(canvas, size, spec, state, palette);

  @override
  bool shouldRepaint(_ArcGaugePainter old) =>
      old.spec != spec || old.state != state || old.palette != palette;
}

/// One gauge; the caller animates it by passing a new state.
class ArcGaugeCanvas extends StatelessWidget {
  const ArcGaugeCanvas({super.key, required this.spec, required this.state});

  final ArcGaugeSpec spec;
  final ArcGaugeState state;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _ArcGaugePainter(spec, state, HUDThemeScope.of(context)),
        child: const SizedBox.expand(),
      );
}
