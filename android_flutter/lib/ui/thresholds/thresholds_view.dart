// Alert limits per metric.
import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/alerts.dart';
import '../components/hud_confirm.dart';
import '../components/hud_controls.dart';
import '../components/hud_form.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../dashboard/metric_info.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

class ThresholdsView extends StatefulWidget {
  const ThresholdsView({super.key});

  @override
  State<ThresholdsView> createState() => _ThresholdsViewState();
}

class _ThresholdsViewState extends State<ThresholdsView> {
  /// Goes up on a reset, so every field is built again with the new text.
  int _generation = 0;

  static void _store(
    AppController app, {
    List<ThresholdRule>? rules,
    int? consecutiveSamples,
  }) {
    final AlertSettings old = app.settings.alerts;
    app.settings = app.settings.copyWith(
      alerts: AlertSettings(
        rules: rules ?? old.rules,
        consecutiveSamples: consecutiveSamples ?? old.consecutiveSamples,
        renotifyAfter: old.renotifyAfter,
      ),
    );
  }

  static void _replace(AppController app, ThresholdRule rule) => _store(
        app,
        rules: <ThresholdRule>[
          for (final ThresholdRule old in app.settings.alerts.rules)
            old.id == rule.id ? rule : old,
        ],
      );

  static ThresholdRule? _rule(AppController app, String id) {
    for (final ThresholdRule rule in app.settings.alerts.rules) {
      if (rule.id == id) return rule;
    }
    return null;
  }

  static double? _limit(ThresholdRule rule, _Limit limit) => switch (limit) {
        _Limit.warnAbove => rule.warnAbove,
        _Limit.critAbove => rule.critAbove,
        _Limit.warnBelow => rule.warnBelow,
        _Limit.critBelow => rule.critBelow,
      };

  void _setLimit(String id, _Limit limit, double? value) {
    final AppController app = AppScope.read(context);
    final ThresholdRule? rule = _rule(app, id);
    if (rule == null || _limit(rule, limit) == value) return;
    _replace(
      app,
      ThresholdRule(
        id: rule.id,
        metric: rule.metric,
        warnAbove: limit == _Limit.warnAbove ? value : rule.warnAbove,
        critAbove: limit == _Limit.critAbove ? value : rule.critAbove,
        warnBelow: limit == _Limit.warnBelow ? value : rule.warnBelow,
        critBelow: limit == _Limit.critBelow ? value : rule.critBelow,
        requiresEngineRunning: rule.requiresEngineRunning,
        hysteresis: rule.hysteresis,
      ),
    );
  }

  void _setEngineRunning(String id, bool value) {
    final AppController app = AppScope.read(context);
    final ThresholdRule? rule = _rule(app, id);
    if (rule == null) return;
    _replace(
      app,
      ThresholdRule(
        id: rule.id,
        metric: rule.metric,
        warnAbove: rule.warnAbove,
        critAbove: rule.critAbove,
        warnBelow: rule.warnBelow,
        critBelow: rule.critBelow,
        requiresEngineRunning: value,
        hysteresis: rule.hysteresis,
        isGenericDefault: rule.isGenericDefault,
      ),
    );
  }

  Future<void> _reset() async {
    final bool confirmed = await hudConfirm(
      context,
      title: 'Reset thresholds to generic defaults?',
      action: 'Reset',
    );
    if (!confirmed || !mounted) return;
    final AppController app = AppScope.read(context);
    app.settings = app.settings.copyWith(alerts: AlertDefaults.settings);
    setState(() => _generation += 1);
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final AppSettings settings = app.settings;
    final int samples = settings.alerts.consecutiveSamples;

    return HUDNavPage(
      title: 'Thresholds',
      children: <Widget>[
        HUDListSection(
          children: <Widget>[
            hudRow(
              child: const HUDNote(
                'Generic defaults, not Nissan specs. Check your workshop '
                'manual and set values for your vehicle.',
                symbol: HUDIcons.info,
              ),
            ),
          ],
        ),
        for (final ThresholdRule rule in settings.alerts.rules)
          _section(rule, settings),
        HUDListSection(
          footer: const HUDListFooter(
            'An alert is raised only after this many readings in a row beyond '
            'the limit.',
          ),
          children: <Widget>[
            HUDStepperRow(
              'Consecutive samples: $samples',
              value: samples,
              min: 2,
              max: 10,
              onChanged: (int value) => _store(app, consecutiveSamples: value),
            ),
          ],
        ),
        HUDListSection(
          children: <Widget>[
            hudRow(
              onTap: () => unawaited(_reset()),
              child: const HUDDestructiveLabel(
                'Reset to generic defaults',
                HUDIcons.arrowCounterclockwise,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _section(ThresholdRule rule, AppSettings settings) {
    final MetricInfo info = MetricInfo.info(rule.metric, settings);
    const String empty = 'Leave a field empty to disable it.';
    return HUDListSection(
      key: ValueKey<String>('${rule.id}/$_generation'),
      header: HUDListHeader(info.name),
      footer: HUDListFooter(
        rule.isGenericDefault
            ? 'Generic default, not a Nissan specification. $empty'
            : empty,
      ),
      children: <Widget>[
        for (final _Limit limit in _Limit.values)
          _LimitField(
            title: limit.title,
            unit: info.unit,
            initial: _limit(rule, limit),
            onChanged: (double? value) => _setLimit(rule.id, limit, value),
          ),
        HUDToggleRow(
          'Only with engine running',
          value: rule.requiresEngineRunning,
          onChanged: (bool value) => _setEngineRunning(rule.id, value),
        ),
      ],
    );
  }
}

enum _Limit {
  warnAbove('Warn above'),
  critAbove('Critical above'),
  warnBelow('Warn below'),
  critBelow('Critical below');

  const _Limit(this.title);

  final String title;
}

class _LimitField extends StatefulWidget {
  const _LimitField({
    required this.title,
    required this.unit,
    required this.initial,
    required this.onChanged,
  });

  final String title;
  final String unit;
  final double? initial;
  final ValueChanged<double?> onChanged;

  @override
  State<_LimitField> createState() => _LimitFieldState();
}

class _LimitFieldState extends State<_LimitField> {
  final TextEditingController _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    final double? value = widget.initial;
    if (value != null) {
      _text.text =
          value.toStringAsFixed(value == value.truncateToDouble() ? 0 : 1);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _changed(String text) {
    final String clean = text.trim().replaceAll(',', '.');
    if (clean.isEmpty) {
      widget.onChanged(null);
      return;
    }
    // Text that is not a number yet keeps the old limit.
    final double? value = double.tryParse(clean);
    if (value != null && value.isFinite) widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    return hudRow(
      child: HUDFieldRow(
        widget.title,
        field: Row(
          children: <Widget>[
            Expanded(
              child: Semantics(
                label: '${widget.title}, ${widget.unit}',
                child: HUDNumberField(
                  controller: _text,
                  placeholder: 'Off',
                  onChanged: _changed,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 32),
              child: ExcludeSemantics(
                child: Text(
                  widget.unit,
                  style: HUDFonts.bodyText.copyWith(color: p.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
