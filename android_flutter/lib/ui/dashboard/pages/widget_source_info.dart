import '../../../core/elm/consult_ii_metrics.dart';
import '../../../core/interfaces.dart';
import '../../../core/pid/core_types.dart';
import '../../../core/vehicle/dashboard_page.dart';
import '../../../core/vehicle/off_road_heading.dart';
import '../../../core/vehicle/reading_formatter.dart';
import '../../../core/vehicle/widget_catalogue.dart';
import '../../kit/hud_icons.dart';
import '../../kit/hud_theme.dart';
import '../metric_info.dart';

/// Display data of a widget source. WidgetSourceInfo in the iPhone app; the core already has that name.
class SourceInfo {
  const SourceInfo({
    required this.source,
    required this.label,
    required this.name,
    required this.unit,
    required this.decimals,
    required this.symbol,
    this.range,
    this.zero,
    this.isApproximate = false,
    this.metric,
  });

  factory SourceInfo.of(WidgetSource source, AppSettings settings) =>
      switch (source) {
        MetricSource(:final key) => _metric(source, key, settings),
        FuelRateSource() => SourceInfo(
            source: source,
            label: 'Fuel now',
            name: 'Fuel flow right now',
            unit: 'L/h',
            decimals: 1,
            symbol: HUDIcons.fuelPump,
            range: const NumRange(0, 40),
            isApproximate: true,
          ),
        TripSource(:final value) => _trip(source, value),
        PhoneSource(:final value) => _phone(source, value),
        UnknownSource() => SourceInfo(
            source: source,
            label: 'Unknown',
            name: 'Unknown data',
            unit: '',
            decimals: 0,
            symbol: HUDIcons.questionCircle,
          ),
      };

  final WidgetSource source;

  /// Short, for the card.
  final String label;

  /// Full, for lists and the screen reader.
  final String name;
  final String unit;
  final int decimals;
  final HUDIcons symbol;

  /// Null = no known range, so no bar or gauge.
  final NumRange? range;

  /// Signed values fill from here.
  final double? zero;
  final bool isApproximate;

  /// Null for fuel rate, trip and phone values.
  final MetricInfo? metric;

  static SourceInfo _metric(
      WidgetSource source, MetricKey key, AppSettings settings) {
    final info = MetricInfo.info(key, settings);
    return SourceInfo(
      source: source,
      label: info.label,
      name: info.name,
      unit: info.unit,
      decimals: info.decimals,
      symbol: _symbol(key),
      range: info.range,
      zero: info.zero,
      isApproximate: key == ConsultIIMetrics.fuelEconomy.key ||
          key == ConsultIIMetrics.horsepower.key,
      metric: info,
    );
  }

  static SourceInfo _trip(WidgetSource source, TripValue value) =>
      switch (value) {
        TripValue.distance => SourceInfo(
            source: source,
            label: 'Trip distance',
            name: 'Trip distance',
            unit: 'km',
            decimals: 1,
            symbol: HUDIcons.roadLanes,
          ),
        TripValue.duration => SourceInfo(
            source: source,
            label: 'Trip time',
            name: 'Trip time',
            unit: 'h:min',
            decimals: 0,
            symbol: HUDIcons.clock,
          ),
        TripValue.fuelUsed => SourceInfo(
            source: source,
            label: 'Trip fuel',
            name: 'Trip fuel used',
            unit: 'L',
            decimals: 1,
            symbol: HUDIcons.fuelPump,
          ),
        TripValue.average => SourceInfo(
            source: source,
            label: 'Trip average',
            name: 'Trip average fuel use',
            unit: 'L/100 km',
            decimals: 1,
            symbol: HUDIcons.fuelPump,
          ),
      };

  static SourceInfo _phone(WidgetSource source, PhoneValue value) =>
      switch (value) {
        PhoneValue.speed => SourceInfo(
            source: source,
            label: 'GPS speed',
            name: 'GPS speed',
            unit: 'km/h',
            decimals: 0,
            symbol: HUDIcons.speedometer,
            range: const NumRange(0, 220),
          ),
        PhoneValue.altitude => SourceInfo(
            source: source,
            label: 'Altitude',
            name: 'Altitude',
            unit: 'm',
            decimals: 0,
            symbol: HUDIcons.mountain,
            isApproximate: true,
          ),
        PhoneValue.heading => SourceInfo(
            source: source,
            label: 'Heading',
            name: 'Compass heading',
            unit: '°',
            decimals: 0,
            symbol: HUDIcons.arrowsCirclepath,
          ),
        PhoneValue.roll => SourceInfo(
            source: source,
            label: 'Roll',
            name: 'Side tilt (roll)',
            unit: '°',
            decimals: 0,
            symbol: HUDIcons.rotateRight,
            range: const NumRange(-45, 45),
            zero: 0,
          ),
        PhoneValue.pitch => SourceInfo(
            source: source,
            label: 'Pitch',
            name: 'Nose tilt (pitch)',
            unit: '°',
            decimals: 0,
            symbol: HUDIcons.arrowsUpDown,
            range: const NumRange(-45, 45),
            zero: 0,
          ),
      };

  static HUDIcons _symbol(MetricKey key) => switch (key) {
        CustomMetric() => HUDIcons.waveform,
        StandardMetric(:final id) => switch (id) {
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

  /// Place of [value] in the range, 0 to 1.
  double? fraction(double value) {
    final range = this.range;
    if (range == null || !value.isFinite) return null;
    final span = range.max - range.min;
    if (span <= 0) return null;
    return ((value - range.min) / span).clamp(0.0, 1.0);
  }

  double? get zeroFraction {
    final zero = this.zero;
    return zero == null ? null : fraction(zero);
  }

  String number(double value) =>
      ReadingFormatter.number(value, decimals: decimals) ??
      ReadingFormatter.placeholder;

  String text(Reading reading) {
    final value = reading.value;
    if (reading.status != ReadingStatus.fresh ||
        value == null ||
        !value.isFinite) {
      return ReadingFormatter.placeholder;
    }
    return switch (source) {
      TripSource(value: TripValue.duration) => _hours(value),
      PhoneSource(value: PhoneValue.roll || PhoneValue.pitch) =>
        number(value.abs()),
      PhoneSource(value: PhoneValue.heading) =>
        '${OffRoadHeading.wholeDegrees(value)}',
      _ => ReadingFormatter.string(reading, decimals: decimals),
    };
  }

  static String _hours(double seconds) {
    final minutes = seconds > 0 ? seconds ~/ 60 : 0;
    return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}';
  }

  String unitText(Reading reading, {String? override}) {
    final value = reading.value;
    if (reading.status != ReadingStatus.fresh ||
        value == null ||
        !value.isFinite) {
      return override ?? unit;
    }
    final source = this.source;
    if (source is PhoneSource) {
      switch (source.value) {
        case PhoneValue.roll:
          if (value.abs() < 0.5) return unit;
          return value > 0 ? '° right' : '° left';
        case PhoneValue.pitch:
          if (value.abs() < 0.5) return unit;
          return value > 0 ? '° up' : '° down';
        case PhoneValue.heading:
          return '° ${OffRoadHeading.cardinal(value)}';
        case PhoneValue.speed:
        case PhoneValue.altitude:
          break;
      }
    }
    return override ?? unit;
  }
}

extension WidgetStyleText on WidgetStyle {
  String get title => switch (this) {
        WidgetStyle.number => 'Number',
        WidgetStyle.bar => 'Bar',
        WidgetStyle.gauge => 'Round gauge',
        WidgetStyle.graph => 'Graph',
      };

  HUDIcons get symbol => switch (this) {
        WidgetStyle.number => HUDIcons.function,
        WidgetStyle.bar => HUDIcons.chartBar,
        WidgetStyle.gauge => HUDIcons.gauge,
        WidgetStyle.graph => HUDIcons.chartLine,
      };
}

extension WidgetGroupText on WidgetGroup {
  String get title => switch (this) {
        WidgetGroup.driving => 'Driving',
        WidgetGroup.engine => 'Engine',
        WidgetGroup.fuel => 'Fuel',
        WidgetGroup.air => 'Air and boost',
        WidgetGroup.temperatures => 'Temperatures',
        WidgetGroup.electrical => 'Electrical',
        WidgetGroup.phone => 'Phone sensors',
        WidgetGroup.custom => 'Custom values',
      };
}

extension GraphSpanText on GraphSpan {
  String get title => '$minutes min';
}

/// One moment of one source, ready to draw.
class WidgetSample {
  const WidgetSample({
    required this.info,
    required this.reading,
    required this.unit,
    required this.severity,
    required this.availability,
  });

  factory WidgetSample.read(WidgetSource source, AppController app) {
    final info = SourceInfo.of(source, app.settings);
    final live = app.widgetReading(source);
    var severity = HUDSeverity.normal;
    final key = source.metricKey;
    if (live.reading.status == ReadingStatus.fresh && key != null) {
      severity = app.snapshot.level(key).hudSeverity;
    }
    return WidgetSample(
      info: info,
      reading: live.reading,
      unit: info.unitText(live.reading, override: live.unit),
      severity: severity,
      availability: app.availability(source),
    );
  }

  final SourceInfo info;
  final Reading reading;
  final String unit;
  final HUDSeverity severity;
  final SourceAvailability availability;

  String get text => info.text(reading);

  bool get isFresh =>
      reading.status == ReadingStatus.fresh &&
      text != ReadingFormatter.placeholder;

  bool get isUnavailable => availability == SourceAvailability.unavailable;

  /// Null unless fresh, so an old value is never drawn as live.
  double? get fraction {
    final value = reading.value;
    return isFresh && value != null ? info.fraction(value) : null;
  }

  String get spoken {
    if (isUnavailable) return 'Unavailable on this vehicle';
    if (!isFresh) return 'No data';
    final base = '$text $unit${info.isApproximate ? ', approximate' : ''}';
    return severity == HUDSeverity.normal ? base : '$base, ${severity.spoken}';
  }
}
