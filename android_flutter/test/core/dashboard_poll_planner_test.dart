// `dashboard_poll_planner_test.dart`. Port of DashboardPollPlannerTests.swift.
import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/dashboard_poll_planner.dart';
import 'package:app/core/vehicle/widget_catalogue.dart';
import 'package:flutter_test/flutter_test.dart';

final List<MetricKey> _layout = <MetricKey>[
  const StandardMetric(MetricID.coolant),
  const StandardMetric(MetricID.voltage),
  ConsultIIMetrics.fuelEconomy.key,
  const StandardMetric(MetricID.stft1),
];
const List<MetricKey> _alerts = <MetricKey>[StandardMetric(MetricID.coolant), StandardMetric(MetricID.maf)];

DashboardWidget _widget(WidgetSource source, WidgetStyle style) =>
    WidgetCatalogue.suggestedWidget(source).copyWith(style: style);

ConsultPollPlan _plan(
  PollContext context,
  List<DashboardWidget> widgets, {
  Set<int> refused = const <int>{},
}) =>
    DashboardPollPlanner.consult(
      context,
      layoutKeys: _layout,
      alertKeys: _alerts,
      widgets: widgets,
      refused: refused,
    );

int _id(MetricKey key) => ConsultIIMetrics.consultID(key) ?? fail('no Consult id for $key');

void main() {
  late List<int> fast;
  late List<int> slow;

  setUp(() {
    final ({List<int> fast, List<int> slow}) before =
        ConsultIIMetrics.pollPlan(layoutKeys: _layout, alertKeys: _alerts);
    fast = before.fast;
    slow = before.slow;
  });

  test('page1IsUnchangedWhilePage2IsHidden', () {
    final List<WidgetSource> all =
        WidgetCatalogue.sources(profile: VehicleProtocol.nissanConsultII, customPIDs: const <String>[]);
    ConsultPollPlan withStyle(WidgetStyle style) =>
        _plan(PollContext.main, <DashboardWidget>[for (final WidgetSource s in all) _widget(s, style)]);

    final ConsultPollPlan numbers = withStyle(WidgetStyle.number);
    expect(numbers, ConsultPollPlan(fast: fast, slow: slow));
    expect(_plan(PollContext.main, const <DashboardWidget>[]), numbers);

    final ConsultPollPlan graphs = withStyle(WidgetStyle.graph);
    expect(graphs.fast, fast);
    expect(graphs.slow, slow);
    expect(graphs.requestsPerCycle, numbers.requestsPerCycle);
    expect(graphs.background, isNotEmpty);
    expect(graphs.background.toSet(), hasLength(graphs.background.length));
    expect(graphs.background.toSet().intersection(<int>{...fast, ...slow}), isEmpty);
    expect(graphs.backgroundPerSecond, lessThanOrEqualTo(0.5));
  });

  test('page2ReadsItsOwnSourcesAndTheAlerts', () {
    final int trim = _id(const StandardMetric(MetricID.stft1));
    expect(slow, contains(trim));
    final Set<int> before = <int>{...fast, ...slow};
    MetricKey? found;
    for (final ConsultIISelectable metric in ConsultIIMetrics.selectable) {
      final int? id = ConsultIIMetrics.consultID(metric.key);
      if (id == null || before.contains(id)) continue;
      found = metric.key;
      break;
    }
    final MetricKey own = found ?? fail('every Consult value is already read');
    final int id = _id(own);
    final List<DashboardWidget> widgets = <DashboardWidget>[_widget(MetricSource(own), WidgetStyle.number)];

    final ConsultPollPlan p = _plan(PollContext.extra, widgets);
    final Set<int> read = <int>{...p.fast, ...p.slow};
    expect(read, contains(id));
    expect(read, isNot(contains(trim)));
    expect(read, contains(0x1101));
    expect(read, contains(_id(const StandardMetric(MetricID.maf))));
    expect(p.background, isEmpty);

    final ConsultPollPlan refused = _plan(PollContext.extra, widgets, refused: <int>{id, 0x1101});
    final Set<int> readAfter = <int>{...refused.fast, ...refused.slow};
    expect(readAfter, isNot(contains(id)));
    expect(readAfter, contains(0x1101));
  });

  test('accelerationWinsAndPlanReturns', () {
    final List<DashboardWidget> widgets = <DashboardWidget>[
      _widget(const PhoneSource(PhoneValue.speed), WidgetStyle.number),
      _widget(const MetricSource(StandardMetric(MetricID.voltage)), WidgetStyle.graph),
    ];
    for (final bool page2 in <bool>[false, true]) {
      ConsultPollPlan now({required bool testing}) => _plan(
            PollContext.resolve(
              testRunning: testing,
              page2Selected: page2,
              dashboardOnScreen: true,
              foreground: true,
            ),
            widgets,
          );
      final ConsultPollPlan old = now(testing: false);
      expect(
        now(testing: true),
        const ConsultPollPlan(fast: <int>[0x1102], slow: <int>[], timed: <int>[0x1101]),
      );
      expect(now(testing: false), old);
    }
    PollContext page2({required bool onScreen, required bool foreground}) => PollContext.resolve(
          testRunning: false,
          page2Selected: true,
          dashboardOnScreen: onScreen,
          foreground: foreground,
        );
    expect(page2(onScreen: false, foreground: true), PollContext.main);
    expect(page2(onScreen: true, foreground: false), PollContext.main);
  });

  test('roundTime', () {
    const ConsultPollPlan p = ConsultPollPlan(fast: <int>[1, 2, 3], slow: <int>[4, 5, 6, 7, 8]);
    expect(p.roundSeconds(requestsPerSecond: 10), 2.0);
    expect(p.roundSeconds(requestsPerSecond: null), isNull);
    const ConsultPollPlan busy = ConsultPollPlan(fast: <int>[1], slow: <int>[], background: <int>[9]);
    expect(busy.roundSeconds(requestsPerSecond: 0.05), isNull);
  });
}
