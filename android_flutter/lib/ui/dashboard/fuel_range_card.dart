import 'dart:async';
import 'dart:math' as math;

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/app_settings.dart';
import '../components/hud_controls.dart';
import '../components/hud_form.dart';
import '../components/hud_format.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'metric_info.dart';

/// Approximate range, liters left and km since the last refuel.
/// The level is counted from the refuels the user enters, never read from the car.
class FuelRangeCard extends StatelessWidget {
  const FuelRangeCard({super.key});

  /// Below this share of the tank the bar turns amber and says "Low".
  static const double _lowLevel = 0.15;

  static double? _rangeKm(FuelTank tank, double? litersPer100) {
    final double? left = tank.remainingLiters;
    if (left == null ||
        litersPer100 == null ||
        !litersPer100.isFinite ||
        litersPer100 <= 0) {
      return null;
    }
    return left / litersPer100 * 100;
  }

  static double? _tankLevel(FuelTank tank, double capacity) {
    final double? left = tank.remainingLiters;
    if (left == null || !(capacity > 0)) return null;
    return math.min(math.max(left / capacity, 0.0), 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final HUDPalette palette = HUDThemeScope.of(context);
    final FuelTank tank = app.fuelTank;
    final bool shown = estimatesShown(app);
    final double? range = shown
        ? _rangeKm(tank, app.settings.fuelTargetLitersPer100)
        : null;
    final double? level = shown
        ? _tankLevel(tank, app.settings.fuelTankCapacityLiters)
        : null;
    final bool isLow = level != null && level < _lowLevel;
    final double? left = shown ? tank.remainingLiters : null;
    final double? since = shown ? tank.kmSinceRefuel : null;

    return HUDCard(
      severity: isLow ? HUDSeverity.warning : HUDSeverity.normal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Flexible(child: HUDLabel('Fuel range')),
              const SizedBox(width: 8),
              const HUDTag('approx.', kind: HUDTagKind.reference),
              const Spacer(),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(
                      hudSheet(context, const RefuelSheet(), heightFactor: 0.6)),
                  child: hudGlassControl(
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(minHeight: HUDTheme.minTouch),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(
                            'Refuel',
                            maxLines: 1,
                            style: HUDFonts.text(15, FontWeight.w600)
                                .copyWith(color: palette.accent),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // "Low" moves under the value when both do not fit on one line.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: <Widget>[
                HUDValueText(
                  range == null || !range.isFinite
                      ? '--'
                      : '\u2248 ${range.toStringAsFixed(0)}',
                  unit: 'km left',
                  size: HUDTheme.cardValueSize,
                  severity:
                      isLow ? HUDSeverity.warning : HUDSeverity.normal,
                  isStale: range == null,
                ),
                if (isLow)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: <Widget>[
                      HUDIcon(HUDIcons.fuelPumpFill,
                          size: 15, color: palette.warn),
                      Text(
                        'Low',
                        semanticsLabel: 'Low fuel',
                        style: HUDFonts.text(15, FontWeight.w600)
                            .copyWith(color: palette.warn),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Semantics(
            excludeSemantics: true,
            label: level == null
                ? 'Tank level not set'
                : 'Tank about ${(level * 100).toStringAsFixed(0)} percent full',
            child: DefaultTextStyle.merge(
              style: HUDTheme.label.copyWith(color: palette.textSecondary),
              child: Row(
                children: <Widget>[
                  const Text('E'),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CustomPaint(
                      foregroundPainter:
                          _QuarterNotchPainter(palette.textSecondary),
                      child: HUDLinearScale(
                        fraction: level,
                        height: 10,
                        tint: isLow ? palette.warn : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('F'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: <Widget>[
              HUDStat(
                label: 'Left in tank',
                value: left == null ? '--' : '\u2248 ${left.toStringAsFixed(0)}',
                unit: 'L',
              ),
              HUDStat(
                label: 'Since refuel',
                value: since == null ? '--' : since.toStringAsFixed(0),
                unit: 'km',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tank.lastRefuel == null
                ? 'Tap Refuel at your next fill-up to start counting.'
                : 'Driving while the app is not connected is not counted. Entering the odometer when you refuel corrects the distance for the next calibration, not the liters left.',
            style: HUDFonts.footnote.copyWith(color: palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Marks at 1/4, 1/2 and 3/4 of the level bar.
class _QuarterNotchPainter extends CustomPainter {
  const _QuarterNotchPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = color;
    for (final double position in const <double>[0.25, 0.5, 0.75]) {
      canvas.drawRect(
        Rect.fromLTWH(size.width * position - 0.5, size.height - 6, 1, 4),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_QuarterNotchPainter oldDelegate) =>
      oldDelegate.color != color;
}

class RefuelSheet extends StatefulWidget {
  const RefuelSheet({super.key});

  @override
  State<RefuelSheet> createState() => _RefuelSheetState();
}

class _RefuelSheetState extends State<RefuelSheet> {
  final TextEditingController _liters = TextEditingController(text: '125');
  final TextEditingController _odometer = TextEditingController();
  bool _full = true;

  @override
  void initState() {
    super.initState();
    _liters.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _liters.dispose();
    _odometer.dispose();
    super.dispose();
  }

  void _save() {
    final double? liters = hudParsePositive(_liters.text);
    if (liters == null) return;
    AppScope.read(context).refuel(
      liters: liters,
      full: _full,
      odometerKm: hudParsePositive(_odometer.text),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bool isValid = hudParsePositive(_liters.text) != null;
    return HUDNavPage(
      title: 'Refuel',
      leading: HUDBarButton('Cancel',
          onPressed: () => unawaited(Navigator.of(context).maybePop<void>())),
      trailing: HUDBarButton('Save',
          prominent: true, onPressed: isValid ? _save : null),
      children: <Widget>[
        HUDListSection(
          footer: const HUDListFooter(
              'Full sets the level to your tank capacity. Otherwise the liters are added to what is left.'),
          children: <Widget>[
            hudRow(
              child: HUDFieldRow('Liters added',
                  field:
                      HUDNumberField(controller: _liters, placeholder: '125')),
            ),
            HUDToggleRow('Filled to full',
                value: _full,
                onChanged: (bool value) => setState(() => _full = value)),
            hudRow(
              child: HUDFieldRow('Odometer (km)',
                  field: HUDNumberField(
                      controller: _odometer,
                      placeholder: 'Optional',
                      decimal: false)),
            ),
          ],
        ),
        SizedBox(height: MediaQuery.viewInsetsOf(context).bottom),
      ],
    );
  }
}
