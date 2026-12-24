// `dashboard_page_test.dart`. Port of DashboardPageTests.swift (page, catalogue, settings).
import 'dart:convert';

import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:app/core/vehicle/dashboard_page.dart';
import 'package:app/core/vehicle/layout_repair.dart';
import 'package:app/core/vehicle/widget_catalogue.dart';
import 'package:flutter_test/flutter_test.dart';

const WidgetSource _coolant = MetricSource(StandardMetric(MetricID.coolant));
const WidgetSource _throttle = MetricSource(StandardMetric(MetricID.throttle));

Map<String, Object?> _object(AppSettings s) {
  final Object? json = jsonDecode(jsonEncode(AppSettingsCodec.toJson(s)));
  return json is Map<String, Object?> ? json : fail('not a JSON object');
}

AppSettings _decode(Map<String, Object?> o) => AppSettingsCodec.fromJson(jsonDecode(jsonEncode(o)));

DashboardPage _page(List<WidgetSource> sources) => DashboardPage(
      id: newUuid(),
      widgets: <DashboardWidget>[for (final WidgetSource s in sources) WidgetCatalogue.suggestedWidget(s)],
    );

List<WidgetSource> _sources(DashboardPage page) =>
    <WidgetSource>[for (final DashboardWidget w in page.widgets) w.source];

void main() {
  test('settingsSavedBeforePagesDecodeUnchanged', () {
    final AppSettings defaults = AppSettingsDefaults.defaults;
    final AppSettings s = defaults.copyWith(
      transport: const BluetoothTransport(),
      vehicleProtocol: VehicleProtocol.nissanConsultII,
      layout: defaults.layout.copyWith(
        strip: const <MetricKey>[StandardMetric(MetricID.voltage), StandardMetric(MetricID.maf)],
      ),
    );
    final AppSettings old = _decode(_object(s)..remove('extraPages'));
    expect(old, s);
    expect(old.extraPages, isEmpty);
  });

  test('roundTrip', () {
    final AppSettings s = AppSettingsDefaults.defaults.copyWith(
      extraPages: <DashboardPage>[
        _page(<WidgetSource>[
          _coolant,
          MetricSource(CustomMetric(newUuid())),
          const FuelRateSource(),
          const TripSource(TripValue.average),
          const PhoneSource(PhoneValue.pitch),
          const UnknownSource('future.value'),
        ]),
      ],
    );
    expect(_decode(_object(s)), s);
  });

  test('badWidgetsDoNotLoseThePageOrTheSettings', () {
    const WidgetSource rpm = MetricSource(StandardMetric(MetricID.rpm));
    final Map<String, Object?> o = _object(
      AppSettingsDefaults.defaults.copyWith(
        transport: const BluetoothTransport(),
        extraPages: <DashboardPage>[
          _page(const <WidgetSource>[rpm, FuelRateSource()]),
        ],
      ),
    );
    final Object? pages = o['extraPages'];
    if (pages is! List<Object?>) fail('no pages');
    final Object? page = pages.first;
    if (page is! Map<String, Object?>) fail('no page');
    final Object? widgets = page['widgets'];
    if (widgets is! List<Object?>) fail('no widgets');
    final Object? first = widgets.first;
    if (first is! Map<String, Object?>) fail('no widget');
    first['style'] = 'hologram';
    first['size'] = 'gigantic';
    widgets.insert(1, 42);

    final AppSettings back = _decode(o);
    expect(back.transport, const BluetoothTransport());
    expect(_sources(back.extraPages.first), const <WidgetSource>[rpm, FuelRateSource()]);

    o['extraPages'] = 'broken';
    expect(_decode(o).extraPages, isEmpty);
  });

  test('profileSwitchKeepsPage', () {
    final WidgetSource injection = MetricSource(ConsultIIMetrics.keyByID[0x1206] ?? fail('no key for 0x1206'));
    final AppSettings patrol = AppSettingsDefaults.defaults.copyWith(
      vehicleProtocol: VehicleProtocol.nissanConsultII,
      extraPages: <DashboardPage>[
        _page(<WidgetSource>[injection]),
      ],
    );
    final AppSettings e63 =
        patrol.copyWith(vehicleProtocol: VehicleProtocol.mercedesE63W213).reconcilingLayout(from: patrol);
    expect(e63.extraPages, patrol.extraPages);
    final AppSettings again =
        e63.copyWith(vehicleProtocol: VehicleProtocol.nissanConsultII).reconcilingLayout(from: e63);
    expect(again.extraPages, patrol.extraPages);

    SourceAvailability availability(VehicleProtocol profile) => WidgetCatalogue.availability(
          injection,
          profile: profile,
          isConnected: true,
          supported: const <MetricKey>{},
          refused: const <MetricKey>{},
          customPIDs: const <String>[],
        );
    expect(availability(VehicleProtocol.mercedesE63W213), SourceAvailability.unavailable);
    expect(availability(VehicleProtocol.nissanConsultII), SourceAvailability.available);
  });

  test('availabilityOnOBD', () {
    const MetricKey oil = StandardMetric(MetricID.oilTemp);
    SourceAvailability check({required bool connected, Set<MetricKey> supported = const <MetricKey>{}}) =>
        WidgetCatalogue.availability(
          const MetricSource(oil),
          profile: VehicleProtocol.standardOBD2,
          isConnected: connected,
          supported: supported,
          refused: const <MetricKey>{},
          customPIDs: const <String>[],
        );
    expect(check(connected: false), SourceAvailability.unknown);
    expect(check(connected: true), SourceAvailability.unavailable);
    expect(check(connected: true, supported: <MetricKey>{oil}), SourceAvailability.available);
  });

  test('suggestionsAndStyles', () {
    WidgetStyle style(WidgetSource s) => WidgetCatalogue.suggestion(s).style;
    expect(style(MetricSource(ConsultIIMetrics.fuelEconomy.key)), WidgetStyle.graph);
    expect(style(_coolant), WidgetStyle.gauge);
    expect(style(_throttle), WidgetStyle.bar);
    expect(style(const TripSource(TripValue.fuelUsed)), WidgetStyle.number);
    expect(
      WidgetCatalogue.allowedStyles(const PhoneSource(PhoneValue.heading), hasRange: true),
      <WidgetStyle>{WidgetStyle.number},
    );
    expect(
      WidgetCatalogue.allowedStyles(MetricSource(CustomMetric(newUuid())), hasRange: false),
      <WidgetStyle>{WidgetStyle.number, WidgetStyle.graph},
    );
    for (final VehicleProtocol profile in VehicleProtocol.values) {
      final List<WidgetSource> all =
          WidgetCatalogue.sources(profile: profile, customPIDs: const <String>[]);
      expect(all, isNotEmpty);
      expect(all.toSet(), hasLength(all.length));
      for (final WidgetSource source in all) {
        expect(WidgetSourceCodec.fromJson(source.id), source);
        expect(
          WidgetCatalogue.allowedStyles(source, hasRange: true),
          contains(style(source)),
          reason: source.id,
        );
      }
    }
  });

  test('searchAndStarterSet', () {
    const List<CatalogueEntry> all = <CatalogueEntry>[
      CatalogueEntry(source: _coolant, name: 'Coolant temp', label: 'COOLANT', unit: 'C'),
      CatalogueEntry(source: FuelRateSource(), name: 'Fuel rate', label: 'FUEL', unit: 'L/h'),
    ];
    expect(WidgetCatalogue.search(all, ''), hasLength(all.length));
    expect(WidgetCatalogue.search(all, 'COOLANT').single.source, _coolant);
    expect(WidgetCatalogue.search(all, 'zzzz'), isEmpty);
    final List<DashboardWidget> starter =
        WidgetCatalogue.starterSet(isAvailable: (WidgetSource source) => source != _throttle);
    expect(starter, hasLength(4));
    expect(starter.any((DashboardWidget w) => w.source == _throttle), isFalse);
  });
}
