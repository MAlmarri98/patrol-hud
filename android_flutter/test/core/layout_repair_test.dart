// Port of LayoutRepairTests.swift. Consult II gauge options, replacement order
// and per-protocol layouts.
import 'dart:convert';

import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/app_settings.dart';
import 'package:app/core/vehicle/layout_repair.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/vehicle_support_b.dart';

MetricKey cKey(int id) => ConsultIIMetrics.key(id) ?? rpmKey;

const MetricKey maf = StandardMetric(MetricID.maf);
const MetricKey load = StandardMetric(MetricID.load);
const MetricKey timing = StandardMetric(MetricID.timing);
const MetricKey intake = StandardMetric(MetricID.intakeTemp);
const MetricKey stft = StandardMetric(MetricID.stft1);
const MetricKey ltft = StandardMetric(MetricID.ltft1);
const MetricKey legacyInjectionB1 =
    CustomMetric('C0A50117-0000-4000-8000-000000001209');

const GaugeLayout customLayout =
    GaugeLayout(left: intake, right: load, strip: <MetricKey>[timing]);

final AppSettings defaults = AppSettingsDefaults.defaults;

List<MetricKey> allKeys(GaugeLayout l) =>
    <MetricKey>[l.left, l.right, ...l.strip];

void expectAllAvailable(GaugeLayout l) {
  for (final MetricKey k in allKeys(l)) {
    expect(ConsultLayout.isAvailable(k), isTrue, reason: '$k');
  }
}

Map<String, Object?> jsonOf(AppSettings s) {
  final Object? json = jsonDecode(jsonEncode(AppSettingsCodec.toJson(s)));
  if (json is Map<String, Object?>) return json;
  throw StateError('not a JSON object');
}

void main() {
  test('pickerListsOnlyConsultValues', () {
    final List<MetricKey> keys = ConsultLayout.pickerKeys;
    expect(keys, isNotEmpty);
    expect(keys, isNot(contains(rpmKey)));
    expect(keys, isNot(contains(speedKey)));
    for (final MetricID id in const <MetricID>[
      MetricID.intakeTemp,
      MetricID.throttle,
      MetricID.load,
      MetricID.timing,
    ]) {
      expect(keys, isNot(contains(StandardMetric(id))));
    }
    expect(keys, contains(coolantKey));
    expect(keys, contains(maf));
    for (final MetricKey k in keys) {
      expect(ConsultLayout.isAvailable(k), isTrue);
    }
    expect(keys.toSet().length, keys.length);
  });

  test('replacementOrderMatchesSpec', () {
    final List<MetricKey> expected = <MetricKey>[
      maf,
      cKey(0x120F),
      stft,
      ltft,
      cKey(0x1206),
      cKey(0x110D),
      ConsultIIMetrics.mafVoltage.key,
    ];
    expect(ConsultLayout.replacementOrder, expected);
    for (final MetricKey k in expected) {
      expect(ConsultLayout.isAvailable(k), isTrue);
    }
  });

  test('defaultConsultLayout', () {
    final GaugeLayout l = ConsultLayout.standard;
    expect(l.left, coolantKey);
    expect(l.right, voltageKey);
    // The MAF slot of the standard strip shows HP (est.) instead.
    expect(l.strip, <MetricKey>[
      cKey(0x120F),
      ltft,
      cKey(0x1206),
      ConsultIIMetrics.horsepower.key,
      cKey(0x110D),
      stft,
    ]);
    expectAllAvailable(l);
    expect(allKeys(l).toSet(), hasLength(8));
  });

  test('staleSlotsAreReplacedWithoutDuplicates', () {
    const GaugeLayout stale = GaugeLayout(
      left: intake,
      right: legacyInjectionB1,
      strip: <MetricKey>[maf, timing, legacyInjectionB1, load],
    );
    final GaugeLayout l = ConsultLayout.repaired(stale);
    // MAF is already used, so the left flank gets the next one in order.
    expect(l.left, cKey(0x120F));
    expect(l.right, stft);
    expect(l.strip, <MetricKey>[maf, ltft, cKey(0x1206), cKey(0x110D)]);
    expectAllAvailable(l);
    expect(allKeys(l).toSet().length, allKeys(l).length);
  });

  test('validLayoutIsUnchanged', () {
    final GaugeLayout ok = GaugeLayout(
      left: ConsultIIMetrics.mafVoltage.key,
      right: coolantKey,
      strip: const <MetricKey>[voltageKey, stft],
    );
    expect(ConsultLayout.repaired(ok), ok);
  });

  test('switchingModesSwapsAndRestoresLayouts', () {
    final AppSettings before = defaults.copyWith(layout: customLayout);
    final AppSettings c = before
        .copyWith(
          transport: const BluetoothTransport(),
          vehicleProtocol: VehicleProtocol.nissanConsultII,
        )
        .reconcilingLayout(from: before);
    expect(c.protocolLayouts[VehicleProtocol.standardOBD2], customLayout);
    expectAllAvailable(c.layout);

    final AppSettings s = c
        .copyWith(vehicleProtocol: VehicleProtocol.standardOBD2)
        .reconcilingLayout(from: c);
    expect(s.layout, customLayout);
    expect(s.protocolLayouts[VehicleProtocol.nissanConsultII], c.layout);

    // The Consult layout is restored when switching again.
    final AppSettings again = s
        .copyWith(vehicleProtocol: VehicleProtocol.nissanConsultII)
        .reconcilingLayout(from: s);
    expect(again.layout, c.layout);
  });

  test('loadInConsultModeRepairsAndKeepsStandardLayout', () {
    final AppSettings loaded = defaults
        .copyWith(
          transport: const BluetoothTransport(),
          vehicleProtocol: VehicleProtocol.nissanConsultII,
          layout: const GaugeLayout(
            left: legacyInjectionB1,
            right: intake,
            strip: <MetricKey>[load],
          ),
        )
        .reconcilingLayout();
    expectAllAvailable(loaded.layout);
    final GaugeLayout? other =
        loaded.protocolLayouts[VehicleProtocol.standardOBD2];
    if (other == null) {
      fail('standard layout not kept');
    }
    expect(other.right, intake);
    expect(other.strip, const <MetricKey>[load]);
    expect(ConsultIIMetrics.isConsultKey(other.left), isFalse);
    // Loading again changes nothing.
    expect(loaded.reconcilingLayout(), loaded);
  });

  test('standardRepairKeepsUserCustomPIDs', () {
    const MetricKey user = CustomMetric('11111111-2222-4333-8444-555555555555');
    final GaugeLayout r = LayoutRepair.standardRepaired(
      GaugeLayout(
        left: user,
        right: ConsultIIMetrics.mafVoltage.key,
        strip: const <MetricKey>[legacyInjectionB1, coolantKey],
      ),
    );
    expect(r.left, user);
    expect(r.right, voltageKey);
    expect(r.strip, const <MetricKey>[load, coolantKey]);
  });

  test('standardDefaultsAreUntouchedOnLoad', () {
    expect(defaults.reconcilingLayout(), defaults);
  });

  test('protocolLayoutsRoundTrip', () {
    final AppSettings s = defaults.copyWith(
      protocolLayouts: <VehicleProtocol, GaugeLayout>{
        VehicleProtocol.nissanConsultII: ConsultLayout.standard,
      },
    );
    expect(AppSettingsCodec.fromJson(jsonOf(s)), s);
  });

  test('legacyOtherModeLayoutMigrates', () {
    final Map<String, Object?> json = jsonOf(defaults)
      ..remove('protocolLayouts')
      ..['otherModeLayout'] = GaugeLayoutCodec.toJson(ConsultLayout.standard);
    final AppSettings s = AppSettingsCodec.fromJson(json);
    expect(
      s.protocolLayouts[VehicleProtocol.nissanConsultII],
      ConsultLayout.standard,
    );
  });

  test('unknownProtocolFallsBackToStandard', () {
    final AppSettings s = AppSettingsCodec.fromJson(
      jsonOf(defaults)..['vehicleProtocol'] = 'somethingNew',
    );
    expect(s.vehicleProtocol, VehicleProtocol.standardOBD2);
  });

  test('e63ProtocolSwitchingSwapsLayouts', () {
    final AppSettings before = defaults.copyWith(layout: customLayout);
    final AppSettings r = before
        .copyWith(vehicleProtocol: VehicleProtocol.mercedesE63W213)
        .reconcilingLayout(from: before);
    expect(r.layout, GaugeLayout.e63Default);
    final AppSettings back = r
        .copyWith(vehicleProtocol: VehicleProtocol.standardOBD2)
        .reconcilingLayout(from: r);
    expect(back.layout, customLayout);
    expect(
      AppSettingsCodec.fromJson(jsonOf(r)).vehicleProtocol,
      VehicleProtocol.mercedesE63W213,
    );
    expect(r.usesConsultSession, isFalse);
  });
}
