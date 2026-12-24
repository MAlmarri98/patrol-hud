import 'dart:math' as math;

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/app_settings.dart';
import '../components/hud_chart.dart';
import '../components/hud_list.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'metric_info.dart';

/// Fuel use now, the trip average and the last hour as a graph.
class FuelEconomyCard extends StatelessWidget {
  const FuelEconomyCard({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final fuel = controller.fuel;
    final shown = estimatesShown(controller);
    final display = shown ? fuel.display() : null;
    final average = shown ? fuel.tripAverage : null;
    final target = controller.settings.fuelTargetLitersPer100;
    final targetText = target == null
        ? null
        : 'Target ${target.toStringAsFixed(1)} L/100 km';
    final history = shown ? fuel.history : const <FuelPoint>[];

    final now = HUDValueText(
      display == null ? '--' : display.value.toStringAsFixed(1),
      unit: switch (display?.unit) {
        FuelDisplayUnit.litersPerHour => 'L/h',
        FuelDisplayUnit.litersPer100 || null => 'L/100 km',
      },
      size: HUDTheme.cardValueSize,
      isStale: display == null,
    );
    final trip = HUDStat(
      label: 'Trip avg',
      value: average == null ? '--' : average.toStringAsFixed(1),
      unit: 'L/100 km',
      isReference: true,
    );
    return MergeSemantics(
      child: HUDCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            const Row(spacing: 8, children: [
              Flexible(child: HUDLabel('Fuel economy')),
              HUDTag('approx.', kind: HUDTagKind.reference),
            ]),
            if (isAccessibilitySize(context))
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [now, trip],
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 16,
                children: [Flexible(child: now), Flexible(child: trip)],
              ),
            if (history.length >= 2)
              hudTextCap(child: _graph(context, history, target, targetText))
            else
              _empty(context, targetText),
          ],
        ),
      ),
    );
  }

  Widget _graph(BuildContext context, List<FuelPoint> history, double? target,
      String? targetText) {
    final p = HUDThemeScope.of(context);
    return ExcludeSemantics(
      child: hudChart(
        points: [
          for (var i = 0; i < history.length; i++)
            HUDChartPoint(
              id: i,
              date: history[i].date,
              value: math.min(history[i].litersPer100, 40.0),
            ),
        ],
        lower: 0,
        upper: 40,
        height: 120,
        yTicks: const [0, 10, 20, 30, 40],
        xTickCount: 3,
        yLabel: 'L/100 km',
        isSmooth: true,
        rules: [
          if (target != null && targetText != null)
            HUDReferenceRule(
              value: target,
              label: targetText,
              color: p.reference,
              isDashed: true,
              isAbove: target <= 32,
            ),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, String? targetText) {
    final style = HUDFonts.footnote
        .copyWith(color: HUDThemeScope.of(context).textSecondary);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          Text('Drive to build the graph',
              textAlign: TextAlign.center, style: style),
          if (targetText != null)
            Text(targetText, textAlign: TextAlign.center, style: style),
        ],
      ),
    );
  }
}
