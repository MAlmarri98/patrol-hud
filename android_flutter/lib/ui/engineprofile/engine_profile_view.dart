// Engine presets, rpm scale and rpm bands.
import 'dart:math' as math;

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/engine_profile.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

class EngineProfileView extends StatelessWidget {
  const EngineProfileView({super.key});

  static EngineProfile _with(
    EngineProfile e, {
    double? gaugeMaxRPM,
    double? redlineRPM,
    double? idleMaxRPM,
    double? highMinRPM,
  }) =>
      EngineProfile(
        name: e.name,
        gaugeMaxRPM: gaugeMaxRPM ?? e.gaugeMaxRPM,
        redlineRPM: redlineRPM ?? e.redlineRPM,
        idleMaxRPM: idleMaxRPM ?? e.idleMaxRPM,
        highMinRPM: highMinRPM ?? e.highMinRPM,
      );

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final EngineProfile engine = app.settings.engine;
    void save(EngineProfile value) =>
        app.settings = app.settings.copyWith(engine: value);

    return HUDNavPage(
      title: 'Engine profile',
      children: <Widget>[
        HUDListSection(
          header: const HUDListHeader('Presets'),
          footer: const HUDListFooter(
            'Presets are approximate starting points, not manufacturer '
            'specifications. Set the values to suit your engine.',
          ),
          children: <Widget>[
            for (final EngineProfile profile in EngineProfiles.presets)
              HUDSelectRow(
                profile.name,
                isSelected: engine == profile,
                action: () => save(profile),
              ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Scale (rpm)'),
          children: <Widget>[
            _RPMStepper(
              'Gauge maximum',
              value: engine.gaugeMaxRPM,
              min: 3000,
              max: 9000,
              onChanged: (double v) => save(_with(engine, gaugeMaxRPM: v)),
            ),
            _RPMStepper(
              'Redline starts at',
              value: engine.redlineRPM,
              min: 2000,
              max: 9000,
              onChanged: (double v) => save(_with(engine, redlineRPM: v)),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('RPM bands'),
          footer: const HUDListFooter(
            'Used to label RPM as idle, cruise or high.',
          ),
          children: <Widget>[
            _RPMStepper(
              'Idle band up to',
              value: engine.idleMaxRPM,
              min: 500,
              max: 2000,
              onChanged: (double v) => save(_with(engine, idleMaxRPM: v)),
            ),
            _RPMStepper(
              'High band from',
              value: engine.highMinRPM,
              min: 1500,
              max: 8000,
              onChanged: (double v) => save(_with(engine, highMinRPM: v)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Stepper row that moves in steps of 100 rpm.
class _RPMStepper extends StatelessWidget {
  const _RPMStepper(
    this.title, {
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String title;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final String text = value.toStringAsFixed(0);

    Widget button(String sign, String name, double step) {
      final double next = math.min(math.max(value + step, min), max);
      final bool enabled = next != value;
      return Semantics(
        button: true,
        enabled: enabled,
        label: '$name $title',
        value: text,
        excludeSemantics: true,
        onTap: enabled ? () => onChanged(next) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => onChanged(next) : null,
          child: SizedBox(
            width: 47,
            height: 44,
            child: Center(
              child: Text(
                sign,
                textScaler: TextScaler.noScaling,
                style: HUDFonts.text(22, FontWeight.w400)
                    .copyWith(color: enabled ? p.textPrimary : p.stale),
              ),
            ),
          ),
        ),
      );
    }

    return hudRow(
      child: Row(
        children: <Widget>[
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: <Widget>[
                Text(
                  title,
                  style: HUDFonts.bodyText.copyWith(color: p.textPrimary),
                ),
                Text(
                  text,
                  style: HUDFonts.bodyText.copyWith(color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: p.surfaceHi,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                button('\u2212', 'Decrease', -100),
                button('+', 'Increase', 100),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
