// Port of SettingsTests.swift.
import 'dart:convert';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:app/core/vehicle/engine_profile.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

final AppSettings defaults = AppSettingsDefaults.defaults;

/// A fresh, editable JSON object of [s].
Map<String, Object?> jsonOf(AppSettings s) {
  final Object? json = jsonDecode(jsonEncode(AppSettingsCodec.toJson(s)));
  if (json is Map<String, Object?>) return json;
  throw StateError('not a JSON object');
}

AppSettings roundTrip(AppSettings s) => AppSettingsCodec.fromJson(jsonOf(s));

void main() {
  test('defaultsAreSensible', () {
    expect(defaults.transport, const DemoTransport(Scenario.driving));
    expect(defaults.engine, EngineProfiles.petrol48);
    expect(defaults.adapter, isNull);
    expect(defaults.keepAwake, isTrue);
    expect(defaults.nightMode, NightMode.auto);
  });

  test('defaultsRoundTrip', () {
    expect(roundTrip(defaults), defaults);
  });

  test('fullyPopulatedSettingsRoundTrip', () {
    final ThresholdRule first = defaults.alerts.rules.first;
    final AppSettings s = defaults.copyWith(
      transport: const BluetoothTransport(),
      adapter: AdapterRecord(
        id: newUuid(),
        name: 'IOS-Vlink',
        kind: AdapterKind.ble,
        serviceUUID: 'FFF0',
        writeUUID: 'FFF2',
        notifyUUID: 'FFF1',
      ),
      nightMode: NightMode.on,
      keepAwake: false,
      engine: EngineProfiles.diesel30,
      alerts: AlertSettings(
        rules: <ThresholdRule>[
          ThresholdRule(
            id: first.id,
            metric: first.metric,
            warnAbove: 99,
            critAbove: first.critAbove,
            warnBelow: first.warnBelow,
            critBelow: first.critBelow,
            requiresEngineRunning: first.requiresEngineRunning,
            hysteresis: first.hysteresis,
          ),
          ...defaults.alerts.rules.skip(1),
        ],
      ),
      layout: defaults.layout.copyWith(
        strip: <MetricKey>[
          const StandardMetric(MetricID.load),
          CustomMetric(newUuid()),
        ],
      ),
    );
    expect(roundTrip(s), s);
  });

  test('transportChoicesRoundTrip', () {
    final List<TransportChoice> choices = <TransportChoice>[
      for (final Scenario s in Scenario.values) DemoTransport(s),
      const BluetoothTransport(),
    ];
    for (final TransportChoice choice in choices) {
      final Object? json =
          jsonDecode(jsonEncode(TransportChoiceCodec.toJson(choice)));
      expect(TransportChoiceCodec.fromJson(json), choice);
    }
  });

  test('adapterRecordWithoutDiscoveredUUIDs', () {
    final AdapterRecord record =
        AdapterRecord(id: newUuid(), name: 'OBDII', kind: AdapterKind.ble);
    final Object? json =
        jsonDecode(jsonEncode(AdapterRecordCodec.toJson(record)));
    expect(AdapterRecordCodec.fromJson(json), record);
  });

  test('defaultLayout', () {
    final GaugeLayout layout = defaults.layout;
    expect(layout.left, coolantKey);
    expect(layout.right, voltageKey);
    expect(layout.strip, hasLength(6));
    expect(layout.strip.toSet(), hasLength(6));
    expect(layout.strip, isNot(contains(rpmKey)));
    expect(layout.strip, isNot(contains(speedKey)));
  });

  test('vehicleProtocolDefaultsAndRoundTrip', () {
    expect(defaults.vehicleProtocol, VehicleProtocol.standardOBD2);
    final AppSettings s =
        defaults.copyWith(vehicleProtocol: VehicleProtocol.nissanConsultII);
    expect(roundTrip(s).vehicleProtocol, VehicleProtocol.nissanConsultII);
  });

  test('olderSettingsFileWithoutVehicleProtocolDecodes', () {
    final Map<String, Object?> json =
        jsonOf(defaults.copyWith(transport: const BluetoothTransport()))
          ..remove('vehicleProtocol');
    final AppSettings s = AppSettingsCodec.fromJson(json);
    expect(s.vehicleProtocol, VehicleProtocol.standardOBD2);
    expect(s.transport, const BluetoothTransport());
  });

  test('normalSessionGate', () {
    final AppSettings bluetooth =
        defaults.copyWith(transport: const BluetoothTransport());
    expect(bluetooth.allowsNormalSession(diagnosticsOwnsAdapter: false), isTrue);
    expect(bluetooth.allowsNormalSession(diagnosticsOwnsAdapter: true), isFalse);
    expect(bluetooth.usesConsultSession, isFalse);
    final AppSettings consult =
        bluetooth.copyWith(vehicleProtocol: VehicleProtocol.nissanConsultII);
    expect(consult.allowsNormalSession(diagnosticsOwnsAdapter: false), isTrue);
    expect(consult.allowsNormalSession(diagnosticsOwnsAdapter: true), isFalse);
    expect(consult.usesConsultSession, isTrue);
    final AppSettings demo =
        defaults.copyWith(vehicleProtocol: VehicleProtocol.nissanConsultII);
    expect(demo.allowsNormalSession(diagnosticsOwnsAdapter: false), isTrue);
    expect(demo.allowsNormalSession(diagnosticsOwnsAdapter: true), isTrue);
    expect(demo.usesConsultSession, isFalse);
  });

  test('nightModeRawValues', () {
    expect(NightMode.auto.name, 'auto');
    final AppSettings s = defaults.copyWith(nightMode: NightMode.off);
    expect(jsonOf(s)['nightMode'], 'off');
    expect(roundTrip(s).nightMode, NightMode.off);
  });

  test('engineProfilePresets', () {
    for (final EngineProfile p in EngineProfiles.presets) {
      final Object? json = jsonDecode(jsonEncode(EngineProfileCodec.toJson(p)));
      expect(EngineProfileCodec.fromJson(json), p);
      expect(p.idleMaxRPM, lessThan(p.highMinRPM));
      expect(p.highMinRPM, lessThan(p.redlineRPM));
      expect(p.redlineRPM, lessThan(p.gaugeMaxRPM));
      expect(p.name, contains('approx'));
    }
  });

  test('vehicleProtocolOptionsRoundTrip', () {
    for (final VehicleProtocol p in VehicleProtocol.values) {
      final AppSettings s = defaults.copyWith(vehicleProtocol: p);
      expect(roundTrip(s).vehicleProtocol, p);
    }
    expect(
      VehicleProtocol.mercedesE63W213.displayName,
      'Mercedes-AMG E63 (W213)',
    );
    expect(
      VehicleProtocol.mercedesE63W213.preferredELMProtocol,
      OBDProtocol.can11x500,
    );
    expect(VehicleProtocol.standardOBD2.preferredELMProtocol, isNull);
  });

  group('dashboard orientation', () {
    final AppSettings saved = defaults.copyWith(
      transport: const BluetoothTransport(),
      vehicleProtocol: VehicleProtocol.mercedesE63W213,
      nightMode: NightMode.on,
      keepAwake: false,
      speedLimitToleranceKmh: 15,
      fuelCalibrationKm: 512,
      layout: defaults.layout.copyWith(
        strip: const <MetricKey>[StandardMetric(MetricID.load)],
      ),
      dashboardOrientation: const DashboardOrientation(
        mode: DashboardOrientationMode.sideways,
        side: ScreenSide.left,
        sideFixed: true,
      ),
    );

    /// Decodes [json]; every other setting must be intact.
    DashboardOrientation decodeKeepingOthers(Map<String, Object?> json) {
      final AppSettings s = AppSettingsCodec.fromJson(json);
      expect(
        s.copyWith(dashboardOrientation: saved.dashboardOrientation),
        saved,
      );
      return s.dashboardOrientation;
    }

    test('olderSettingsFileDecodesToAutomaticOrientation', () {
      final Map<String, Object?> json = jsonOf(saved)
        ..remove('dashboardOrientation');
      expect(decodeKeepingOthers(json), const DashboardOrientation());
    });

    test('unreadableOrientationFallsBackFieldByField', () {
      DashboardOrientation decode(Object? value) =>
          decodeKeepingOthers(jsonOf(saved)..['dashboardOrientation'] = value);

      expect(
        decode(<String, Object?>{
          'mode': 'diagonal',
          'side': 'left',
          'sideFixed': true,
        }),
        const DashboardOrientation(side: ScreenSide.left, sideFixed: true),
      );
      expect(
        decode(<String, Object?>{
          'mode': 'sideways',
          'side': 'top',
          'sideFixed': true,
        }),
        const DashboardOrientation(
          mode: DashboardOrientationMode.sideways,
          sideFixed: true,
        ),
      );
      expect(
        decode(<String, Object?>{
          'mode': 'sideways',
          'side': 'left',
          'sideFixed': 'yes',
        }),
        const DashboardOrientation(
          mode: DashboardOrientationMode.sideways,
          side: ScreenSide.left,
        ),
      );
      expect(
        decode(<String, Object?>{'mode': 'upright'}),
        const DashboardOrientation(mode: DashboardOrientationMode.upright),
      );
      for (final Object? bad in <Object?>['sideways', 7, null]) {
        expect(decode(bad), const DashboardOrientation(), reason: '$bad');
      }
    });

    test('dashboardOrientationRoundTrip', () {
      for (final DashboardOrientationMode mode
          in DashboardOrientationMode.values) {
        for (final ScreenSide side in ScreenSide.values) {
          for (final bool fixed in const <bool>[false, true]) {
            final AppSettings s = defaults.copyWith(
              dashboardOrientation: DashboardOrientation(
                mode: mode,
                side: side,
                sideFixed: fixed,
              ),
            );
            expect(roundTrip(s), s);
          }
        }
      }
    });
  });

  // Extra tests (not in SettingsTests.swift) for the hand-written codec.
  test('requiredFieldMissingThrows', () {
    for (final String key in const <String>[
      'session',
      'alerts',
      'layout',
      'engine',
      'transport',
      'keepAwake',
      'nightMode',
    ]) {
      expect(
        () => AppSettingsCodec.fromJson(jsonOf(defaults)..remove(key)),
        throwsFormatException,
        reason: key,
      );
    }
  });

  test('unreadableWidgetAndPageAreDroppedAlone', () {
    final DashboardWidget good = DashboardWidget(
      id: newUuid(),
      source: const TripSource(TripValue.average),
      style: WidgetStyle.graph,
      size: WidgetSize.full,
      span: GraphSpan.fifteen,
    );
    final DashboardPage page =
        DashboardPage(id: newUuid(), widgets: <DashboardWidget>[good]);
    final Map<String, Object?> json = jsonOf(defaults);
    json['extraPages'] = <Object?>[
      'broken',
      <String, Object?>{
        'id': page.id,
        'widgets': <Object?>[7, DashboardWidgetCodec.toJson(good)],
      },
    ];
    expect(
      AppSettingsCodec.fromJson(json),
      defaults.copyWith(extraPages: <DashboardPage>[page]),
    );
  });

  test('unknownWidgetSourceIsKept', () {
    for (final String raw in const <String>['std.nope', 'moon.phase', 'x', '']) {
      expect(WidgetSourceCodec.fromJson(raw), UnknownSource(raw));
      expect(WidgetSourceCodec.toJson(UnknownSource(raw)), raw);
    }
  });
}
