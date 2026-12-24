import 'package:app/core/interfaces.dart';
import 'package:app/ui/diagnostics/diagnostics_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import 'ui_harness.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 1, 2, 3, 4, 5);

  testWidgets('an empty log says so', (WidgetTester tester) async {
    await tester.pumpWidget(inApp(FakeAppController(), const LogView()));
    expect(find.text('No log entries yet'), findsOneWidget);
  });

  testWidgets('Share log sends every entry', (WidgetTester tester) async {
    final FakeShareService share = FakeShareService();
    await tester.pumpWidget(
      inApp(
        FakeAppController(
          share: share,
          log: <LogEntry>[
            LogEntry(now, LogLevel.info, LogCategory.elm, 'ATZ'),
            LogEntry(now, LogLevel.error, LogCategory.transport, 'link lost'),
          ],
        ),
        const LogView(),
      ),
    );
    await tester.tap(find.text('Share log'));
    await tester.pump();
    expect(share.shared, hasLength(1));
    expect(share.shared.single.text, contains('info elm ATZ'));
    expect(share.shared.single.text, contains('error transport link lost'));
  });

  test('speed limit lines without data', () {
    final Map<String, String> lines = <String, String>{
      for (final (String label, String value) in speedLimitStatusLines(
        const SpeedLimitStatus(
          inactiveReason: SpeedLimitInactiveReason.noSession,
        ),
        now,
      ))
        label: value,
    };
    expect(lines['Feature'], 'On, tolerance 5 km/h');
    expect(lines['Lookup'], 'Inactive (no session running)');
    expect(lines['Overpass request'], 'none yet');
    expect(lines['Current limit'], 'unknown');
    expect(lines['Over limit'], 'No');
  });
}
