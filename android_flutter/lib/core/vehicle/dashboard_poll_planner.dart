// dashboard_poll_planner.dart. Port of DashboardPollPlanner.swift: which Consult ids are read for the page on
// screen.

import 'dart:math' as math;

import 'package:app/core/elm/consult_ii_live.dart';
import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';

enum PollContext {
  main,
  extra,
  acceleration;

  static PollContext resolve({
    required bool testRunning,
    required bool page2Selected,
    required bool dashboardOnScreen,
    required bool foreground,
  }) {
    if (testRunning) return PollContext.acceleration;
    return page2Selected && dashboardOnScreen && foreground ? PollContext.extra : PollContext.main;
  }
}

class ConsultPollPlan extends Value {
  const ConsultPollPlan({
    required this.fast,
    required this.slow,
    this.timed = const <int>[],
    this.background = const <int>[],
  });

  final List<int> fast;
  final List<int> slow;
  final List<int> timed;
  final List<int> background;

  int get requestsPerCycle => fast.length + (slow.isEmpty ? 0 : 1);

  double get backgroundPerSecond => background.isEmpty
      ? 0.0
      : background.length / ConsultIISession.backgroundInterval(background.length);

  /// Seconds until every slow id was read once, at the measured request rate.
  double? roundSeconds({required double? requestsPerSecond}) {
    final double? rate = requestsPerSecond;
    if (rate == null || !(rate > backgroundPerSecond)) return null;
    return math.max(slow.length, 1) * requestsPerCycle / (rate - backgroundPerSecond);
  }

  @override
  List<Object?> get props => <Object?>[fast, slow, timed, background];
}

abstract final class DashboardPollPlanner {
  /// - [layoutKeys]: page 1 gauges and tiles.
  /// - [alertKeys]: always read (alert rules and the fuel totals).
  /// - [widgets]: page 2, empty when it does not exist.
  /// - [refused]: ids the ECU does not answer; dropped from page 2 additions only.
  static ConsultPollPlan consult(
    PollContext context, {
    required List<MetricKey> layoutKeys,
    required List<MetricKey> alertKeys,
    required List<DashboardWidget> widgets,
    required Set<int> refused,
  }) {
    switch (context) {
      case PollContext.acceleration:
        return const ConsultPollPlan(fast: <int>[0x1102], slow: <int>[], timed: <int>[0x1101]);

      case PollContext.main:
        final ({List<int> fast, List<int> slow}) page1 =
            ConsultIIMetrics.pollPlan(layoutKeys: layoutKeys, alertKeys: alertKeys);
        final List<MetricKey> graphs = keys(
          of: <DashboardWidget>[
            for (final DashboardWidget w in widgets)
              if (w.style == WidgetStyle.graph) w,
          ],
        );
        final ({List<int> fast, List<int> slow}) wanted = ConsultIIMetrics.pollPlan(layoutKeys: graphs);
        final Set<int> known = <int>{...page1.fast, ...page1.slow, ...refused};
        return ConsultPollPlan(
          fast: page1.fast,
          slow: page1.slow,
          background: <int>[
            for (final int id in <int>[...wanted.fast, ...wanted.slow])
              if (!known.contains(id)) id,
          ],
        );

      case PollContext.extra:
        final ({List<int> fast, List<int> slow}) base =
            ConsultIIMetrics.pollPlan(layoutKeys: const <MetricKey>[], alertKeys: alertKeys);
        final Set<int> always = <int>{...base.fast, ...base.slow};
        final ({List<int> fast, List<int> slow}) page2 =
            ConsultIIMetrics.pollPlan(layoutKeys: keys(of: widgets), alertKeys: alertKeys);
        final List<int> fast = <int>[
          for (final int id in page2.fast)
            if (base.fast.contains(id) || !refused.contains(id)) id,
        ];
        final List<int> candidates = <int>[
          ...page2.slow,
          for (final int id in base.slow)
            if (!page2.slow.contains(id)) id,
        ];
        return ConsultPollPlan(
          fast: fast,
          slow: <int>[
            for (final int id in candidates)
              if (!fast.contains(id) && (always.contains(id) || !refused.contains(id))) id,
          ],
        );
    }
  }

  /// Vehicle keys behind the widgets. Fuel rate and trip fuel need the same ids as fuel economy.
  static List<MetricKey> keys({required List<DashboardWidget> of}) {
    final Set<MetricKey> out = <MetricKey>{};
    for (final DashboardWidget w in of) {
      final MetricKey? key = switch (w.source) {
        MetricSource(:final MetricKey key) => key,
        FuelRateSource() ||
        TripSource(value: TripValue.fuelUsed || TripValue.average) =>
          ConsultIIMetrics.fuelEconomy.key,
        TripSource() || PhoneSource() || UnknownSource() => null,
      };
      if (key != null) out.add(key);
    }
    return out.toList();
  }
}
