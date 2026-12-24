// Port of LayoutRepair.swift. Keeps every gauge slot on a value the current
// protocol can fill.
import '../elm/consult_ii_metrics.dart';
import '../interfaces.dart';
import 'app_settings.dart';

abstract final class ConsultLayout {
  /// Tried first, in this order, when a slot must be replaced.
  static List<MetricKey> get replacementOrder => <MetricKey>[
        const StandardMetric(MetricID.maf),
        ..._consult(0x120F),
        const StandardMetric(MetricID.stft1),
        const StandardMetric(MetricID.ltft1),
        ..._consult(0x1206),
        ..._consult(0x110D),
        ConsultIIMetrics.mafVoltage.key,
      ];

  static List<MetricKey> _consult(int id) {
    final MetricKey? key = ConsultIIMetrics.key(id);
    return key == null ? const <MetricKey>[] : <MetricKey>[key];
  }

  /// Values a Consult layout slot may hold.
  static bool isAvailable(MetricKey key) =>
      ConsultIIMetrics.providedKeys.contains(key);

  /// Picker values; RPM and speed have their own fixed gauge.
  static List<MetricKey> get pickerKeys => ConsultIIMetrics.providedKeys
      .where(
        (MetricKey k) =>
            k != const StandardMetric(MetricID.rpm) &&
            k != const StandardMetric(MetricID.speed),
      )
      .toList();

  static GaugeLayout repaired(GaugeLayout layout) => LayoutRepair.repaired(
        layout,
        isValid: isAvailable,
        order: <MetricKey>[...replacementOrder, ...pickerKeys],
      );

  /// The default layout as shown in Consult mode.
  static GaugeLayout get standard =>
      hpInsteadOfMAF(repaired(GaugeLayout.standard));

  /// Swaps the MAF g/s slot for HP (est.), unless HP is already shown.
  static GaugeLayout hpInsteadOfMAF(GaugeLayout layout) {
    const MetricKey maf = StandardMetric(MetricID.maf);
    final MetricKey hp = ConsultIIMetrics.horsepower.key;
    final List<MetricKey> all = <MetricKey>[
      layout.left,
      layout.right,
      ...layout.strip,
    ];
    if (!all.contains(maf) || all.contains(hp)) return layout;
    if (layout.left == maf) return layout.copyWith(left: hp);
    if (layout.right == maf) return layout.copyWith(right: hp);
    final List<MetricKey> strip = List<MetricKey>.of(layout.strip);
    strip[strip.indexOf(maf)] = hp;
    return layout.copyWith(strip: strip);
  }
}

abstract final class LayoutRepair {
  static const List<MetricKey> _standardOrder = <MetricKey>[
    StandardMetric(MetricID.coolant),
    StandardMetric(MetricID.voltage),
    StandardMetric(MetricID.load),
    StandardMetric(MetricID.throttle),
    StandardMetric(MetricID.intakeTemp),
    StandardMetric(MetricID.maf),
    StandardMetric(MetricID.timing),
    StandardMetric(MetricID.stft1),
    StandardMetric(MetricID.ltft1),
  ];

  /// Standard mode: Consult-only keys become standard metrics. The user's own
  /// custom PIDs are left alone.
  static GaugeLayout standardRepaired(GaugeLayout layout) => repaired(
        layout,
        isValid: (MetricKey k) => !ConsultIIMetrics.isConsultKey(k),
        order: _standardOrder,
      );

  /// Replaces invalid slots with the first valid key of [order] not yet on the
  /// layout. The flanks always get a key; strip slots without an unused
  /// replacement are dropped. Valid slots never change.
  static GaugeLayout repaired(
    GaugeLayout layout, {
    required bool Function(MetricKey key) isValid,
    required List<MetricKey> order,
  }) {
    final Set<MetricKey> used = <MetricKey>{
      layout.left,
      layout.right,
      ...layout.strip,
    }.where(isValid).toSet();
    final List<MetricKey> candidates = order.where(isValid).toList();
    MetricKey? next() {
      for (final MetricKey k in candidates) {
        if (used.add(k)) return k;
      }
      return null;
    }

    MetricKey flank(MetricKey key) {
      if (isValid(key)) return key;
      return next() ?? (candidates.isEmpty ? key : candidates.first);
    }

    final MetricKey left = flank(layout.left);
    final MetricKey right = flank(layout.right);
    final List<MetricKey> strip = <MetricKey>[];
    for (final MetricKey k in layout.strip) {
      final MetricKey? slot = isValid(k) ? k : next();
      if (slot != null) strip.add(slot);
    }
    return GaugeLayout(left: left, right: right, strip: strip);
  }
}

extension LayoutReconciling on AppSettings {
  /// Settings with [layout] matching the current protocol. Pass the previous
  /// settings on a change, nothing right after loading.
  AppSettings reconcilingLayout({AppSettings? from}) {
    final VehicleProtocol now = layoutProtocol;
    final VehicleProtocol? before = from?.layoutProtocol;
    final Map<VehicleProtocol, GaugeLayout> layouts =
        Map<VehicleProtocol, GaugeLayout>.of(protocolLayouts);
    GaugeLayout active = layout;

    if (before != null && before != now) {
      layouts[before] = layout;
      final GaugeLayout? saved = layouts.remove(now);
      if (saved != null) {
        active = saved;
      } else if (now == VehicleProtocol.mercedesE63W213) {
        active = GaugeLayout.e63Default;
      }
    } else if (before == null &&
        now == VehicleProtocol.nissanConsultII &&
        layouts[VehicleProtocol.standardOBD2] == null) {
      // Loaded in Consult mode with no saved standard layout: keep the
      // pre-repair layout for standard mode.
      layouts[VehicleProtocol.standardOBD2] =
          LayoutRepair.standardRepaired(layout);
    }

    if (before == null && !hpMigrationDone) {
      // One time: MAF g/s slot -> HP (est.) in the Consult layout.
      if (now == VehicleProtocol.nissanConsultII) {
        active = ConsultLayout.hpInsteadOfMAF(active);
      } else {
        final GaugeLayout? saved = layouts[VehicleProtocol.nissanConsultII];
        if (saved != null) {
          layouts[VehicleProtocol.nissanConsultII] =
              ConsultLayout.hpInsteadOfMAF(saved);
        }
      }
    }

    return copyWith(
      layout: now == VehicleProtocol.nissanConsultII
          ? ConsultLayout.repaired(active)
          : LayoutRepair.standardRepaired(active),
      protocolLayouts: layouts,
      hpMigrationDone: before == null ? true : hpMigrationDone,
    );
  }
}
