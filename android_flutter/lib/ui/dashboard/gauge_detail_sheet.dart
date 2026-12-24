import 'dart:async';
import 'dart:math' as math;

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../components/hud_format.dart';
import '../components/hud_page.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'metric_info.dart';

/// Everything known about one metric. Opens when a gauge or tile is tapped.
class GaugeDetailSheet extends StatelessWidget {
  const GaugeDetailSheet({super.key, required this.metric});

  final MetricKey metric;

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final HUDPalette p = HUDThemeScope.of(context);
    final MetricInfo info = MetricInfo.info(metric, app.settings);
    final Reading reading = app.snapshot.reading(metric);
    final String text = info.text(reading);
    final double? value = reading.value;
    final bool isLive = reading.status == ReadingStatus.fresh &&
        text != ReadingFormatter.placeholder;
    final HUDSeverity level = app.snapshot.level(metric).hudSeverity;
    final HUDSeverity severity = isLive ? level : HUDSeverity.normal;
    final List<ThresholdRule> rules = app.settings.alerts.rules;
    final String unitSuffix = info.unit.isEmpty ? '' : ' ${info.unit}';

    final String status = switch (reading.status) {
      ReadingStatus.fresh => 'Live',
      ReadingStatus.stale => 'Stale (no recent sample)',
      ReadingStatus.unsupported => 'Not supported by this vehicle',
      ReadingStatus.missing => 'No data',
    };
    final DateTime? date = reading.date;
    final double? rate = app.diagnostics.rateHz[metric];
    final HUDIcons? symbol = level.symbol;
    final String spoken = level.spoken;
    final TextStyle axis =
        HUDTheme.axis.copyWith(color: p.textSecondary);

    Widget limit(String title, double? at, HUDSeverity level) => at == null
        ? const SizedBox.shrink()
        : _DetailRow(title, '${hudNumber(at)}$unitSuffix', severity: level);

    return HUDNavPage(
      title: info.label,
      leading: const SizedBox.shrink(),
      trailing: HUDBarButton(
        'Done',
        onPressed: () => unawaited(Navigator.of(context).maybePop<void>()),
      ),
      children: <Widget>[
        HUDCard(
          severity: severity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              HUDLabel(info.name),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: HUDValueText(
                  text,
                  unit: info.unit,
                  size: HUDTheme.detailValueSize,
                  severity: severity,
                  isStale: !isLive,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  if (symbol != null) ...<Widget>[
                    HUDIcon(symbol, size: 16, color: level.color(p)),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      symbol != null && spoken.isNotEmpty
                          ? '${spoken[0].toUpperCase()}${spoken.substring(1)}'
                          : status,
                      style: HUDFonts.text(15, FontWeight.w600).copyWith(
                        color:
                            symbol != null ? p.textPrimary : p.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) => Stack(
                  children: <Widget>[
                    HUDLinearScale(
                      fraction: isLive && value != null
                          ? info.fraction(value)
                          : null,
                      zero: info.zeroFraction,
                      height: 8,
                    ),
                    for (final ScaleMark mark in info.thresholdMarks(rules))
                      Positioned(
                        left: math.min(
                          math.max(box.maxWidth * mark.position - 1, 0.0),
                          math.max(box.maxWidth - 2, 0.0),
                        ),
                        top: 0,
                        bottom: 0,
                        width: 2,
                        child: ColoredBox(color: mark.severity.color(p)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  Text(hudNumber(info.range.min), style: axis),
                  const Spacer(),
                  Text(hudNumber(info.range.max), style: axis),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: HUDTheme.gap),
        HUDCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _DetailRow('Status', status, first: true),
              if (date != null) _DetailRow('Last sample', hudTime(date)),
              if (rate != null)
                _DetailRow('Update rate', '${rate.toStringAsFixed(1)} Hz'),
              _DetailRow(
                'Gauge range',
                '${hudNumber(info.range.min)} to '
                    '${hudNumber(info.range.max)}$unitSuffix',
              ),
              for (final ThresholdRule rule in rules
                  .where((ThresholdRule rule) => rule.metric == metric)
                  .take(1)) ...<Widget>[
                  limit('Warn above', rule.warnAbove, HUDSeverity.warning),
                  limit('Critical above', rule.critAbove, HUDSeverity.critical),
                  limit('Warn below', rule.warnBelow, HUDSeverity.warning),
                  limit('Critical below', rule.critBelow, HUDSeverity.critical),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.title, this.value, {this.severity, this.first = false});

  final String title;
  final String value;
  final HUDSeverity? severity;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final HUDSeverity? level = severity;
    final HUDIcons? symbol = level?.symbol;
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 12),
      child: MergeSemantics(
        // The value moves under the title when both do not fit on one line.
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 2,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (level != null && symbol != null) ...<Widget>[
                    HUDIcon(symbol, size: 15, color: level.color(p)),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      style: HUDFonts.subheadline
                          .copyWith(color: p.textSecondary),
                    ),
                  ),
                ],
              ),
              Text(
                value,
                style: HUDFonts.subheadline.copyWith(
                  color: p.textPrimary,
                  fontFeatures: HUDFonts.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
