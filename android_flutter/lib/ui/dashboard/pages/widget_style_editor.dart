import 'dart:math' as math;

import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../../core/vehicle/widget_catalogue.dart';
import '../../components/hud_controls.dart';
import '../../components/hud_list.dart';
import '../../components/hud_page.dart';
import '../../kit/hud_components.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import 'widget_source_info.dart';
import 'widget_styles.dart';

/// Style, size and graph span of one widget, with live previews (DESIGN 14.6).
class WidgetStyleEditor extends StatelessWidget {
  const WidgetStyleEditor({
    super.key,
    required this.widget,
    required this.isNew,
    required this.leading,
    required this.onChanged,
    required this.onChangeData,
    required this.onSave,
  });

  final DashboardWidget widget;
  final bool isNew;
  final Widget leading;
  final ValueChanged<DashboardWidget> onChanged;

  /// Null while adding: Back leads to the data list.
  final VoidCallback? onChangeData;
  final ValueChanged<DashboardWidget> onSave;

  /// New data may not support the old style.
  static DashboardWidget fixStyle(DashboardWidget widget, AppSettings settings) {
    final info = SourceInfo.of(widget.source, settings);
    final allowed = WidgetCatalogue.allowedStyles(widget.source,
        hasRange: info.range != null);
    if (allowed.contains(widget.style)) return widget;
    final suggested = WidgetCatalogue.suggestion(widget.source);
    return widget.copyWith(
      style: allowed.contains(suggested.style)
          ? suggested.style
          : WidgetStyle.number,
      size: suggested.size,
      span: suggested.span,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = HUDThemeScope.of(context);
    final shown = fixStyle(widget, app.settings);
    final sample = WidgetSample.read(shown.source, app);
    final allowed = WidgetCatalogue.allowedStyles(shown.source,
        hasRange: sample.info.range != null);
    final suggested = WidgetCatalogue.suggestion(shown.source).style;
    final large = isAccessibilitySize(context);
    final change = onChangeData;

    Widget card(WidgetStyle style) => _StyleCard(
          style: style,
          widget: shown,
          sample: sample,
          isAllowed: allowed.contains(style),
          isSuggested: style == suggested,
          onTap: () => onChanged(shown.copyWith(style: style)),
        );
    const styles = WidgetStyle.values;

    return HUDNavPage(
      title: sample.info.name,
      leading: leading,
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(HUDTheme.marginPortrait),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  _preview(shown, sample, large),
                  if (change != null)
                    HUDSecondaryButton(
                      onPressed: change,
                      child: const HUDIconLabel(
                          'Change data', HUDIcons.arrowsLeftRight),
                    ),
                  const HUDSectionHeader('Style'),
                  if (large)
                    for (final style in styles) card(style)
                  else
                    for (var i = 0; i < styles.length; i += 2)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: HUDTheme.gap,
                        children: [
                          Expanded(child: card(styles[i])),
                          Expanded(
                              child: i + 1 < styles.length
                                  ? card(styles[i + 1])
                                  : const SizedBox.shrink()),
                        ],
                      ),
                  const HUDSectionHeader('Size'),
                  _Segments<WidgetSize>(
                    selected: shown.size,
                    options: const [
                      (WidgetSize.half, 'Half'),
                      (WidgetSize.full, 'Full'),
                    ],
                    onSelect: (size) => onChanged(shown.copyWith(size: size)),
                  ),
                  if (shown.style == WidgetStyle.graph) ...[
                    const HUDSectionHeader('Time span'),
                    _Segments<GraphSpan>(
                      selected: shown.span,
                      options: [
                        for (final span in GraphSpan.values)
                          (span, span.title),
                      ],
                      onSelect: (span) =>
                          onChanged(shown.copyWith(span: span)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          ColoredBox(
            color: p.surface,
            child: SafeArea(
              top: false,
              child: hudPinnedBar(
                child: HUDPrimaryButton(
                  onPressed: () => onSave(shown),
                  child: Text(isNew ? 'Add' : 'Save'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The card as it will appear on the page.
  Widget _preview(DashboardWidget shown, WidgetSample sample, bool large) {
    final isWide = shown.size == WidgetSize.full;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'Preview, ${sample.info.name}',
      value: sample.spoken,
      child: LayoutBuilder(
        builder: (context, box) => Center(
          child: SizedBox(
            width: isWide || large
                ? box.maxWidth
                : math.max((box.maxWidth - HUDTheme.gap) / 2, 120),
            child: hudCard(
              severity: sample.severity,
              child: WidgetContent(
                widget: shown,
                sample: sample,
                isActive: true,
                isWide: isWide,
                onGraphSummary: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({
    required this.style,
    required this.widget,
    required this.sample,
    required this.isAllowed,
    required this.isSuggested,
    required this.onTap,
  });

  final WidgetStyle style;
  final DashboardWidget widget;
  final WidgetSample sample;
  final bool isAllowed;
  final bool isSuggested;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final isSelected = widget.style == style;
    final reason = sample.info.range == null
        ? 'Needs a known range'
        : 'Shown as a number only';
    final String value;
    if (!isAllowed) {
      value = reason;
    } else {
      value = isSuggested ? 'Suggested' : '';
    }
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      enabled: isAllowed,
      selected: isSelected,
      label: style.title,
      value: value,
      onTap: isAllowed ? onTap : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: isAllowed ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 112),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
            border: Border.all(
                color: isSelected ? p.accent : p.hairline,
                width: isSelected ? 2 : 1),
          ),
          child: Opacity(
            opacity: isAllowed ? 1 : 0.6,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    HUDIcon(style.symbol, size: 18, color: p.textPrimary),
                    Expanded(
                      child: HUDFitText(style.title,
                          alignment: Alignment.centerLeft,
                          style: HUDFonts.subheadline.copyWith(
                              color: p.textPrimary,
                              fontWeight: FontWeight.w600)),
                    ),
                    if (isSelected)
                      HUDIcon(HUDIcons.checkmarkCircleFill,
                          size: 20, color: p.accent),
                  ],
                ),
                if (isSuggested)
                  const Align(
                      alignment: Alignment.centerLeft,
                      child: HUDTag('Suggested', kind: HUDTagKind.reference)),
                if (isAllowed)
                  WidgetContent(
                    widget:
                        widget.copyWith(style: style, size: WidgetSize.half),
                    sample: sample,
                    isActive: true,
                    isWide: false,
                    showsHeader: false,
                    onGraphSummary: (_) {},
                  )
                else
                  Text(reason,
                      style:
                          HUDFonts.footnote.copyWith(color: p.textSecondary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Segmented choice in the look of the iPhone app.
class _Segments<T extends Object> extends StatelessWidget {
  const _Segments(
      {required this.selected, required this.options, required this.onSelect});

  final T selected;
  final List<(T, String)> options;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration:
          ShapeDecoration(shape: const StadiumBorder(), color: p.surface),
      child: Row(
        children: [
          for (final (value, title) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: value == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(value),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: ShapeDecoration(
                      shape: const StadiumBorder(),
                      color: value == selected ? p.surfaceHi : null,
                    ),
                    child: HUDFitText(title,
                        alignment: Alignment.center,
                        style: HUDFonts.subheadline.copyWith(
                            color: value == selected
                                ? p.accent
                                : p.textPrimary,
                            fontWeight:
                                value == selected ? FontWeight.w600 : null)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
