import 'dart:math' as math;

import '../../core/interfaces.dart';
import '../../core/elm/consult_ii_metrics.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'fuel_economy_card.dart';
import 'fuel_range_card.dart';
import 'side_gauge.dart';

/// Grid of small tiles; the fuel cards take the full width below it.
class SecondaryStrip extends StatelessWidget {
  const SecondaryStrip({
    super.key,
    required this.keys,
    this.columns = 3,
    this.regular = false,
    this.onSelect,
    this.onLongPress,
  });

  final List<MetricKey> keys;
  final int columns;
  final bool regular;
  final ValueChanged<MetricKey>? onSelect;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final economy = ConsultIIMetrics.fuelEconomy.key;
    final range = ConsultIIMetrics.fuelRange.key;
    final tiles = [
      for (final key in keys)
        if (key != economy && key != range) key,
    ];
    final count = HUDTheme.columns(context, math.max(columns, 1));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: HUDTheme.gap,
      children: [
        for (var row = 0; row < tiles.length; row += count)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: HUDTheme.gap,
            children: [
              for (var i = row; i < row + count; i++)
                Expanded(
                  child: i < tiles.length
                      ? SideGauge(
                          key: ValueKey<MetricKey>(tiles[i]),
                          metric: tiles[i],
                          style: SideGaugeStyle.tile,
                          sweepDelay: 0.3,
                          regular: regular,
                          onSelect: onSelect,
                          onLongPress: onLongPress,
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        if (keys.contains(economy)) const FuelEconomyCard(),
        if (keys.contains(range)) const FuelRangeCard(),
      ],
    );
  }
}
