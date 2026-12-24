import 'dart:math' as math;

import 'arc_gauge_renderer.dart';
import 'hud_fonts.dart';
import 'hud_theme.dart';
import 'material.dart';

/// Small static arc with a value and a label inside.
class MiniArcGauge extends StatelessWidget {
  const MiniArcGauge({
    super.key,
    required this.label,
    required this.valueText,
    this.fraction,
    this.tint = HUDTheme.accent,
  });

  final String label;

  /// Already formatted, "--" when not fresh.
  final String valueText;
  final double? fraction;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Semantics(
      label: label,
      value: valueText == '--' ? 'No data' : valueText,
      excludeSemantics: true,
      child: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(builder: (context, box) {
          final side = math.min(box.maxWidth, box.maxHeight);
          return Stack(alignment: Alignment.center, children: [
            HUDThemeScope(
              palette: p.withoutGlow.copyWith(accent: tint),
              child: ArcGaugeCanvas(
                spec: ArcGaugeSpec.mini(
                    lineWidth: math.max(
                        3, math.min(HUDTheme.strokeMini, side * 0.09))),
                state: ArcGaugeState(fraction: fraction),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side * 0.16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                HUDFitText(valueText,
                    alignment: Alignment.center,
                    style: HUDTheme.numeral(size: math.max(10, side * 0.3))
                        .copyWith(
                            color: fraction == null
                                ? p.stale
                                : p.textPrimary)),
                HUDFitText(label.toUpperCase(),
                    alignment: Alignment.center,
                    style: HUDFonts.text(
                            math.max(8, side * 0.14), FontWeight.w600)
                        .copyWith(color: p.textSecondary)),
              ]),
            ),
          ]);
        }),
      ),
    );
  }
}
