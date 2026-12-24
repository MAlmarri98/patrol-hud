import 'dart:math' as math;

import '../../../app/app_scope.dart';
import '../../../core/interfaces.dart';
import '../../components/hud_list.dart';
import '../../kit/arc_gauge_renderer.dart';
import '../../kit/hud_components.dart';
import '../../kit/hud_fonts.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../../kit/material.dart';
import '../landscape/compact_gauge.dart';
import '../metric_info.dart';
import '../side_gauge.dart' show relativeAge;
import 'graph_widget.dart';
import 'widget_card_fit.dart';
import 'widget_source_info.dart';

/// Widget content without the card, shared by the page and by the live previews (DESIGN 14.5).
class WidgetContent extends StatelessWidget {
  const WidgetContent({
    super.key,
    required this.widget,
    required this.sample,
    required this.isActive,
    required this.isWide,
    this.showsHeader = true,
    this.fit,
    this.onGraphSummary,
  });

  final DashboardWidget widget;
  final WidgetSample sample;
  final bool isActive;

  /// Full layout: larger digits, gauge with the value beside it, graph with all labels.
  final bool isWide;
  final bool showsHeader;

  /// Sideways sizes; null = upright and the editor previews. A sideways graph needs a bounded height.
  final WidgetCardFit? fit;
  final ValueChanged<String>? onGraphSummary;

  /// The sideways round gauge draws its label and states inside the arc.
  bool get _isCompactGauge => fit != null && widget.style == WidgetStyle.gauge;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final unavailable = sample.isUnavailable;
    final lastText = _isCompactGauge ? null : _lastText(context, sample);
    final fills = fit != null && widget.style == WidgetStyle.graph;

    final Widget style = switch (widget.style) {
      WidgetStyle.number => NumberWidget(sample: sample, isWide: isWide, fit: fit),
      WidgetStyle.bar => BarWidget(
          sample: sample, isWide: isWide, isActive: isActive, fit: fit),
      WidgetStyle.gauge => GaugeWidget(
          sample: sample, isWide: isWide, isActive: isActive, fit: fit),
      WidgetStyle.graph => GraphWidget(
          source: widget.source,
          span: widget.span,
          sample: sample,
          isWide: isWide,
          isActive: isActive,
          fillsHeight: fills,
          onSummary: onGraphSummary,
        ),
    };

    final inner = Opacity(
      opacity: unavailable ? 0.5 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          if (fills) Expanded(child: style) else style,
          if (lastText != null)
            HUDFitText(lastText,
                style: HUDFonts.caption2.copyWith(color: p.stale)),
        ],
      ),
    );

    return hudTextCap(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (showsHeader && !_isCompactGauge) _header(p),
          if (fills) Expanded(child: inner) else inner,
          if (unavailable && !_isCompactGauge)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                HUDIcon(HUDIcons.slashCircle, size: 13, color: p.textSecondary),
                Expanded(
                  child: Text('Unavailable on this vehicle',
                      style: HUDFonts.caption2.copyWith(color: p.textSecondary)),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _header(HUDPalette p) {
    final symbol = sample.severity.symbol;
    return Row(
      spacing: 6,
      children: [
        Expanded(
          child: Row(
            spacing: 6,
            children: [
              Flexible(
                  child: _WidgetLabel(
                      text: sample.info.label, isLandscape: fit != null)),
              if (sample.info.isApproximate)
                const Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: HUDTag('approx.', kind: HUDTagKind.reference),
                  ),
                ),
            ],
          ),
        ),
        if (symbol != null)
          HUDIcon(symbol, size: 14, color: sample.severity.color(p)),
        if (widget.style == WidgetStyle.graph)
          Text(widget.span.title,
              maxLines: 1,
              style: HUDTheme.axis.copyWith(color: p.textSecondary)),
      ],
    );
  }
}

/// "Last 5 sec ago" for an old value, else null.
String? _lastText(BuildContext context, WidgetSample sample) {
  final date = sample.reading.date;
  if (sample.reading.status != ReadingStatus.stale ||
      sample.isUnavailable ||
      date == null) {
    return null;
  }
  final now = AppScope.read(context).services.time.now();
  return 'Last ${relativeAge(now.difference(date))} ago';
}

/// 14 pt sideways; the shared label upright and at accessibility text sizes.
class _WidgetLabel extends StatelessWidget {
  const _WidgetLabel({
    required this.text,
    required this.isLandscape,
    this.alignment = Alignment.centerLeft,
  });

  final String text;
  final bool isLandscape;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final style = isLandscape && !isAccessibilitySize(context)
        ? HUDFonts.text(14, FontWeight.w600)
        : HUDTheme.label;
    return HUDFitText(text,
        alignment: alignment,
        style:
            style.copyWith(color: HUDThemeScope.of(context).textSecondary));
  }
}

/// Value with its unit: the given size upright, the card's size and a 15 pt unit sideways.
class _WidgetValue extends StatelessWidget {
  const _WidgetValue({required this.sample, required this.size, this.fit});

  final WidgetSample sample;
  final double size;
  final WidgetCardFit? fit;

  @override
  Widget build(BuildContext context) {
    final fit = this.fit;
    if (fit == null) {
      return HUDValueText(sample.text,
          unit: sample.unit,
          size: size,
          severity: sample.severity,
          isStale: !sample.isFresh);
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 4,
        children: [
          HUDValueText(sample.text,
              size: fit.valueSize,
              severity: sample.severity,
              isStale: !sample.isFresh),
          Padding(
            // Puts the unit on the line of the digits.
            padding: EdgeInsets.only(bottom: fit.valueSize * 0.12),
            child: Text(sample.unit,
                maxLines: 1,
                softWrap: false,
                style: HUDFonts.text(15, FontWeight.w500).copyWith(
                    color: HUDThemeScope.of(context).textSecondary)),
          ),
        ],
      ),
    );
  }
}

class NumberWidget extends StatelessWidget {
  const NumberWidget(
      {super.key, required this.sample, required this.isWide, this.fit});

  final WidgetSample sample;
  final bool isWide;
  final WidgetCardFit? fit;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: _WidgetValue(
              sample: sample,
              size: isWide ? 48 : HUDTheme.cardValueSize,
              fit: fit),
        ),
      );
}

class BarWidget extends StatelessWidget {
  const BarWidget({
    super.key,
    required this.sample,
    required this.isWide,
    required this.isActive,
    this.fit,
  });

  final WidgetSample sample;
  final bool isWide;
  final bool isActive;
  final WidgetCardFit? fit;

  @override
  Widget build(BuildContext context) {
    final p = HUDThemeScope.of(context);
    final rules = AppScope.of(context).settings.alerts.rules;
    final marks =
        sample.info.metric?.thresholdMarks(rules) ?? const <ScaleMark>[];
    final target = sample.fraction;
    final tint = sample.severity == HUDSeverity.normal
        ? null
        : sample.severity.color(p);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: _WidgetValue(
                sample: sample,
                size: isWide ? HUDTheme.cardValueSize : HUDTheme.tileValueSize,
                fit: fit),
          ),
          ExcludeSemantics(
            child: LiveFraction(
              target: (_) => target,
              sweeps: false,
              isActive: isActive,
              builder: (context, fraction) => CustomPaint(
                foregroundPainter: ScaleNotchPainter(marks, p),
                child: HUDLinearScale(
                  fraction: fraction,
                  zero: sample.info.zeroFraction,
                  height: isWide ? 8 : 4,
                  tint: tint,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GaugeWidget extends StatelessWidget {
  const GaugeWidget({
    super.key,
    required this.sample,
    required this.isWide,
    required this.isActive,
    this.fit,
  });

  final WidgetSample sample;
  final bool isWide;
  final bool isActive;
  final WidgetCardFit? fit;

  static const double _side = 108;

  @override
  Widget build(BuildContext context) {
    final fit = this.fit;
    final p = HUDThemeScope.of(context);
    if (fit != null) return _compact(context, p, fit.arc);
    if (isWide) {
      return Row(
        spacing: 16,
        children: [
          ArcFrame(
              side: _side, height: _side * 0.86, child: _arc(context, p, 8)),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: HUDValueText(sample.text,
                  unit: sample.unit,
                  size: 48,
                  severity: sample.severity,
                  isStale: !sample.isFresh),
            ),
          ),
        ],
      );
    }
    return Center(
      heightFactor: 1,
      child: SizedBox(
        width: _side,
        height: _side,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(child: _arc(context, p, 8)),
            SizedBox(
              width: _side * 0.66,
              child: Center(
                heightFactor: 1,
                child: HUDValueText(sample.text,
                    size: 30,
                    severity: sample.severity,
                    isStale: !sample.isFresh),
              ),
            ),
            Positioned(
              left: _side * 0.2,
              right: _side * 0.2,
              bottom: _side * 0.12,
              child: HUDFitText(sample.unit,
                  alignment: Alignment.center,
                  style: HUDTheme.unit.copyWith(color: p.textSecondary)),
            ),
          ],
        ),
      ),
    );
  }

  /// Sideways: everything inside the arc, so the gauge can use the whole card height.
  Widget _compact(BuildContext context, HUDPalette p, double side) {
    final symbol = sample.severity.symbol;
    return SizedBox(
      height: side * 0.92,
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ArcFrame(
              side: side,
              height: side * 0.92,
              child: Stack(
                children: [
                  Positioned.fill(child: _arc(context, p, side * 0.07)),
                  Positioned(
                    left: side * 0.17,
                    right: side * 0.17,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: HUDValueText(sample.text,
                          size: side * 0.3,
                          severity: sample.severity,
                          isStale: !sample.isFresh),
                    ),
                  ),
                  Positioned(
                    left: side * 0.22,
                    right: side * 0.22,
                    top: side * 0.63,
                    height: side * 0.15,
                    child: _caption(context, p, math.max(side * 0.13, 13)),
                  ),
                  Positioned(
                    left: side * 0.19,
                    right: side * 0.19,
                    top: side * 0.78,
                    height: side * 0.14,
                    child: _WidgetLabel(
                        text: sample.info.label,
                        isLandscape: true,
                        alignment: Alignment.center),
                  ),
                ],
              ),
            ),
          ),
          if (sample.info.isApproximate)
            const Positioned(
              left: 4,
              top: 4,
              child: HUDTag('approx.', kind: HUDTagKind.reference),
            ),
          if (symbol != null)
            Positioned(
              right: 4,
              top: 4,
              child: HUDIcon(symbol, size: 14, color: sample.severity.color(p)),
            ),
        ],
      ),
    );
  }

  /// The unit, or in its place why there is no live value, so nothing shifts.
  Widget _caption(BuildContext context, HUDPalette p, double size) {
    final last = _lastText(context, sample);
    final (String text, Color color, double points) = sample.isUnavailable
        ? ('Unavailable', p.textSecondary, 13)
        : last != null
            ? (last, p.stale, 13)
            : (sample.unit, p.textSecondary, size);
    return HUDFitText(text,
        alignment: Alignment.center,
        style:
            HUDFonts.text(points, FontWeight.w500).copyWith(color: color));
  }

  Widget _arc(BuildContext context, HUDPalette p, double stroke) {
    final rules = AppScope.of(context).settings.alerts.rules;
    final bands = sample.info.metric?.bandsResolved(rules) ?? const <ArcBand>[];
    final target = sample.fraction;
    return ExcludeSemantics(
      child: LiveFraction(
        target: (_) => target,
        sweeps: false,
        isActive: isActive,
        builder: (context, fraction) => CustomPaint(
          size: Size.infinite,
          painter: SideArcPainter(
            fraction: fraction,
            zero: sample.info.zeroFraction,
            severity: sample.severity,
            bands: bands,
            palette: p,
            strokeWidth: stroke + p.strokeBoost,
          ),
        ),
      ),
    );
  }
}
