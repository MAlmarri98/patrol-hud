import 'package:app/core/interfaces.dart';
import 'package:app/ui/settings/adapter_picker_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import 'ui_harness.dart';

void main() {
  testWidgets('a refused permission shows the way to the app settings',
      (WidgetTester tester) async {
    final FakeAdapterScanner scanner = FakeAdapterScanner()
      ..problem = TransportUnavailable.unauthorized;
    await tester.pumpWidget(
      inApp(FakeAppController(scanner: scanner), const AdapterPickerView()),
    );
    await tester.pump();
    expect(find.text('Open app settings'), findsOneWidget);
    expect(scanner.startCount, 1);
  });

  testWidgets('Android 7 to 11 is told about Location',
      (WidgetTester tester) async {
    final FakeAdapterScanner scanner = FakeAdapterScanner()
      ..scanNeedsLocation = true
      ..problem = TransportUnavailable.unauthorized;
    await tester.pumpWidget(
      inApp(FakeAppController(scanner: scanner), const AdapterPickerView()),
    );
    await tester.pump();
    expect(find.textContaining('Location permission is needed'), findsOneWidget);
    expect(find.textContaining('Location must be on'), findsOneWidget);
  });

  testWidgets('Android 12 and newer has no Location hint',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      inApp(FakeAppController(), const AdapterPickerView()),
    );
    await tester.pump();
    expect(find.textContaining('Location'), findsNothing);
  });

  testWidgets('choosing an adapter remembers it', (WidgetTester tester) async {
    final FakeAdapterScanner scanner = FakeAdapterScanner()
      ..adapters = const <DiscoveredAdapter>[
        DiscoveredAdapter(
          id: '00:00:00:00:00:01',
          name: 'OBDII',
          kind: AdapterKind.ble,
        ),
      ];
    final FakeAppController app = FakeAppController(scanner: scanner);
    await tester.pumpWidget(inApp(app, const AdapterPickerView()));
    await tester.pump();
    await tester.tap(find.text('OBDII'));
    await tester.pump();
    expect(app.settings.adapter?.id, '00:00:00:00:00:01');
  });
}
