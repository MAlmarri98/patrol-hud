// One saved trip: summary, a chart per metric, and the CSV share.
import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/elm/consult_ii_metrics.dart';
import '../../core/interfaces.dart';
import '../../core/pid/metric_spec.dart';
import '../../core/vehicle/csv_exporter.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../components/hud_chart.dart';
import '../components/hud_page.dart';
import '../components/hud_spinner.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'trip_format.dart';

class TripDetailView extends StatefulWidget {
  const TripDetailView({super.key, required this.ref});

  final TripSummaryRef ref;

  @override
  State<TripDetailView> createState() => _TripDetailViewState();
}

class _TripDetailViewState extends State<TripDetailView> {
  Trip? _trip;
  String? _csv;
  String? _error;
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final AppController app = AppScope.read(context);
    try {
      final Trip trip = await app.trips.load(widget.ref.id);
      final Map<MetricKey, MetricLabel> names = <MetricKey, MetricLabel>{
        for (final MetricID id in MetricID.values)
          StandardMetric(id): (
            name: StandardPIDs.spec(id).name,
            unit: StandardPIDs.spec(id).unit
          ),
        for (final CustomPID c in app.settings.session.customPIDs)
          CustomMetric(c.id): (name: c.name, unit: c.unit),
        for (final ConsultIIExtraMetric x in ConsultIIMetrics.extras)
          x.key: (name: x.name, unit: x.unit),
      };
      final String csv = CSVExporter.csv(trip, names: names);
      if (!mounted) return;
      setState(() {
        _trip = trip;
        _csv = csv;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() =>
          _error = 'Could not load this trip: ${errorText(error)}');
    }
  }

  Future<void> _share(String csv) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    final String id = widget.ref.id;
    try {
      await AppScope.read(context).services.share.shareTextFile(
            fileName:
                'patrol-trip-${id.substring(0, id.length < 8 ? id.length : 8)}.csv',
            text: csv,
            mimeType: 'text/csv',
          );
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not share: ${errorText(error)}');
      }
    }
    if (mounted) setState(() => _isSharing = false);
  }

  static String _text(double? value, int decimals) =>
      value == null || !value.isFinite
          ? ReadingFormatter.placeholder
          : value.toStringAsFixed(decimals);

  /// No grouping, at most one decimal.
  static String _plain(double value) {
    final String text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  static List<HUDChartPoint> _points(Trip trip, MetricID id) {
    final MetricKey key = StandardMetric(id);
    final List<({DateTime date, double value})> samples =
        <({DateTime date, double value})>[];
    for (final TripRow row in trip.rows) {
      final double? value = row.values[key];
      if (value != null) samples.add((date: row.date, value: value));
    }
    return HUDChartPoint.segmented(samples);
  }

  static List<HUDChartRule> _thresholds(AppSettings settings, MetricID id) {
    final MetricKey key = StandardMetric(id);
    for (final ThresholdRule r in settings.alerts.rules) {
      if (r.metric != key) continue;
      final List<(double?, String, HUDSeverity)> limits =
          <(double?, String, HUDSeverity)>[
        (r.warnAbove, 'Warning', HUDSeverity.warning),
        (r.critAbove, 'Critical', HUDSeverity.critical),
        (r.warnBelow, 'Low warning', HUDSeverity.warning),
        (r.critBelow, 'Low critical', HUDSeverity.critical),
      ];
      final List<HUDChartRule> out = <HUDChartRule>[];
      for (int i = 0; i < limits.length; i++) {
        final (double? value, String name, HUDSeverity severity) = limits[i];
        if (value == null) continue;
        out.add(HUDChartRule(
            id: i,
            value: value,
            label: '$name ${_plain(value)}',
            severity: severity));
      }
      return out;
    }
    return const <HUDChartRule>[];
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final AppSettings settings = AppScope.of(context).settings;
    final Trip? trip = _trip;
    final String? csv = _csv;
    final String? error = _error;
    final double redline = settings.engine.redlineRPM;
    return HUDNavPage(
      title: hudDateTime(widget.ref.start),
      trailing: csv == null
          ? null
          : Semantics(
              button: true,
              label: 'Export CSV',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(_share(csv)),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child:
                        HUDIcon(HUDIcons.share, size: 22, color: p.accent),
                  ),
                ),
              ),
            ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(HUDTheme.marginPortrait,
            HUDTheme.marginPortrait, HUDTheme.marginPortrait, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: HUDTheme.gap,
          children: <Widget>[
            if (error != null)
              hudCard(
                child: Row(
                  children: <Widget>[
                    HUDIcon(HUDIcons.warningFill, size: 20, color: p.warn),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(error,
                          style: HUDFonts.bodyText
                              .copyWith(color: p.textPrimary)),
                    ),
                  ],
                ),
              ),
            if (trip != null) ...<Widget>[
              _summary(context, trip.summary),
              HUDTimeChart(
                  title: 'Speed',
                  unit: 'km/h',
                  points: _points(trip, MetricID.speed)),
              HUDTimeChart(
                title: 'RPM',
                unit: 'rpm',
                points: _points(trip, MetricID.rpm),
                rules: <HUDChartRule>[
                  HUDChartRule(
                      id: 0,
                      value: redline,
                      label: 'Redline ${_plain(redline)}',
                      severity: HUDSeverity.critical),
                ],
              ),
              HUDTimeChart(
                  title: 'Coolant',
                  unit: '\u00B0C',
                  points: _points(trip, MetricID.coolant),
                  rules: _thresholds(settings, MetricID.coolant)),
              HUDTimeChart(
                  title: 'Voltage',
                  unit: 'V',
                  decimals: 1,
                  points: _points(trip, MetricID.voltage),
                  rules: _thresholds(settings, MetricID.voltage)),
            ] else if (error == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: HUDSpinner()),
              ),
          ],
        ),
      ),
    );
  }

  Widget _summary(BuildContext context, TripSummary s) {
    final double hours = s.duration.inMilliseconds / 3600000;
    final double? km = s.distanceKm;
    final double? average = km != null && hours > 0 ? km / hours : null;
    final List<Widget> stats = <Widget>[
      HUDStat(label: 'Duration', value: tripDurationText(s.duration)),
      HUDStat(label: 'Distance', value: _text(km, 1), unit: 'km'),
      HUDStat(
          label: 'Average speed',
          value: _text(average, 0),
          unit: 'km/h',
          isReference: true),
      HUDStat(
          label: 'Max RPM',
          value: _text(s.maxRPM, 0),
          unit: 'rpm',
          isReference: true),
      HUDStat(
          label: 'Max coolant',
          value: _text(s.maxCoolant, 0),
          unit: '\u00B0C',
          isReference: true),
      HUDStat(
          label: 'Min voltage',
          value: _text(s.minVoltage, 1),
          unit: 'V',
          isReference: true),
      HUDStat(
          label: 'Fuel used (approx.)',
          value: _text(s.fuelLiters, 1),
          unit: 'L',
          isReference: true),
      HUDStat(
          label: 'Average (approx.)',
          value: _text(s.avgLitersPer100, 1),
          unit: 'L/100 km',
          isReference: true),
    ];
    return hudCard(
        child: HUDStatGrid(columns: HUDTheme.columns(context, 2), children: stats));
  }
}

/// Rows of equal columns, top aligned.
class HUDStatGrid extends StatelessWidget {
  const HUDStatGrid({
    super.key,
    required this.columns,
    this.rowSpacing = 14,
    required this.children,
  });

  final int columns;
  final double rowSpacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: rowSpacing,
        children: <Widget>[
          for (int start = 0; start < children.length; start += columns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: HUDTheme.gap,
              children: <Widget>[
                for (int i = start; i < start + columns; i++)
                  Expanded(
                    child: i < children.length
                        ? children[i]
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      );
}
