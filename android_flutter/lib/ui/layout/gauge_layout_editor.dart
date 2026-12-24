import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/elm/consult_ii_metrics.dart';
import '../../core/interfaces.dart';
import '../../core/pid/supported_pids.dart';
import '../../core/vehicle/app_settings.dart';
import '../../core/vehicle/layout_repair.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../components/hud_confirm.dart';
import '../components/hud_form.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../dashboard/gauge_picker/gauge_picker_model.dart';
import '../dashboard/metric_info.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// Gauge choice: flank cards, tiles that can be reordered, and what else the
/// car offers. Every change is saved at once (DESIGN 17.5).
class GaugeLayoutEditor extends StatefulWidget {
  const GaugeLayoutEditor({super.key});

  @override
  State<GaugeLayoutEditor> createState() => _GaugeLayoutEditorState();
}

class _GaugeLayoutEditorState extends State<GaugeLayoutEditor> {
  static const String _capabilitiesNote =
      'Vehicle capabilities load after connecting';

  void _apply(GaugeLayout Function(GaugeLayout layout) change) {
    final AppController app = AppScope.read(context);
    final GaugeLayout next = change(app.settings.layout);
    if (next == app.settings.layout) return;
    app.settings = app.settings.copyWith(layout: next);
  }

  Future<void> _reset() async {
    final bool confirmed = await hudConfirm(
      context,
      title: 'Reset the gauge layout?',
      action: 'Reset layout',
    );
    if (!mounted || !confirmed) return;
    final bool consult = AppScope.read(context).settings.usesConsultSession;
    _apply((_) => consult ? ConsultLayout.standard : GaugeLayout.standard);
  }

  static SupportedPIDs _supported(AppController app) {
    if (app.settings.usesConsultSession) return ConsultIIMetrics.supported;
    final SupportedPIDs out = SupportedPIDs();
    for (final PID pid in app.diagnostics.supported) {
      if (pid.mode == 1) out.insert(pid.code);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final AppController app = AppScope.of(context);
    final AppSettings settings = app.settings;
    final HUDPalette p = HUDThemeScope.of(context);
    // Consult II mode offers only the values this car provides; unconfirmed
    // ones say so in their name.
    final bool consult = settings.usesConsultSession;
    final List<MetricKey>? consultKeys =
        consult ? ConsultLayout.pickerKeys : null;
    final SupportedPIDs supported = _supported(app);
    final GaugePickerSections sections = GaugePickerLogic.sections(
      supported: supported,
      customPIDs: consult ? const <CustomPID>[] : settings.session.customPIDs,
      layout: settings.layout,
      consultKeys: consultKeys,
    );

    Widget flank(
      String title,
      MetricKey selection,
      ValueChanged<MetricKey> onChanged,
    ) {
      String name(MetricKey key) {
        final String text = MetricInfo.info(key, settings).name;
        final bool ok = key == selection ||
            GaugePickerLogic.isSupported(key, supported: supported);
        return ok ? text : '$text (not supported)';
      }

      return HUDPickerRow<MetricKey>(
        title,
        value: selection,
        options: <(MetricKey, String)>[
          for (final MetricKey key in GaugePickerLogic.flankOptions(
            consultKeys: consultKeys,
            customPIDs: settings.session.customPIDs,
            selection: selection,
          ))
            (key, name(key)),
        ],
        onChanged: onChanged,
      );
    }

    List<Widget> rows(List<GaugePickerRow> list) => <Widget>[
          for (final GaugePickerRow row in list)
            _GaugeRow(
              key: ValueKey<MetricKey>(row.key),
              row: row,
              isOn: false,
              info: MetricInfo.info(row.key, settings),
              onChanged: (bool _) =>
                  _apply((GaugeLayout l) => GaugePickerLogic.adding(row.key, to: l)),
            ),
        ];

    final List<GaugePickerRow> onDashboard = sections.onDashboard;
    return HUDNavPage(
      title: 'Gauges',
      trailing: HUDBarButton(
        'Done',
        onPressed: () => unawaited(Navigator.of(context).maybePop<void>()),
      ),
      children: <Widget>[
        HUDListSection(
          header: const HUDSectionHeader('Flank cards'),
          children: <Widget>[
            flank(
              'Left card',
              settings.layout.left,
              (MetricKey key) => _apply((GaugeLayout l) =>
                  GaugePickerLogic.settingLeft(key, layout: l)),
            ),
            flank(
              'Right card',
              settings.layout.right,
              (MetricKey key) => _apply((GaugeLayout l) =>
                  GaugePickerLogic.settingRight(key, layout: l)),
            ),
          ],
        ),
        HUDListSection(
          header: HUDSectionHeader(
            'On dashboard',
            detail: '${onDashboard.length} of ${GaugePickerLogic.maxStrip}',
          ),
          footer: sections.isFull
              ? const HUDListFooter('Remove a gauge to add another (6 max)')
              : null,
          children: <Widget>[
            if (onDashboard.isEmpty)
              hudRow(
                child: Text(
                  'No secondary gauges. Turn some on below.',
                  style: HUDFonts.footnote.copyWith(color: p.textSecondary),
                ),
              )
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                primary: false,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                proxyDecorator:
                    (Widget child, int index, Animation<double> animation) =>
                        Material(color: p.surfaceHi, child: child),
                itemCount: onDashboard.length,
                // ignore: deprecated_member_use
                onReorder: (int from, int to) => _apply((GaugeLayout l) =>
                    GaugePickerLogic.moving(l, from: from, to: to)),
                itemBuilder: (BuildContext context, int index) {
                  final GaugePickerRow row = onDashboard[index];
                  return Column(
                    key: ValueKey<MetricKey>(row.key),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (index > 0)
                        Container(
                          height: 0.5,
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          color: p.hairline,
                        ),
                      _GaugeRow(
                        row: row,
                        isOn: true,
                        info: MetricInfo.info(row.key, settings),
                        dragIndex: index,
                        onChanged: (bool _) => _apply((GaugeLayout l) =>
                            GaugePickerLogic.removing(row.key, from: l)),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
        if (sections.available.isNotEmpty || !sections.capabilitiesKnown)
          HUDListSection(
            header: sections.available.isEmpty
                ? null
                : const HUDSectionHeader('Available'),
            footer: sections.capabilitiesKnown
                ? null
                : const HUDListFooter(_capabilitiesNote),
            children: rows(sections.available),
          ),
        if (sections.custom.isNotEmpty)
          HUDListSection(
            header:
                HUDSectionHeader(consult ? 'Consult II values' : 'Custom PIDs'),
            children: rows(sections.custom),
          ),
        if (sections.unsupported.isNotEmpty)
          HUDListSection(
            header: const HUDSectionHeader('Not supported by this vehicle'),
            children: rows(sections.unsupported),
          ),
        HUDListSection(
          children: <Widget>[
            Semantics(
              button: true,
              child: hudRow(
                onTap: () => unawaited(_reset()),
                child: Text(
                  'Reset to default layout',
                  style: HUDFonts.bodyText.copyWith(color: p.crit),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _GaugeRow extends StatelessWidget {
  const _GaugeRow({
    super.key,
    required this.row,
    required this.isOn,
    required this.info,
    required this.onChanged,
    this.dragIndex,
  });

  final GaugePickerRow row;
  final bool isOn;
  final MetricInfo info;
  final ValueChanged<bool> onChanged;

  /// Position in the reorderable list; null hides the drag handle.
  final int? dragIndex;

  static HUDIcons _symbol(MetricKey key) => switch (key) {
        CustomMetric() => HUDIcons.waveform,
        StandardMetric(:final MetricID id) => switch (id) {
            MetricID.rpm || MetricID.boost => HUDIcons.gauge,
            MetricID.coolant => HUDIcons.thermometer,
            MetricID.speed => HUDIcons.speedometer,
            MetricID.voltage => HUDIcons.battery,
            MetricID.load => HUDIcons.engine,
            MetricID.throttle => HUDIcons.pedal,
            MetricID.intakeTemp || MetricID.maf => HUDIcons.wind,
            MetricID.timing => HUDIcons.stopwatch,
            MetricID.stft1 || MetricID.ltft1 => HUDIcons.fuelPump,
            MetricID.oilTemp => HUDIcons.oilCan,
            MetricID.baro => HUDIcons.barometer,
          },
      };

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final bool supported = row.isSupported;
    // Tiles already on can always be removed.
    final bool enabled = isOn || (supported && row.isToggleEnabled);
    final int? index = dragIndex;
    final Widget toggle = MergeSemantics(
      child: Semantics(
        toggled: isOn,
        enabled: enabled,
        hint: supported ? null : 'Not supported by this vehicle, dimmed',
        child: hudRow(
          onTap: enabled ? () => onChanged(!isOn) : null,
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 28,
                child: Center(
                  child: HUDIcon(
                    _symbol(row.key),
                    size: 20,
                    color: supported ? p.accent : p.stale,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      info.name,
                      style: HUDFonts.bodyText.copyWith(
                        color: supported ? p.textPrimary : p.stale,
                      ),
                    ),
                    if (!supported) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        'Not supported by this vehicle',
                        style: HUDFonts.caption.copyWith(color: p.stale),
                      ),
                    ] else if (info.unit.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      _GaugeRowValue(info),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Opacity(
                opacity: enabled ? 1 : 0.5,
                child: HUDSwitch(value: isOn),
              ),
            ],
          ),
        ),
      ),
    );
    if (index == null) return toggle;
    return Row(
      children: <Widget>[
        Expanded(child: toggle),
        ReorderableDragStartListener(
          index: index,
          child: Semantics(
            label: 'Reorder ${info.name}',
            child: SizedBox(
              width: 44,
              height: 52,
              child: Center(
                child: HUDIcon(
                  HUDIcons.dragHandle,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Current value under a gauge name; the unit alone without a fresh sample.
class _GaugeRowValue extends StatelessWidget {
  const _GaugeRowValue(this.info);

  final MetricInfo info;

  @override
  Widget build(BuildContext context) {
    final Reading reading = AppScope.of(context).snapshot.reading(info.key);
    final String text = info.text(reading);
    final bool isLive = reading.status == ReadingStatus.fresh &&
        text != ReadingFormatter.placeholder;
    return Text(
      isLive ? '$text ${info.unit}' : info.unit,
      semanticsLabel: info.unit,
      style: HUDFonts.caption.copyWith(
        color: HUDThemeScope.of(context).textSecondary,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
    );
  }
}
