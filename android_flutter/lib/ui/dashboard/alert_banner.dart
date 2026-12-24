import '../../core/interfaces.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'metric_info.dart';

/// The highest active alert. A tap mutes it for a minute.
class AlertBanner extends StatelessWidget {
  const AlertBanner({
    super.key,
    required this.alert,
    required this.info,
    required this.onAcknowledge,
    this.compact = false,
  });

  final ActiveAlert alert;
  final MetricInfo info;
  final VoidCallback onAcknowledge;

  /// Two-line form for the sideways status column.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final severity = alert.level.hudSeverity;
    final number =
        ReadingFormatter.number(alert.value, decimals: info.decimals) ??
            ReadingFormatter.placeholder;
    final value = info.unit.isEmpty ? number : '$number ${info.unit}';
    final word = severity.spoken;
    final title = word[0].toUpperCase() + word.substring(1);
    return Semantics(
      button: true,
      label: '${info.name} $word',
      value: value,
      hint: 'Mutes the banner for 60 seconds',
      excludeSemantics: true,
      onTap: onAcknowledge,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onAcknowledge,
        child: compact
            ? _compact(p, severity, title, value)
            : _wide(context, severity, '$title: ${info.label} $value'),
      ),
    );
  }

  Widget _wide(BuildContext context, HUDSeverity severity, String text) {
    final color = severity.onBanner(HUDThemeScope.of(context));
    final main = HUDFonts.text(15, FontWeight.w600)
        .copyWith(color: color, fontFeatures: HUDFonts.tabular);
    final small = HUDFonts.text(12, FontWeight.w500).copyWith(color: color);
    const mute = 'Tap to mute';
    return HUDBanner(
      severity: severity,
      child: Row(
        spacing: 10,
        children: [
          HUDIcon(severity.symbol ?? HUDIcons.warningFill,
              size: 20, color: color),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final scaler = MediaQuery.textScalerOf(context);
              double measure(String s, TextStyle style) {
                final painter = TextPainter(
                  text: TextSpan(text: s, style: style),
                  textDirection: TextDirection.ltr,
                  textScaler: scaler,
                  maxLines: 1,
                )..layout();
                final width = painter.width;
                painter.dispose();
                return width;
              }

              final fits = measure(text, main) + measure(mute, small) + 12 <=
                  box.maxWidth;
              if (fits) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(text, style: main, maxLines: 1, softWrap: false),
                    Text(mute, style: small, maxLines: 1, softWrap: false),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(text, style: main),
                  Text(mute, style: small),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _compact(
      HUDPalette p, HUDSeverity severity, String title, String value) {
    final color = severity.onBanner(p);
    return Container(
      constraints: const BoxConstraints.expand(),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: severity.bannerFill(p),
        borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  HUDIcon(severity.symbol ?? HUDIcons.warningFill,
                      size: 13, color: color),
                  Text(title,
                      maxLines: 1,
                      style: HUDFonts.text(13, FontWeight.w700)
                          .copyWith(color: color)),
                ],
              ),
            ),
          ),
          Flexible(
            child: HUDFitText(
              '${info.compactLabel} $value',
              alignment: Alignment.centerLeft,
              style: HUDFonts.text(17, FontWeight.w700)
                  .copyWith(color: color, fontFeatures: HUDFonts.tabular),
            ),
          ),
        ],
      ),
    );
  }
}
