// Port of AppTests/GaugePickerLogicTests.swift.

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/metric_spec.dart';
import 'package:app/core/pid/supported_pids.dart';
import 'package:app/core/vehicle/layout_repair.dart';
import 'package:app/ui/dashboard/gauge_picker/gauge_picker_model.dart';
import 'package:flutter_test/flutter_test.dart';

const MetricKey coolant = StandardMetric(MetricID.coolant);
const MetricKey voltage = StandardMetric(MetricID.voltage);
const MetricKey load = StandardMetric(MetricID.load);
const MetricKey throttle = StandardMetric(MetricID.throttle);
const MetricKey intakeTemp = StandardMetric(MetricID.intakeTemp);
const MetricKey maf = StandardMetric(MetricID.maf);
const MetricKey timing = StandardMetric(MetricID.timing);
const MetricKey stft1 = StandardMetric(MetricID.stft1);
const MetricKey ltft1 = StandardMetric(MetricID.ltft1);
const MetricKey oilTemp = StandardMetric(MetricID.oilTemp);
const MetricKey boost = StandardMetric(MetricID.boost);
const MetricKey rpm = StandardMetric(MetricID.rpm);
const MetricKey speed = StandardMetric(MetricID.speed);

const List<CustomPID> noCustom = <CustomPID>[];

GaugeLayout layoutWith(List<MetricKey> strip) =>
    GaugeLayout(left: coolant, right: voltage, strip: strip);

final GaugeLayout small = layoutWith(const <MetricKey>[load]);

SupportedPIDs supported(List<MetricID> ids) {
  final SupportedPIDs out = SupportedPIDs();
  for (final MetricID id in ids) {
    out.insert(StandardPIDs.spec(id).pid.code);
  }
  return out;
}

CustomPID custom(String name, {bool enabled = true}) => CustomPID(
      id: name,
      name: name,
      unit: 'x',
      command: '2101',
      formula: 'A',
      range: const NumRange(0, 100),
      enabled: enabled,
    );

List<MetricKey> keysOf(List<GaugePickerRow> rows) =>
    <MetricKey>[for (final GaugePickerRow row in rows) row.key];

void main() {
  test('supported metrics are available, others disabled', () {
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: supported(const <MetricID>[
        MetricID.coolant,
        MetricID.voltage,
        MetricID.load,
        MetricID.throttle,
      ]),
      customPIDs: noCustom,
      layout: small,
    );
    expect(keysOf(s.available), <MetricKey>[throttle]);
    expect(
      s.available
          .every((GaugePickerRow r) => r.isSupported && r.isToggleEnabled),
      isTrue,
    );
    expect(s.capabilitiesKnown, isTrue);
    expect(keysOf(s.unsupported), contains(maf));
    expect(
      s.unsupported
          .every((GaugePickerRow r) => !r.isSupported && !r.isToggleEnabled),
      isTrue,
    );
    expect(keysOf(s.available), isNot(contains(maf)));
  });

  test('hidden hero metrics are never listed', () {
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: supported(MetricID.values),
      customPIDs: noCustom,
      layout: small,
    );
    final List<MetricKey> listed = keysOf(<GaugePickerRow>[
      ...s.available,
      ...s.unsupported,
      ...s.onDashboard,
      ...s.flanks,
    ]);
    expect(listed, isNot(contains(rpm)));
    expect(listed, isNot(contains(speed)));
  });

  test('custom PIDs are included and always selectable', () {
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: supported(const <MetricID>[MetricID.coolant]),
      customPIDs: <CustomPID>[custom('a'), custom('b', enabled: false)],
      layout: small,
    );
    const MetricKey a = CustomMetric('a');
    expect(keysOf(s.custom), <MetricKey>[a]);
    expect(
      s.custom.every((GaugePickerRow r) => r.isSupported && r.isToggleEnabled),
      isTrue,
    );
    expect(keysOf(s.unsupported), isNot(contains(a)));
  });

  test('an empty supported set shows everything enabled', () {
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: SupportedPIDs(),
      customPIDs: noCustom,
      layout: small,
    );
    expect(s.capabilitiesKnown, isFalse);
    expect(s.unsupported, isEmpty);
    expect(s.available.every((GaugePickerRow r) => r.isToggleEnabled), isTrue);
    expect(s.available.length, 8);
  });

  test('six tiles disable the available toggles', () {
    final GaugeLayout full = layoutWith(
      const <MetricKey>[load, throttle, intakeTemp, maf, timing, stft1],
    );
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: supported(MetricID.values),
      customPIDs: <CustomPID>[custom('c')],
      layout: full,
    );
    expect(s.isFull, isTrue);
    expect(keysOf(s.available), <MetricKey>[ltft1, oilTemp, boost]);
    expect(s.available.any((GaugePickerRow r) => r.isToggleEnabled), isFalse);
    expect(s.custom, isNotEmpty);
    expect(s.custom.any((GaugePickerRow r) => r.isToggleEnabled), isFalse);
    expect(
      s.onDashboard.every((GaugePickerRow r) => r.isToggleEnabled),
      isTrue,
    );
    expect(GaugePickerLogic.adding(ltft1, to: full), full);
  });

  test('add, remove and duplicate guard', () {
    final GaugeLayout added = GaugePickerLogic.adding(maf, to: small);
    expect(added.strip, <MetricKey>[load, maf]);
    expect(GaugePickerLogic.adding(maf, to: added), added);
    expect(GaugePickerLogic.adding(coolant, to: added), added);
    expect(
      GaugePickerLogic.removing(load, from: added).strip,
      <MetricKey>[maf],
    );
  });

  test('reorder moves tiles', () {
    final GaugeLayout moved = GaugePickerLogic.moving(
      layoutWith(const <MetricKey>[load, throttle, maf]),
      from: 2,
      to: 0,
    );
    expect(moved.strip, <MetricKey>[maf, load, throttle]);
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: supported(MetricID.values),
      customPIDs: noCustom,
      layout: moved,
    );
    expect(keysOf(s.onDashboard), moved.strip);
  });

  test('flank assignment swaps and leaves the strip', () {
    final GaugeLayout swapped =
        GaugePickerLogic.settingLeft(voltage, layout: small);
    expect(swapped.left, voltage);
    expect(swapped.right, coolant);
    final GaugeLayout fromStrip =
        GaugePickerLogic.settingRight(load, layout: small);
    expect(fromStrip.right, load);
    expect(fromStrip.strip, isEmpty);
  });

  test('empty On dashboard state', () {
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: supported(MetricID.values),
      customPIDs: noCustom,
      layout: layoutWith(const <MetricKey>[]),
    );
    expect(s.onDashboard, isEmpty);
    expect(s.isFull, isFalse);
  });

  test('the Consult picker lists only Consult values', () {
    final List<MetricKey> keys = ConsultLayout.pickerKeys;
    final GaugePickerSections s = GaugePickerLogic.sections(
      supported: supported(MetricID.values),
      customPIDs: <CustomPID>[custom('Mine')],
      layout: small,
      consultKeys: keys,
    );
    final List<MetricKey> offered =
        keysOf(<GaugePickerRow>[...s.available, ...s.custom]);
    expect(s.unsupported, isEmpty);
    for (final MetricKey key in const <MetricKey>[
      intakeTemp,
      throttle,
      timing,
      rpm,
      CustomMetric('Mine'),
    ]) {
      expect(offered, isNot(contains(key)));
    }
    expect(
      offered,
      keys.where((MetricKey k) => k != coolant && k != voltage).toList(),
    );
  });

  test('Consult flank options are Consult only', () {
    final List<MetricKey> keys = ConsultLayout.pickerKeys;
    expect(
      GaugePickerLogic.flankOptions(
        consultKeys: keys,
        customPIDs: noCustom,
        selection: coolant,
      ),
      keys,
    );
    expect(
      GaugePickerLogic.flankOptions(
        consultKeys: keys,
        customPIDs: noCustom,
        selection: load,
      ).last,
      load,
    );
    expect(
      GaugePickerLogic.flankOptions(
        consultKeys: null,
        customPIDs: noCustom,
        selection: load,
      ),
      GaugePickerLogic.standardCandidates,
    );
  });
}
