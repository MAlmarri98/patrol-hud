// widget_catalogue.dart. Port of WidgetCatalogue.swift: every value a widget can show, with availability and
// style suggestions.

import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';

enum WidgetGroup { driving, engine, fuel, air, temperatures, electrical, phone, custom }

class CatalogueEntry extends Value {
  const CatalogueEntry({required this.source, required this.name, required this.label, required this.unit});

  final WidgetSource source;
  final String name;
  final String label;
  final String unit;

  @override
  List<Object?> get props => <Object?>[source, name, label, unit];
}

typedef WidgetSuggestion = ({WidgetStyle style, WidgetSize size, GraphSpan span});

abstract final class WidgetCatalogue {
  /// Every value the profile decodes, then fuel rate, trip and phone values.
  static List<WidgetSource> sources({required VehicleProtocol profile, required List<String> customPIDs}) {
    final List<MetricKey> vehicle = profile == VehicleProtocol.nissanConsultII
        ? ConsultIIMetrics.providedKeys
        : <MetricKey>[
            for (final MetricID id in MetricID.values)
              if (id != MetricID.baro) StandardMetric(id),
            for (final ConsultIIExtraMetric x in ConsultIIMetrics.derived) x.key,
            for (final String id in customPIDs) CustomMetric(id),
          ];
    return <WidgetSource>[
      for (final MetricKey key in vehicle) MetricSource(key),
      const FuelRateSource(),
      for (final TripValue v in TripValue.values) TripSource(v),
      for (final PhoneValue v in PhoneValue.values) PhoneSource(v),
    ];
  }

  static WidgetGroup group({required WidgetSource of}) => switch (of) {
        FuelRateSource() => WidgetGroup.fuel,
        TripSource(value: TripValue.distance || TripValue.duration) => WidgetGroup.driving,
        TripSource() => WidgetGroup.fuel,
        PhoneSource() => WidgetGroup.phone,
        UnknownSource() => WidgetGroup.custom,
        MetricSource(key: StandardMetric(:final MetricID id)) => switch (id) {
            MetricID.speed => WidgetGroup.driving,
            MetricID.rpm || MetricID.load || MetricID.throttle || MetricID.timing => WidgetGroup.engine,
            MetricID.stft1 || MetricID.ltft1 => WidgetGroup.fuel,
            MetricID.maf || MetricID.boost || MetricID.baro => WidgetGroup.air,
            MetricID.coolant || MetricID.oilTemp || MetricID.intakeTemp => WidgetGroup.temperatures,
            MetricID.voltage => WidgetGroup.electrical,
          },
        MetricSource(:final MetricKey key) => _customGroup(key),
      };

  static WidgetGroup _customGroup(MetricKey key) {
    if (key == ConsultIIMetrics.horsepower.key) return WidgetGroup.engine;
    if (ConsultIIMetrics.isEstimate(key)) return WidgetGroup.fuel;
    return switch (ConsultIIMetrics.consultID(key)) {
      0x1204 || 0x1221 || 0x1222 => WidgetGroup.air,
      0x1124 ||
      0x1126 ||
      0x1147 ||
      0x1148 ||
      0x1206 ||
      0x1207 ||
      0x1208 ||
      0x121B ||
      0x121C =>
        WidgetGroup.fuel,
      null => WidgetGroup.custom,
      _ => WidgetGroup.engine,
    };
  }

  /// [supported]: keys the connected OBD vehicle answers (ignored for Consult, where [refused] decides).
  static SourceAvailability availability(
    WidgetSource source, {
    required VehicleProtocol profile,
    required bool isConnected,
    required Set<MetricKey> supported,
    required Set<MetricKey> refused,
    required List<String> customPIDs,
  }) {
    switch (source) {
      case UnknownSource():
        return SourceAvailability.unavailable;
      case PhoneSource() || TripSource(value: TripValue.distance || TripValue.duration):
        return SourceAvailability.available;
      case MetricSource(:final MetricKey key):
        if (!sources(profile: profile, customPIDs: customPIDs).contains(source)) {
          return SourceAvailability.unavailable;
        }
        if (!isConnected) return SourceAvailability.unknown;
        if (ConsultIIMetrics.isEstimate(key)) {
          return _fuelAvailability(
            profile,
            supported,
            refused,
            needsAirflow: key == ConsultIIMetrics.horsepower.key,
          );
        }
        if (profile == VehicleProtocol.nissanConsultII) return _available(!refused.contains(key));
        return _available(key is CustomMetric || supported.contains(key));
      case FuelRateSource() || TripSource():
        if (!isConnected) return SourceAvailability.unknown;
        return _fuelAvailability(profile, supported, refused, needsAirflow: false);
    }
  }

  static SourceAvailability _available(bool yes) =>
      yes ? SourceAvailability.available : SourceAvailability.unavailable;

  /// HP and fuel come from the airflow; on the Patrol fuel can also come from the injection pulse.
  static SourceAvailability _fuelAvailability(
    VehicleProtocol profile,
    Set<MetricKey> supported,
    Set<MetricKey> refused, {
    required bool needsAirflow,
  }) {
    const MetricKey maf = StandardMetric(MetricID.maf);
    if (profile != VehicleProtocol.nissanConsultII) return _available(supported.contains(maf));
    if (!refused.contains(maf)) return SourceAvailability.available;
    final MetricKey? pulse = ConsultIIMetrics.key(0x1206);
    return _available(!needsAirflow && pulse != null && !refused.contains(pulse));
  }

  /// The style, size and graph window a new widget starts with. (Swift label `for` is a Dart keyword.)
  static WidgetSuggestion suggestion(WidgetSource source) {
    final WidgetStyle style = _suggestedStyle(source);
    return (
      style: style,
      size: style == WidgetStyle.graph ? WidgetSize.full : WidgetSize.half,
      span: GraphSpan.five,
    );
  }

  static WidgetStyle _suggestedStyle(WidgetSource source) => switch (source) {
        FuelRateSource() => WidgetStyle.graph,
        TripSource() || PhoneSource() || UnknownSource() => WidgetStyle.number,
        MetricSource(key: StandardMetric(:final MetricID id)) => switch (id) {
            MetricID.rpm || MetricID.coolant || MetricID.oilTemp || MetricID.boost => WidgetStyle.gauge,
            MetricID.speed || MetricID.baro => WidgetStyle.number,
            MetricID.throttle ||
            MetricID.load ||
            MetricID.voltage ||
            MetricID.stft1 ||
            MetricID.ltft1 ||
            MetricID.timing ||
            MetricID.intakeTemp ||
            MetricID.maf =>
              WidgetStyle.bar,
          },
        MetricSource(:final MetricKey key) => _customStyle(key),
      };

  static WidgetStyle _customStyle(MetricKey key) {
    if (key == ConsultIIMetrics.fuelEconomy.key || key == ConsultIIMetrics.instFuel.key) {
      return WidgetStyle.graph;
    }
    if (key == ConsultIIMetrics.horsepower.key || key == ConsultIIMetrics.fuelUsed.key) {
      return WidgetStyle.number;
    }
    // Fuel range and the Consult extras have a fixed range; user PIDs start as a number.
    return ConsultIIMetrics.isConsultKey(key) ? WidgetStyle.bar : WidgetStyle.number;
  }

  /// A new widget with the suggested style. Swift: `DashboardWidget(suggestedFor:)`.
  static DashboardWidget suggestedWidget(WidgetSource source) {
    final WidgetSuggestion s = suggestion(source);
    return DashboardWidget(id: newUuid(), source: source, style: s.style, size: s.size, span: s.span);
  }

  /// Bar and gauge need a range. Heading wraps at 360 and duration only counts up: number only.
  static Set<WidgetStyle> allowedStyles(WidgetSource source, {required bool hasRange}) => switch (source) {
        PhoneSource(value: PhoneValue.heading) ||
        TripSource(value: TripValue.duration) ||
        UnknownSource() =>
          <WidgetStyle>{WidgetStyle.number},
        _ => hasRange ? WidgetStyle.values.toSet() : <WidgetStyle>{WidgetStyle.number, WidgetStyle.graph},
      };

  /// Case and accent insensitive match on name, label or unit. Empty text returns everything.
  static List<CatalogueEntry> search(List<CatalogueEntry> entries, String text) {
    final String query = _fold(text.trim());
    if (query.isEmpty) return entries;
    return <CatalogueEntry>[
      for (final CatalogueEntry e in entries)
        if (_fold(e.name).contains(query) || _fold(e.label).contains(query) || _fold(e.unit).contains(query)) e,
    ];
  }

  /// Plain letter -> its accented lower case forms. Dart has no accent folding of its own.
  static const Map<String, String> _accents = <String, String>{
    'a': 'àáâãäåā',
    'c': 'çćč',
    'e': 'èéêëēėę',
    'i': 'ìíîïī',
    'n': 'ñń',
    'o': 'òóôõöō',
    's': 'śš',
    'u': 'ùúûüū',
    'y': 'ýÿ',
    'z': 'źżž',
  };

  static final Map<int, String> _plain = <int, String>{
    for (final MapEntry<String, String> e in _accents.entries)
      for (final int rune in e.value.runes) rune: e.key,
  };

  static String _fold(String s) {
    final StringBuffer out = StringBuffer();
    for (final int rune in s.toLowerCase().runes) {
      if (rune >= 0x300 && rune <= 0x36F) continue; // combining accents
      out.write(_plain[rune] ?? String.fromCharCode(rune));
    }
    return out.toString();
  }

  /// The first widgets of a new page, without the ones this vehicle cannot fill.
  static List<DashboardWidget> starterSet({required bool Function(WidgetSource source) isAvailable}) {
    final List<WidgetSource> sources = <WidgetSource>[
      const MetricSource(StandardMetric(MetricID.speed)),
      const MetricSource(StandardMetric(MetricID.coolant)),
      MetricSource(ConsultIIMetrics.fuelEconomy.key),
      const MetricSource(StandardMetric(MetricID.voltage)),
      const MetricSource(StandardMetric(MetricID.throttle)),
    ];
    return <DashboardWidget>[
      for (final WidgetSource source in sources)
        if (isAvailable(source)) suggestedWidget(source),
    ];
  }
}
