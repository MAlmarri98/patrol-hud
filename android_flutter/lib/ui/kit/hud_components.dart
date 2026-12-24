import 'dart:math' as math;

import 'hud_theme.dart';
import 'material.dart';

/// Section title with an optional trailing note.
class HUDSectionHeader extends StatelessWidget {
  const HUDSectionHeader(this.title, {super.key, this.detail});

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final note = detail;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title,
                style: HUDTheme.section.copyWith(color: p.textPrimary)),
          ),
        ),
        if (note != null) ...[
          const SizedBox(width: 8),
          Flexible(
            child: Text(note,
                textAlign: TextAlign.end,
                style: HUDTheme.label.copyWith(color: p.textSecondary)),
          ),
        ],
      ],
    );
  }
}

enum HUDTagKind { reference, warn, crit, neutral }

/// Small capsule: "approx.", "DEMO", "Best".
class HUDTag extends StatelessWidget {
  const HUDTag(this.text, {super.key, this.kind = HUDTagKind.neutral});

  final String text;
  final HUDTagKind kind;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final foreground = switch (kind) {
      HUDTagKind.reference => p.reference,
      HUDTagKind.warn => p.onWarn,
      HUDTagKind.crit => const Color(0xFFFFFFFF),
      HUDTagKind.neutral => p.textSecondary,
    };
    final fill = switch (kind) {
      HUDTagKind.reference || HUDTagKind.neutral => p.surfaceHi,
      HUDTagKind.warn => p.warn,
      HUDTagKind.crit => p.critFill,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
      child: Text(text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: HUDTheme.label.copyWith(color: foreground)),
    );
  }
}

/// Wide value with a baseline unit. Shows "--" when stale and keeps the unit.
class HUDValueText extends StatelessWidget {
  const HUDValueText(
    this.text, {
    super.key,
    this.unit,
    this.size = HUDTheme.tileValueSize,
    this.severity = HUDSeverity.normal,
    this.isStale = false,
  });

  final String text;
  final String? unit;
  final double size;
  final HUDSeverity severity;
  final bool isStale;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final Color color;
    if (isStale) {
      color = p.stale;
    } else {
      color = switch (severity) {
        HUDSeverity.normal => p.textPrimary,
        HUDSeverity.warning => p.warn,
        // Red is only readable on large digits.
        HUDSeverity.critical => size >= 24 ? p.crit : p.textPrimary,
      };
    }
    final u = unit ?? '';
    return Semantics(
      label: isStale ? 'No data' : (u.isEmpty ? text : '$text $u'),
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.bottomLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(isStale ? '--' : text,
                maxLines: 1,
                softWrap: false,
                style: HUDTheme.numeral(size: size).copyWith(color: color)),
            if (u.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(u,
                  maxLines: 1,
                  softWrap: false,
                  style: HUDTheme.unit.copyWith(color: p.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Small label over a value. [isReference] adds the sand dot.
class HUDStat extends StatelessWidget {
  const HUDStat({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.isReference = false,
    this.size = 20,
  });

  final String label;
  final String value;
  final String? unit;
  final bool isReference;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (isReference) ...[
              Container(
                width: 6,
                height: 6,
                decoration:
                    BoxDecoration(color: p.reference, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(child: HUDLabel(label)),
          ]),
          const SizedBox(height: 4),
          HUDValueText(value,
              unit: unit, size: size, isStale: value == '--'),
        ],
      ),
    );
  }
}

double? _unitClamp(double? v) =>
    v == null || !v.isFinite ? null : v.clamp(0.0, 1.0).toDouble();

/// Horizontal scale. All positions are 0 to 1; null is not shown.
class HUDLinearScale extends StatelessWidget {
  const HUDLinearScale({
    super.key,
    required this.fraction,
    this.zero,
    this.warnAt,
    this.critAt,
    this.height = 4,
    this.tint,
  });

  final double? fraction;

  /// Signed values fill from here instead of from the left end.
  final double? zero;
  final double? warnAt;
  final double? critAt;
  final double height;
  final Color? tint;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height + 4,
        width: double.infinity,
        child: CustomPaint(
          painter: _LinearScalePainter(
            _unitClamp(fraction),
            _unitClamp(zero),
            _unitClamp(warnAt),
            _unitClamp(critAt),
            height,
            tint,
            HUDThemeScope.of(context),
          ),
        ),
      );
}

class _LinearScalePainter extends CustomPainter {
  const _LinearScalePainter(this.value, this.zero, this.warnAt, this.critAt,
      this.bar, this.tint, this.palette);

  final double? value;
  final double? zero;
  final double? warnAt;
  final double? critAt;
  final double bar;
  final Color? tint;
  final HUDPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final track =
        Rect.fromLTWH(0, (size.height - bar) / 2, size.width, bar);
    final capsule =
        RRect.fromRectAndRadius(track, Radius.circular(bar / 2));
    canvas.drawRRect(capsule, Paint()..color = palette.segOff);

    void mark(double? position, double h, Color color) {
      if (position == null) return;
      final x = (size.width * position - 1)
          .clamp(0.0, math.max(size.width - 2, 0.0))
          .toDouble();
      canvas.drawRect(Rect.fromLTWH(x, (size.height - h) / 2, 2, h),
          Paint()..color = color);
    }

    final v = value;
    final origin = zero;
    if (v != null) {
      canvas.save();
      canvas.clipRRect(capsule);
      canvas.drawRect(
          Rect.fromLTRB(math.min(origin ?? 0, v) * size.width, track.top,
              math.max(origin ?? 0, v) * size.width, track.bottom),
          Paint()..color = tint ?? palette.accent);
      canvas.restore();
    }
    mark(origin, bar + 2, palette.textSecondary);
    mark(warnAt, bar + 2, palette.warn);
    mark(critAt, bar + 2, palette.crit);
    mark(v, size.height, palette.needle);
  }

  @override
  bool shouldRepaint(_LinearScalePainter old) =>
      old.value != value ||
      old.zero != zero ||
      old.warnAt != warnAt ||
      old.critAt != critAt ||
      old.bar != bar ||
      old.tint != tint ||
      old.palette != palette;
}

/// Faceted mountain ridge.
abstract final class HUDRidgeRenderer {
  static const List<Offset> outline = [
    Offset(0, 1),
    Offset(0.14, 0.62),
    Offset(0.24, 0.74),
    Offset(0.40, 0.22),
    Offset(0.48, 0.42),
    Offset(0.60, 0.05),
    Offset(0.74, 0.55),
    Offset(0.83, 0.44),
    Offset(1, 1),
  ];

  /// [progress] 0 to 1 lights the ridge from left to right.
  static void draw(Canvas canvas, Rect rect,
      {required bool isLit,
      required double progress,
      required HUDPalette palette}) {
    final points = [
      for (final o in outline)
        Offset(rect.left + o.dx * rect.width, rect.top + o.dy * rect.height),
    ];
    final silhouette = Path()..addPolygon(points, false);
    if (palette.isHighContrast) {
      canvas.drawPath(
          silhouette,
          Paint()
            ..color = palette.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..strokeJoin = StrokeJoin.round);
      return;
    }
    canvas.drawPath(silhouette, Paint()..color = palette.ridgeLo);
    final lit =
        progress.isFinite ? progress.clamp(0.0, 1.0).toDouble() : 0.0;
    if (!isLit || lit <= 0) return;

    final rising = Path();
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i];
      final b = points[i + 1];
      if (b.dy >= a.dy) continue;
      rising.addPolygon(
          [a, b, Offset(b.dx, rect.bottom), Offset(a.dx, rect.bottom)], true);
    }
    canvas.save();
    canvas.clipRect(
        Rect.fromLTWH(rect.left, rect.top, rect.width * lit, rect.height));
    canvas.drawPath(
        rising,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [palette.ridgeHi, palette.ridgeMid],
          ).createShader(rect));
    canvas.restore();
  }
}

class _RidgePainter extends CustomPainter {
  const _RidgePainter(this.isLit, this.progress, this.palette);

  final bool isLit;
  final double progress;
  final HUDPalette palette;

  @override
  void paint(Canvas canvas, Size size) => HUDRidgeRenderer.draw(
      canvas, Offset.zero & size,
      isLit: isLit, progress: progress, palette: palette);

  @override
  bool shouldRepaint(_RidgePainter old) =>
      old.isLit != isLit ||
      old.progress != progress ||
      old.palette != palette;
}

/// Ridge drawing for empty states. Give it a size (about 3:1).
class HUDRidge extends StatelessWidget {
  const HUDRidge({super.key, this.isLit = true, this.progress = 1});

  final bool isLit;
  final double progress;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _RidgePainter(isLit, progress, HUDThemeScope.of(context)),
        child: const SizedBox.expand(),
      );
}
