// Pure filtering and layout edits for the gauge picker (DESIGN 17.5). No widgets.
// Swift: UI/Dashboard/GaugePicker/GaugePickerModel.swift.

import '../../../core/interfaces.dart';
import '../../../core/pid/metric_spec.dart';
import '../../../core/pid/supported_pids.dart';

class GaugePickerRow extends Value {
  const GaugePickerRow({
    required this.key,
    required this.isSupported,
    required this.isToggleEnabled,
  });

  final MetricKey key;

  /// False only when PID discovery finished and the vehicle does not report this metric.
  final bool isSupported;

  /// Row toggle may be switched by the user.
  final bool isToggleEnabled;

  @override
  List<Object?> get props => <Object?>[key, isSupported, isToggleEnabled];
}

class GaugePickerSections extends Value {
  const GaugePickerSections({
    required this.flanks,
    required this.onDashboard,
    required this.available,
    required this.custom,
    required this.unsupported,
    required this.capabilitiesKnown,
    required this.isFull,
  });

  /// Left and right flank cards (always present, assigned with a picker).
  final List<GaugePickerRow> flanks;

  /// Secondary tiles in display order.
  final List<GaugePickerRow> onDashboard;

  /// Supported (or unknown-support) standard metrics not on the dashboard.
  final List<GaugePickerRow> available;

  /// Enabled custom PIDs not on the dashboard.
  final List<GaugePickerRow> custom;

  /// Standard metrics the vehicle does not report; shown disabled.
  final List<GaugePickerRow> unsupported;

  /// True when supported PIDs were discovered (otherwise nothing is greyed out).
  final bool capabilitiesKnown;

  /// Secondary tiles are at the maximum.
  final bool isFull;

  @override
  List<Object?> get props => <Object?>[
        flanks,
        onDashboard,
        available,
        custom,
        unsupported,
        capabilitiesKnown,
        isFull,
      ];
}

abstract final class GaugePickerLogic {
  static const int maxStrip = GaugeLayout.maxStrip;

  /// Metrics that can be placed on a flank or tile (hero metrics rpm and speed excluded).
  static List<MetricKey> get standardCandidates => <MetricKey>[
        for (final MetricID id in MetricID.values)
          if (id != MetricID.rpm &&
              id != MetricID.speed &&
              id != MetricID.baro)
            StandardMetric(id),
      ];

  static bool _isHero(MetricKey key) =>
      key == const StandardMetric(MetricID.rpm) ||
      key == const StandardMetric(MetricID.speed);

  static List<MetricKey> _enabledCustom(List<CustomPID> pids) => <MetricKey>[
        for (final CustomPID pid in pids)
          if (pid.enabled) CustomMetric(pid.id),
      ];

  static bool isSupported(MetricKey key, {required SupportedPIDs supported}) {
    // Not discovered yet: do not grey out.
    if (supported.isEmpty) return true;
    return switch (key) {
      CustomMetric() => true,
      StandardMetric(:final MetricID id) =>
        supported.supports(StandardPIDs.spec(id).pid.code),
    };
  }

  /// [consultKeys] (Consult II mode): the only values offered, in order
  /// (standard ones in Available, extras in the custom section).
  static GaugePickerSections sections({
    required SupportedPIDs supported,
    required List<CustomPID> customPIDs,
    required GaugeLayout layout,
    List<MetricKey>? consultKeys,
  }) {
    if (consultKeys != null) {
      return _consultSections(keys: consultKeys, layout: layout);
    }
    final bool isFull = layout.strip.length >= maxStrip;
    final Set<MetricKey> used = <MetricKey>{
      layout.left,
      layout.right,
      ...layout.strip,
    };

    GaugePickerRow row(MetricKey key, {required bool toggle}) => GaugePickerRow(
          key: key,
          isSupported: isSupported(key, supported: supported),
          isToggleEnabled: toggle,
        );

    final List<GaugePickerRow> available = <GaugePickerRow>[];
    final List<GaugePickerRow> unsupported = <GaugePickerRow>[];
    for (final MetricKey key in standardCandidates) {
      if (used.contains(key)) continue;
      if (isSupported(key, supported: supported)) {
        available.add(row(key, toggle: !isFull));
      } else {
        unsupported.add(row(key, toggle: false));
      }
    }
    return GaugePickerSections(
      flanks: <GaugePickerRow>[
        row(layout.left, toggle: false),
        row(layout.right, toggle: false),
      ],
      onDashboard: <GaugePickerRow>[
        for (final MetricKey key in layout.strip) row(key, toggle: true),
      ],
      available: available,
      custom: <GaugePickerRow>[
        for (final MetricKey key in _enabledCustom(customPIDs))
          if (!used.contains(key)) row(key, toggle: !isFull),
      ],
      unsupported: unsupported,
      capabilitiesKnown: !supported.isEmpty,
      isFull: isFull,
    );
  }

  static GaugePickerSections _consultSections({
    required List<MetricKey> keys,
    required GaugeLayout layout,
  }) {
    final bool isFull = layout.strip.length >= maxStrip;
    final Set<MetricKey> used = <MetricKey>{
      layout.left,
      layout.right,
      ...layout.strip,
    };

    GaugePickerRow row(MetricKey key, {required bool toggle}) =>
        GaugePickerRow(key: key, isSupported: true, isToggleEnabled: toggle);

    final List<GaugePickerRow> available = <GaugePickerRow>[];
    final List<GaugePickerRow> custom = <GaugePickerRow>[];
    for (final MetricKey key in keys) {
      if (_isHero(key) || used.contains(key)) continue;
      switch (key) {
        case StandardMetric():
          available.add(row(key, toggle: !isFull));
        case CustomMetric():
          custom.add(row(key, toggle: !isFull));
      }
    }
    return GaugePickerSections(
      flanks: <GaugePickerRow>[
        row(layout.left, toggle: false),
        row(layout.right, toggle: false),
      ],
      onDashboard: <GaugePickerRow>[
        for (final MetricKey key in layout.strip) row(key, toggle: true),
      ],
      available: available,
      custom: custom,
      unsupported: const <GaugePickerRow>[],
      capabilitiesKnown: true,
      isFull: isFull,
    );
  }

  /// Flank picker choices. The current selection is always included.
  static List<MetricKey> flankOptions({
    required List<MetricKey>? consultKeys,
    required List<CustomPID> customPIDs,
    required MetricKey selection,
  }) {
    final List<MetricKey> out = consultKeys == null
        ? <MetricKey>[...standardCandidates, ..._enabledCustom(customPIDs)]
        : <MetricKey>[
            for (final MetricKey key in consultKeys)
              if (!_isHero(key)) key,
          ];
    if (!out.contains(selection)) out.add(selection);
    return out;
  }

  // Layout edits: each returns the new layout, unchanged when the edit is not allowed.

  static GaugeLayout adding(MetricKey key, {required GaugeLayout to}) {
    if (to.strip.length >= maxStrip ||
        to.strip.contains(key) ||
        key == to.left ||
        key == to.right) {
      return to;
    }
    return to.copyWith(strip: <MetricKey>[...to.strip, key]);
  }

  static List<MetricKey> _without(MetricKey key, List<MetricKey> strip) =>
      <MetricKey>[
        for (final MetricKey k in strip)
          if (k != key) k,
      ];

  static GaugeLayout removing(MetricKey key, {required GaugeLayout from}) =>
      from.copyWith(strip: _without(key, from.strip));

  /// [to] is a position in the list as it was before the move.
  static GaugeLayout moving(
    GaugeLayout layout, {
    required int from,
    required int to,
  }) {
    final List<MetricKey> strip = List<MetricKey>.of(layout.strip);
    if (from < 0 || from >= strip.length || to < 0 || to > strip.length) {
      return layout;
    }
    final MetricKey moved = strip.removeAt(from);
    strip.insert(to > from ? to - 1 : to, moved);
    return layout.copyWith(strip: strip);
  }

  /// Assigns a flank. If the metric sits on the other flank they swap; if it
  /// is a tile it leaves the strip.
  static GaugeLayout settingLeft(MetricKey key, {required GaugeLayout layout}) =>
      GaugeLayout(
        left: key,
        right: layout.right == key ? layout.left : layout.right,
        strip: _without(key, layout.strip),
      );

  static GaugeLayout settingRight(MetricKey key,
          {required GaugeLayout layout}) =>
      GaugeLayout(
        left: layout.left == key ? layout.right : layout.left,
        right: key,
        strip: _without(key, layout.strip),
      );
}
