import 'package:app/app/app_model.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/ui/dashboard/pages/graph_widget.dart';
import 'package:app/ui/dashboard/pages/widget_card.dart';
import 'package:app/ui/dashboard/pages/widget_styles.dart';
import 'package:app/ui/kit/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import 'dashboard_test_support.dart';

const List<DashboardWidget> _widgets = <DashboardWidget>[
  DashboardWidget(
    id: 'number',
    source: MetricSource(StandardMetric(MetricID.speed)),
  ),
  DashboardWidget(
    id: 'bar',
    source: MetricSource(StandardMetric(MetricID.throttle)),
    style: WidgetStyle.bar,
  ),
  DashboardWidget(
    id: 'gauge',
    source: MetricSource(StandardMetric(MetricID.coolant)),
    style: WidgetStyle.gauge,
  ),
  DashboardWidget(
    id: 'graph',
    source: MetricSource(StandardMetric(MetricID.voltage)),
    style: WidgetStyle.graph,
    size: WidgetSize.full,
  ),
];

void main() {
  setUpAll(loadAppFonts);

  for (final Size size in const <Size>[Size(412, 915), Size(844, 390)]) {
    testWidgets(
        'page 2 shows every widget style at '
        '${size.width.round()}x${size.height.round()}',
        (WidgetTester tester) async {
      setScreen(tester, size);
      final AppSettings settings = plainSettings.copyWith(
        extraPages: const <DashboardPage>[
          DashboardPage(id: 'extra', widgets: _widgets),
        ],
      );
      final FakePreferenceStorage preferences = FakePreferenceStorage()
        ..write(PreferenceKeys.lastPage, DashboardPageID.extra.name);
      await withDashboard(tester,
          settings: settings,
          preferences: preferences, check: (AppModel app) async {
        expect(app.extraPage?.widgets, hasLength(4));
        expect(find.byType(WidgetCard, skipOffstage: false), findsNWidgets(4));
        for (final Type type in const <Type>[
          NumberWidget,
          BarWidget,
          GaugeWidget,
          GraphWidget,
        ]) {
          expect(find.byType(type, skipOffstage: false), findsOneWidget,
              reason: '$type');
        }
        // The page opened last time is on screen.
        expect(
            (Offset.zero & size)
                .contains(tester.getCenter(find.byType(NumberWidget))),
            isTrue);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
