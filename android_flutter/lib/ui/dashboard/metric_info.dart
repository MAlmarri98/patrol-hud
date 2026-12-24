import '../../app/app_scope.dart';
import '../../core/elm/consult_ii_metrics.dart';
import '../../core/interfaces.dart';
import '../../core/pid/metric_spec.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../kit/arc_gauge_renderer.dart';
import '../kit/hud_theme.dart';

/// True when fuel and other estimated values may be shown. They stay "--" while
/// the running session cannot supply the data they are calculated from.
/// Same rule as the model uses for its derived readings.
bool estimatesShown(AppController app) {
  final VehicleProtocol protocol = app.settings.vehicleProtocol;
  return protocol == VehicleProtocol.mercedesE63W213 ||
      (!app.hasSession && protocol == VehicleProtocol.nissanConsultII) ||
      ConsultIIMetrics.estimatesValid(
        isDemo: app.settings.transport is DemoTransport,
        consultRunning: app.isConsultSession,
      );
}

/// A warning or critical limit on a linear scale.
class ScaleMark extends Value {
  const ScaleMark(this.position, this.severity);

  final double position;
  final HUDSeverity severity;

  @override
  List<Object?> get props => [position, severity];
}

/// How a metric is named, formatted and scaled on screen.
class MetricInfo {
  const MetricInfo({
    required this.key,
    required this.label,
    required this.name,
    required this.unit,
    required this.decimals,
    required this.range,
    this.zero,
    this.supportsCode,
  });

  /// Display data for [key] with the engine profile and custom PIDs of [settings].
  factory MetricInfo.info(MetricKey key, AppSettings settings) => switch (key) {
        StandardMetric(:final id) => _standard(key, id, settings),
        CustomMetric(:final uuid) => _custom(key, uuid, settings),
      };

  final MetricKey key;
  final String label;
  final String name;
  final String unit;
  final int decimals;
  final NumRange range;

  /// Signed metrics fill from here.
  final double? zero;

  /// Mode 01 PID code, for the supported check.
  final int? supportsCode;

  static MetricInfo _custom(MetricKey key, String uuid, AppSettings settings) {
    final extra = ConsultIIMetrics.extra(uuid);
    if (extra != null) {
      return MetricInfo(
        key: key,
        label: extra.name,
        name: extra.name,
        unit: extra.unit,
        decimals: extra.decimals,
        range: extra.range,
        zero: extra.range.min < 0 ? 0 : null,
      );
    }
    for (final pid in settings.session.customPIDs) {
      if (pid.id != uuid) continue;
      return MetricInfo(
        key: key,
        label: pid.name,
        name: pid.name,
        unit: pid.unit,
        decimals: pid.range.max - pid.range.min > 50 ? 0 : 1,
        range: pid.range,
        zero: pid.range.min < 0 ? 0 : null,
      );
    }
    return MetricInfo(
      key: key,
      label: 'Custom',
      name: 'Custom PID (removed)',
      unit: '',
      decimals: 1,
      range: const NumRange(0, 1),
    );
  }

  static MetricInfo _standard(MetricKey key, MetricID id, AppSettings settings) {
    final spec = StandardPIDs.spec(id);
    final (String label, NumRange range, double? zero) = switch (id) {
      MetricID.rpm => ('RPM', NumRange(0, settings.engine.gaugeMaxRPM), null),
      MetricID.coolant => ('Coolant', const NumRange(40, 130), null),
      MetricID.speed => ('Speed', const NumRange(0, 220), null),
      MetricID.voltage => ('Volts', const NumRange(9, 16), null),
      MetricID.load => ('Load', const NumRange(0, 100), null),
      MetricID.throttle => ('Throttle', const NumRange(0, 100), null),
      MetricID.intakeTemp => ('IAT', const NumRange(-20, 80), null),
      MetricID.maf => ('MAF', const NumRange(0, 300), null),
      MetricID.timing => ('Timing', const NumRange(-10, 50), 0.0),
      MetricID.stft1 => ('STFT', const NumRange(-25, 25), 0.0),
      MetricID.ltft1 => ('LTFT', const NumRange(-25, 25), 0.0),
      MetricID.oilTemp => ('Oil', const NumRange(40, 160), null),
      MetricID.boost => ('Boost', const NumRange(-1, 2), 0.0),
      MetricID.baro => ('Baro', const NumRange(80, 110), null),
    };
    return MetricInfo(
      key: key,
      label: label,
      name: spec.name,
      unit: spec.unit,
      decimals: spec.decimals,
      range: range,
      zero: zero,
      supportsCode: spec.pid.code,
    );
  }

  /// Shorter label for narrow places.
  String get compactLabel => switch (key) {
        StandardMetric() => label,
        CustomMetric(:final uuid) =>
          ConsultIIMetrics.extra(uuid)?.compactLabel ?? label,
      };

  double fraction(double value) {
    final span = range.max - range.min;
    final f = (value - range.min) / span;
    if (!(span > 0) || !f.isFinite) return 0;
    return f.clamp(0.0, 1.0).toDouble();
  }

  double? get zeroFraction {
    final z = zero;
    return z == null ? null : fraction(z);
  }

  String text(Reading reading) =>
      ReadingFormatter.string(reading, decimals: decimals);

  String spoken(Reading reading) {
    final t = text(reading);
    return t == ReadingFormatter.placeholder ? 'No data' : '$t $unit';
  }

  ThresholdRule? _rule(List<ThresholdRule> rules) {
    for (final r in rules) {
      if (r.metric == key) return r;
    }
    return null;
  }

  /// Warning and critical zones as fractions of the scale.
  List<ArcBand> bandsResolved(List<ThresholdRule> rules) {
    final r = _rule(rules);
    if (r == null) return const [];
    final warnAbove = r.warnAbove;
    final critAbove = r.critAbove;
    final warnBelow = r.warnBelow;
    final critBelow = r.critBelow;
    return [
      if (warnAbove != null)
        ArcBand(fraction(warnAbove), fraction(critAbove ?? range.max),
            HUDSeverity.warning),
      if (critAbove != null)
        ArcBand(fraction(critAbove), 1, HUDSeverity.critical),
      if (warnBelow != null)
        ArcBand(fraction(critBelow ?? range.min), fraction(warnBelow),
            HUDSeverity.warning),
      if (critBelow != null)
        ArcBand(0, fraction(critBelow), HUDSeverity.critical),
    ].where((b) => b.to > b.from).toList();
  }

  /// Limits strictly inside the scale. Critical marks come last so they draw on top.
  List<ScaleMark> thresholdMarks(List<ThresholdRule> rules) {
    final r = _rule(rules);
    if (r == null) return const [];
    return [
      for (final (double? v, HUDSeverity s) in [
        (r.warnBelow, HUDSeverity.warning),
        (r.warnAbove, HUDSeverity.warning),
        (r.critBelow, HUDSeverity.critical),
        (r.critAbove, HUDSeverity.critical),
      ])
        if (v != null && v > range.min && v < range.max)
          ScaleMark(fraction(v), s),
    ];
  }
}

extension AlertLevelSeverity on AlertLevel {
  HUDSeverity get hudSeverity => switch (this) {
        AlertLevel.none => HUDSeverity.normal,
        AlertLevel.warning => HUDSeverity.warning,
        AlertLevel.critical => HUDSeverity.critical,
      };
}

extension SnapshotLevel on VehicleSnapshot {
  /// The worst active alert for [key].
  AlertLevel level(MetricKey key) {
    var worst = AlertLevel.none;
    for (final a in alerts) {
      if (a.metric == key && a.level.index > worst.index) worst = a.level;
    }
    return worst;
  }
}
