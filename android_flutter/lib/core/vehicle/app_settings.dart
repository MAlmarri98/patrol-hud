// Port of AppSettings.swift: derived values of the settings and the JSON codec
// for every type stored in them. A codec throws [FormatException] when a
// required field is missing or has the wrong type.
import '../interfaces.dart';
import '../pid/core_types.dart';
import 'alerts.dart';
import 'engine_profile.dart';

abstract final class AppSettingsDefaults {
  /// Fresh installs get the HP default layout directly (hpMigrationDone).
  static final AppSettings defaults = AppSettings(
    session: const SessionSettings(),
    alerts: AlertDefaults.settings,
    layout: GaugeLayout.standard,
    engine: EngineProfiles.petrol48,
    transport: const DemoTransport(Scenario.driving),
    hpMigrationDone: true,
  );

  /// Nearest valid speed limit tolerance (ties go to the lower one).
  static int clampedTolerance(int value) {
    int best = AppSettings.speedLimitToleranceOptions.first;
    for (final int option in AppSettings.speedLimitToleranceOptions) {
      if ((option - value).abs() < (best - value).abs()) best = option;
    }
    return best;
  }
}

extension VehicleProtocolInfo on VehicleProtocol {
  String get displayName => switch (this) {
        VehicleProtocol.standardOBD2 => 'Standard OBD-II',
        VehicleProtocol.nissanConsultII => 'Nissan Consult II',
        VehicleProtocol.mercedesE63W213 => 'Mercedes-AMG E63 (W213)',
      };

  /// Protocol tried first on connect, before automatic detection.
  OBDProtocol? get preferredELMProtocol => switch (this) {
        VehicleProtocol.mercedesE63W213 => OBDProtocol.can11x500,
        VehicleProtocol.standardOBD2 => null,
        VehicleProtocol.nissanConsultII => null,
      };
}

extension AppSettingsLogic on AppSettings {
  /// True when the main session is the read-only Consult II session.
  /// Demo always uses the simulated OBD-II session.
  bool get usesConsultSession =>
      transport is BluetoothTransport &&
      vehicleProtocol == VehicleProtocol.nissanConsultII;

  /// The protocol the active layout belongs to. Demo with Consult selected
  /// shows the standard layout.
  VehicleProtocol get layoutProtocol {
    if (usesConsultSession) return VehicleProtocol.nissanConsultII;
    return vehicleProtocol == VehicleProtocol.nissanConsultII
        ? VehicleProtocol.standardOBD2
        : vehicleProtocol;
  }

  /// The single gate for the main session. Demo always runs; a Bluetooth
  /// session never runs while a diagnostics screen owns the adapter.
  bool allowsNormalSession({required bool diagnosticsOwnsAdapter}) =>
      transport is DemoTransport || !diagnosticsOwnsAdapter;

  /// Target L/100 km over the manual fill-up and the recorded ones; null when
  /// nothing positive is entered.
  double? get fuelTargetLitersPer100 {
    final bool manual =
        _litersPer100(fuelCalibrationLiters, fuelCalibrationKm) != null;
    double liters = manual ? fuelCalibrationLiters : 0;
    double km = manual ? fuelCalibrationKm : 0;
    for (final FillUpSample s in fillUps) {
      if (!_isPlausible(s)) continue;
      liters += s.liters;
      km += s.km;
    }
    return _litersPer100(liters, km);
  }

  /// Current calibration factor (1.0 until enough km are accumulated).
  double get fuelCalibrationFactor {
    final double? target = fuelTargetLitersPer100;
    if (target == null ||
        fuelTotals.km < _minCalibrationKm ||
        fuelTotals.rawLiters <= 0) {
      return 1;
    }
    final double rawAverage = fuelTotals.rawLiters / fuelTotals.km * 100;
    final double factor = target / rawAverage;
    return factor < 0.2 ? 0.2 : (factor > 5 ? 5 : factor);
  }
}

// Same rules as FuelEconomy.swift and FuelTank.swift; kept private so this file
// does not depend on the fuel files.
const double _minCalibrationKm = 20;

double? _litersPer100(double liters, double km) =>
    liters.isFinite && km.isFinite && liters > 0 && km > 0
        ? liters / km * 100
        : null;

bool _isPlausible(FillUpSample s) {
  final double? average = _litersPer100(s.liters, s.km);
  return average != null && average >= 5 && average <= 50;
}

// ---------------------------------------------------------------------------
// Reading helpers
// ---------------------------------------------------------------------------

Never _bad(String what) => throw FormatException('Settings: bad $what');

Map<Object?, Object?> _map(Object? json, String what) =>
    json is Map ? json : _bad(what);

List<Object?> _list(Object? json, String what) =>
    json is List ? json : _bad(what);

String _string(Object? json, String what) => json is String ? json : _bad(what);

String? _stringOrNull(Object? json, String what) =>
    json == null ? null : _string(json, what);

bool _bool(Object? json, String what) => json is bool ? json : _bad(what);

double _double(Object? json, String what) =>
    json is num ? json.toDouble() : _bad(what);

double? _doubleOrNull(Object? json, String what) =>
    json == null ? null : _double(json, what);

int _int(Object? json, String what) {
  if (json is int) return json;
  if (json is double && json.isFinite && json == json.truncateToDouble()) {
    return json.toInt();
  }
  _bad(what);
}

T? _enumOrNull<T extends Enum>(List<T> values, Object? json) {
  for (final T v in values) {
    if (v.name == json) return v;
  }
  return null;
}

T _enum<T extends Enum>(List<T> values, Object? json, String what) =>
    _enumOrNull(values, json) ?? _bad(what);

MetricKey _metric(Object? json, String what) =>
    metricKeyFromJson(json) ?? _bad(what);

String _dateToJson(DateTime date) => date.toUtc().toIso8601String();

DateTime _date(Object? json, String what) {
  final DateTime? date = DateTime.tryParse(_string(json, what));
  return date == null ? _bad(what) : date.toUtc();
}

/// Reads one element, or null when it cannot be read.
T? _lossy<T extends Object>(T Function() read) {
  try {
    return read();
  } on FormatException {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Codecs
// ---------------------------------------------------------------------------

abstract final class GaugeLayoutCodec {
  static Map<String, Object?> toJson(GaugeLayout v) => <String, Object?>{
        'left': metricKeyToJson(v.left),
        'right': metricKeyToJson(v.right),
        'strip': v.strip.map(metricKeyToJson).toList(),
      };

  static GaugeLayout fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'layout');
    return GaugeLayout(
      left: _metric(m['left'], 'layout.left'),
      right: _metric(m['right'], 'layout.right'),
      strip: <MetricKey>[
        for (final Object? k in _list(m['strip'], 'layout.strip'))
          _metric(k, 'layout.strip'),
      ],
    );
  }
}

abstract final class ThresholdRuleCodec {
  static Map<String, Object?> toJson(ThresholdRule v) => <String, Object?>{
        'id': v.id,
        'metric': metricKeyToJson(v.metric),
        'warnAbove': v.warnAbove,
        'critAbove': v.critAbove,
        'warnBelow': v.warnBelow,
        'critBelow': v.critBelow,
        'requiresEngineRunning': v.requiresEngineRunning,
        'hysteresis': v.hysteresis,
        'isGenericDefault': v.isGenericDefault,
      };

  static ThresholdRule fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'rule');
    return ThresholdRule(
      id: _string(m['id'], 'rule.id'),
      metric: _metric(m['metric'], 'rule.metric'),
      warnAbove: _doubleOrNull(m['warnAbove'], 'rule.warnAbove'),
      critAbove: _doubleOrNull(m['critAbove'], 'rule.critAbove'),
      warnBelow: _doubleOrNull(m['warnBelow'], 'rule.warnBelow'),
      critBelow: _doubleOrNull(m['critBelow'], 'rule.critBelow'),
      requiresEngineRunning:
          _bool(m['requiresEngineRunning'], 'rule.requiresEngineRunning'),
      hysteresis: _double(m['hysteresis'], 'rule.hysteresis'),
      isGenericDefault: _bool(m['isGenericDefault'], 'rule.isGenericDefault'),
    );
  }
}

abstract final class AlertSettingsCodec {
  /// `renotifyAfter` is stored in seconds.
  static Map<String, Object?> toJson(AlertSettings v) => <String, Object?>{
        'rules': v.rules.map(ThresholdRuleCodec.toJson).toList(),
        'consecutiveSamples': v.consecutiveSamples,
        'renotifyAfter': v.renotifyAfter.timeInterval,
      };

  static AlertSettings fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'alerts');
    final double renotify = _double(m['renotifyAfter'], 'alerts.renotifyAfter');
    return AlertSettings(
      rules: <ThresholdRule>[
        for (final Object? r in _list(m['rules'], 'alerts.rules'))
          ThresholdRuleCodec.fromJson(r),
      ],
      consecutiveSamples:
          _int(m['consecutiveSamples'], 'alerts.consecutiveSamples'),
      renotifyAfter: durationFromSeconds(renotify),
    );
  }
}

abstract final class EngineProfileCodec {
  static Map<String, Object?> toJson(EngineProfile v) => <String, Object?>{
        'name': v.name,
        'gaugeMaxRPM': v.gaugeMaxRPM,
        'redlineRPM': v.redlineRPM,
        'idleMaxRPM': v.idleMaxRPM,
        'highMinRPM': v.highMinRPM,
      };

  static EngineProfile fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'engine');
    return EngineProfile(
      name: _string(m['name'], 'engine.name'),
      gaugeMaxRPM: _double(m['gaugeMaxRPM'], 'engine.gaugeMaxRPM'),
      redlineRPM: _double(m['redlineRPM'], 'engine.redlineRPM'),
      idleMaxRPM: _double(m['idleMaxRPM'], 'engine.idleMaxRPM'),
      highMinRPM: _double(m['highMinRPM'], 'engine.highMinRPM'),
    );
  }
}

abstract final class TransportChoiceCodec {
  static Map<String, Object?> toJson(TransportChoice v) => switch (v) {
        DemoTransport(:final Scenario scenario) => <String, Object?>{
            'demo': scenario.name,
          },
        BluetoothTransport() => <String, Object?>{
            'bluetooth': <String, Object?>{},
          },
      };

  static TransportChoice fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'transport');
    if (m.containsKey('bluetooth')) return const BluetoothTransport();
    return DemoTransport(_enum(Scenario.values, m['demo'], 'transport.demo'));
  }
}

abstract final class AdapterRecordCodec {
  static Map<String, Object?> toJson(AdapterRecord v) => <String, Object?>{
        'id': v.id,
        'name': v.name,
        'kind': v.kind.name,
        'serviceUUID': v.serviceUUID,
        'writeUUID': v.writeUUID,
        'notifyUUID': v.notifyUUID,
      };

  static AdapterRecord fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'adapter');
    return AdapterRecord(
      id: _string(m['id'], 'adapter.id'),
      name: _string(m['name'], 'adapter.name'),
      kind: _enum(AdapterKind.values, m['kind'], 'adapter.kind'),
      serviceUUID: _stringOrNull(m['serviceUUID'], 'adapter.serviceUUID'),
      writeUUID: _stringOrNull(m['writeUUID'], 'adapter.writeUUID'),
      notifyUUID: _stringOrNull(m['notifyUUID'], 'adapter.notifyUUID'),
    );
  }
}

abstract final class CustomPIDCodec {
  static Map<String, Object?> toJson(CustomPID v) => <String, Object?>{
        'id': v.id,
        'name': v.name,
        'unit': v.unit,
        'header': v.header,
        'command': v.command,
        'dataOffset': v.dataOffset,
        'formula': v.formula,
        'range': <double>[v.range.min, v.range.max],
        'pollClass': v.pollClass.name,
        'enabled': v.enabled,
      };

  static CustomPID fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'customPID');
    final List<Object?> range = _list(m['range'], 'customPID.range');
    if (range.length != 2) _bad('customPID.range');
    return CustomPID(
      id: _string(m['id'], 'customPID.id'),
      name: _string(m['name'], 'customPID.name'),
      unit: _string(m['unit'], 'customPID.unit'),
      header: _stringOrNull(m['header'], 'customPID.header'),
      command: _string(m['command'], 'customPID.command'),
      dataOffset: _int(m['dataOffset'], 'customPID.dataOffset'),
      formula: _string(m['formula'], 'customPID.formula'),
      range: NumRange(
        _double(range[0], 'customPID.range'),
        _double(range[1], 'customPID.range'),
      ),
      pollClass: _enum(PollClass.values, m['pollClass'], 'customPID.pollClass'),
      enabled: _bool(m['enabled'], 'customPID.enabled'),
    );
  }
}

abstract final class SessionSettingsCodec {
  /// `preferredProtocol` comes from the vehicle profile and is never saved.
  static Map<String, Object?> toJson(SessionSettings v) => <String, Object?>{
        'rememberedProtocol': v.rememberedProtocol?.name,
        'customPIDs': v.customPIDs.map(CustomPIDCodec.toJson).toList(),
        'disabledMetrics': v.disabledMetrics.map(metricKeyToJson).toList(),
      };

  /// An unknown remembered protocol is forgotten: the next connect detects it.
  static SessionSettings fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'session');
    return SessionSettings(
      rememberedProtocol:
          _enumOrNull(OBDProtocol.values, m['rememberedProtocol']),
      customPIDs: <CustomPID>[
        for (final Object? p in _list(m['customPIDs'], 'session.customPIDs'))
          CustomPIDCodec.fromJson(p),
      ],
      disabledMetrics: <MetricKey>{
        for (final Object? k
            in _list(m['disabledMetrics'], 'session.disabledMetrics'))
          _metric(k, 'session.disabledMetrics'),
      },
    );
  }
}

abstract final class FuelTotalsCodec {
  static Map<String, Object?> toJson(FuelTotals v) => <String, Object?>{
        'rawLiters': v.rawLiters,
        'km': v.km,
        'injectorMs': v.injectorMs,
        'injectorKm': v.injectorKm,
        'seedLiters': v.seedLiters,
        'seedMs': v.seedMs,
      };

  static FuelTotals fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'fuelTotals');
    double read(String key) => _doubleOrNull(m[key], 'fuelTotals.$key') ?? 0;
    return FuelTotals(
      rawLiters: read('rawLiters'),
      km: read('km'),
      injectorMs: read('injectorMs'),
      injectorKm: read('injectorKm'),
      seedLiters: read('seedLiters'),
      seedMs: read('seedMs'),
    );
  }
}

abstract final class RefuelRecordCodec {
  static Map<String, Object?> toJson(RefuelRecord v) => <String, Object?>{
        'id': v.id,
        'date': _dateToJson(v.date),
        'liters': v.liters,
        'isFull': v.isFull,
        'odometerKm': v.odometerKm,
        'appKm': v.appKm,
      };

  static RefuelRecord fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'refuel');
    return RefuelRecord(
      id: _string(m['id'], 'refuel.id'),
      date: _date(m['date'], 'refuel.date'),
      liters: _double(m['liters'], 'refuel.liters'),
      isFull: _bool(m['isFull'], 'refuel.isFull'),
      odometerKm: _doubleOrNull(m['odometerKm'], 'refuel.odometerKm'),
      appKm: _double(m['appKm'], 'refuel.appKm'),
    );
  }
}

abstract final class FillUpSampleCodec {
  static Map<String, Object?> toJson(FillUpSample v) => <String, Object?>{
        'id': v.id,
        'date': _dateToJson(v.date),
        'liters': v.liters,
        'km': v.km,
      };

  static FillUpSample fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'fillUp');
    return FillUpSample(
      id: _string(m['id'], 'fillUp.id'),
      date: _date(m['date'], 'fillUp.date'),
      liters: _double(m['liters'], 'fillUp.liters'),
      km: _double(m['km'], 'fillUp.km'),
    );
  }
}

abstract final class FuelTankCodec {
  static Map<String, Object?> toJson(FuelTank v) {
    final RefuelRecord? lastRefuel = v.lastRefuel;
    final RefuelRecord? lastFull = v.lastFull;
    return <String, Object?>{
      'km': v.km,
      'litersAtRefuel': v.litersAtRefuel,
      'usedSinceRefuel': v.usedSinceRefuel,
      'lastRefuel':
          lastRefuel == null ? null : RefuelRecordCodec.toJson(lastRefuel),
      'lastFull': lastFull == null ? null : RefuelRecordCodec.toJson(lastFull),
      'partialLitersSinceFull': v.partialLitersSinceFull,
    };
  }

  static FuelTank fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'fuelTank');
    final Object? lastRefuel = m['lastRefuel'];
    final Object? lastFull = m['lastFull'];
    return FuelTank(
      km: _double(m['km'], 'fuelTank.km'),
      litersAtRefuel:
          _doubleOrNull(m['litersAtRefuel'], 'fuelTank.litersAtRefuel'),
      usedSinceRefuel: _double(m['usedSinceRefuel'], 'fuelTank.used'),
      lastRefuel:
          lastRefuel == null ? null : RefuelRecordCodec.fromJson(lastRefuel),
      lastFull: lastFull == null ? null : RefuelRecordCodec.fromJson(lastFull),
      partialLitersSinceFull:
          _double(m['partialLitersSinceFull'], 'fuelTank.partial'),
    );
  }
}

abstract final class WidgetSourceCodec {
  static String toJson(WidgetSource v) => switch (v) {
        MetricSource(key: StandardMetric(:final MetricID id)) =>
          'std.${id.name}',
        MetricSource(key: CustomMetric(:final String uuid)) => 'custom.$uuid',
        FuelRateSource() => 'car.fuelRate',
        TripSource(:final TripValue value) => 'trip.${value.name}',
        PhoneSource(:final PhoneValue value) => 'phone.${value.name}',
        UnknownSource(:final String raw) => raw,
      };

  /// Never fails for a string: an unreadable id is kept as [UnknownSource].
  static WidgetSource fromJson(Object? json) {
    final String raw = _string(json, 'widget.source');
    final int dot = raw.indexOf('.');
    if (dot <= 0 || dot == raw.length - 1) return UnknownSource(raw);
    final String name = raw.substring(dot + 1);
    switch (raw.substring(0, dot)) {
      case 'std':
        final MetricID? id = _enumOrNull(MetricID.values, name);
        if (id != null) return MetricSource(StandardMetric(id));
      case 'custom':
        if (_uuidPattern.hasMatch(name)) return MetricSource(CustomMetric(name.toUpperCase()));
      case 'car':
        if (name == 'fuelRate') return const FuelRateSource();
      case 'trip':
        final TripValue? value = _enumOrNull(TripValue.values, name);
        if (value != null) return TripSource(value);
      case 'phone':
        final PhoneValue? value = _enumOrNull(PhoneValue.values, name);
        if (value != null) return PhoneSource(value);
    }
    return UnknownSource(raw);
  }

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$',
  );
}

abstract final class DashboardWidgetCodec {
  static Map<String, Object?> toJson(DashboardWidget v) => <String, Object?>{
        'id': v.id,
        'source': WidgetSourceCodec.toJson(v.source),
        'style': v.style.name,
        'size': v.size.name,
        'span': v.span.minutes,
      };

  static DashboardWidget fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'widget');
    GraphSpan span = GraphSpan.five;
    for (final GraphSpan s in GraphSpan.values) {
      if (s.minutes == m['span']) span = s;
    }
    return DashboardWidget(
      id: _string(m['id'], 'widget.id'),
      source: WidgetSourceCodec.fromJson(m['source']),
      style: _enumOrNull(WidgetStyle.values, m['style']) ?? WidgetStyle.number,
      size: _enumOrNull(WidgetSize.values, m['size']) ?? WidgetSize.half,
      span: span,
    );
  }
}

abstract final class DashboardPageCodec {
  static Map<String, Object?> toJson(DashboardPage v) => <String, Object?>{
        'id': v.id,
        'widgets': v.widgets.map(DashboardWidgetCodec.toJson).toList(),
      };

  /// An unreadable widget is skipped; the page survives.
  static DashboardPage fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'page');
    final List<DashboardWidget> widgets = <DashboardWidget>[];
    for (final Object? w in _list(m['widgets'], 'page.widgets')) {
      final DashboardWidget? widget =
          _lossy(() => DashboardWidgetCodec.fromJson(w));
      if (widget != null) widgets.add(widget);
    }
    return DashboardPage(id: _string(m['id'], 'page.id'), widgets: widgets);
  }
}

abstract final class DashboardOrientationCodec {
  static Map<String, Object?> toJson(DashboardOrientation v) =>
      <String, Object?>{
        'mode': v.mode.name,
        'side': v.side.name,
        'sideFixed': v.sideFixed,
      };

  /// Never fails: each unreadable field falls back on its own.
  static DashboardOrientation fromJson(Object? json) {
    if (json is! Map) return const DashboardOrientation();
    final Object? fixed = json['sideFixed'];
    return DashboardOrientation(
      mode: _enumOrNull(DashboardOrientationMode.values, json['mode']) ??
          DashboardOrientationMode.automatic,
      side: _enumOrNull(ScreenSide.values, json['side']) ?? ScreenSide.right,
      sideFixed: fixed is bool && fixed,
    );
  }
}

abstract final class AppSettingsCodec {
  static Map<String, Object?> toJson(AppSettings v) {
    final AdapterRecord? adapter = v.adapter;
    return <String, Object?>{
      'session': SessionSettingsCodec.toJson(v.session),
      'alerts': AlertSettingsCodec.toJson(v.alerts),
      'layout': GaugeLayoutCodec.toJson(v.layout),
      'engine': EngineProfileCodec.toJson(v.engine),
      'transport': TransportChoiceCodec.toJson(v.transport),
      if (adapter != null) 'adapter': AdapterRecordCodec.toJson(adapter),
      'keepAwake': v.keepAwake,
      'nightMode': v.nightMode.name,
      'vehicleProtocol': v.vehicleProtocol.name,
      'protocolLayouts': <String, Object?>{
        for (final MapEntry<VehicleProtocol, GaugeLayout> e
            in v.protocolLayouts.entries)
          e.key.name: GaugeLayoutCodec.toJson(e.value),
      },
      'speedLimitWarningEnabled': v.speedLimitWarningEnabled,
      'speedLimitToleranceKmh': v.speedLimitToleranceKmh,
      'fuelCalibrationLiters': v.fuelCalibrationLiters,
      'fuelCalibrationKm': v.fuelCalibrationKm,
      'fuelTotals': FuelTotalsCodec.toJson(v.fuelTotals),
      'hpMigrationDone': v.hpMigrationDone,
      'fuelTankCapacityLiters': v.fuelTankCapacityLiters,
      'fuelTank': FuelTankCodec.toJson(v.fuelTank),
      'fillUps': v.fillUps.map(FillUpSampleCodec.toJson).toList(),
      'extraPages': v.extraPages.map(DashboardPageCodec.toJson).toList(),
      'dashboardOrientation':
          DashboardOrientationCodec.toJson(v.dashboardOrientation),
    };
  }

  /// Throws [FormatException] when a required field cannot be read.
  static AppSettings fromJson(Object? json) {
    final Map<Object?, Object?> m = _map(json, 'file');
    final Object? adapter = m['adapter'];
    final Object? stored = m['protocolLayouts'];
    final Object? legacy = m['otherModeLayout'];
    final Object? totals = m['fuelTotals'];
    final Object? tank = m['fuelTank'];
    final Object? fillUps = m['fillUps'];

    final Map<VehicleProtocol, GaugeLayout> layouts =
        <VehicleProtocol, GaugeLayout>{};
    if (stored != null) {
      _map(stored, 'protocolLayouts').forEach((Object? name, Object? value) {
        final GaugeLayout layout = GaugeLayoutCodec.fromJson(value);
        final VehicleProtocol? protocol =
            _enumOrNull(VehicleProtocol.values, name);
        if (protocol != null) layouts[protocol] = layout;
      });
    }

    final AppSettings settings = AppSettings(
      session: SessionSettingsCodec.fromJson(m['session']),
      alerts: AlertSettingsCodec.fromJson(m['alerts']),
      layout: GaugeLayoutCodec.fromJson(m['layout']),
      engine: EngineProfileCodec.fromJson(m['engine']),
      transport: TransportChoiceCodec.fromJson(m['transport']),
      adapter: adapter == null ? null : AdapterRecordCodec.fromJson(adapter),
      keepAwake: _bool(m['keepAwake'], 'keepAwake'),
      nightMode: _enum(NightMode.values, m['nightMode'], 'nightMode'),
      vehicleProtocol:
          _enumOrNull(VehicleProtocol.values, m['vehicleProtocol']) ??
              VehicleProtocol.standardOBD2,
      protocolLayouts: layouts,
      speedLimitWarningEnabled:
          _bool(m['speedLimitWarningEnabled'] ?? true, 'speedLimitWarning'),
      speedLimitToleranceKmh: AppSettingsDefaults.clampedTolerance(
        _int(m['speedLimitToleranceKmh'] ?? 5, 'speedLimitTolerance'),
      ),
      fuelCalibrationLiters:
          _double(m['fuelCalibrationLiters'] ?? 125, 'fuelCalibrationLiters'),
      fuelCalibrationKm:
          _double(m['fuelCalibrationKm'] ?? 620, 'fuelCalibrationKm'),
      fuelTotals: totals == null
          ? const FuelTotals()
          : FuelTotalsCodec.fromJson(totals),
      hpMigrationDone: _bool(m['hpMigrationDone'] ?? false, 'hpMigrationDone'),
      fuelTankCapacityLiters:
          _double(m['fuelTankCapacityLiters'] ?? 125, 'fuelTankCapacity'),
      fuelTank: tank == null ? const FuelTank() : FuelTankCodec.fromJson(tank),
      fillUps: <FillUpSample>[
        if (fillUps != null)
          for (final Object? f in _list(fillUps, 'fillUps'))
            FillUpSampleCodec.fromJson(f),
      ],
      extraPages: _pages(m['extraPages']),
      dashboardOrientation:
          DashboardOrientationCodec.fromJson(m['dashboardOrientation']),
    );

    // Older files kept one "other mode" layout: file it under the opposite
    // protocol.
    if (stored != null || legacy == null) return settings;
    final VehicleProtocol other =
        settings.layoutProtocol == VehicleProtocol.nissanConsultII
            ? VehicleProtocol.standardOBD2
            : VehicleProtocol.nissanConsultII;
    return settings.copyWith(
      protocolLayouts: <VehicleProtocol, GaugeLayout>{
        other: GaugeLayoutCodec.fromJson(legacy),
      },
    );
  }

  /// An unreadable page is dropped; it must never cost the other settings.
  static List<DashboardPage> _pages(Object? json) {
    final List<DashboardPage> pages = <DashboardPage>[];
    if (json is! List) return pages;
    for (final Object? p in json) {
      final DashboardPage? page = _lossy(() => DashboardPageCodec.fromJson(p));
      if (page != null) pages.add(page);
    }
    return pages;
  }
}
