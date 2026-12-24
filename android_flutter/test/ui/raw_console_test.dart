import 'package:app/ui/console/raw_console_view.dart';
import 'package:app/ui/kit/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

class _ConsoleApp extends FakeAppController {
  final List<String> sent = <String>[];
  final List<bool> modes = <bool>[];

  @override
  void setConsoleMode(bool on) => modes.add(on);

  @override
  Future<String> sendRaw(String text) async {
    sent.add(text);
    return '41 00 BE 3E B8 13';
  }
}

Future<void> _send(WidgetTester tester, String command) async {
  await tester.enterText(find.byType(TextField), command);
  await tester.pump();
  await tester.tap(find.text('Send'));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('forbidden commands never reach the car',
      (WidgetTester tester) async {
    final _ConsoleApp app = _ConsoleApp();
    await tester.pumpWidget(inApp(app, const RawConsoleView()));
    await tester.pump();

    await _send(tester, '2E0100');
    expect(find.text('! Blocked: service 2E can write to the car.'),
        findsOneWidget);
    await _send(tester, '04');
    expect(find.text('! Blocked: use Fault Codes to clear codes.'),
        findsOneWidget);
    await _send(tester, 'ATPPFFON');
    expect(find.text('! Blocked: ATPPFFON is not allowed here.'),
        findsOneWidget);
    await _send(tester, 'hello');
    expect(find.text('! Rejected: not a valid command.'), findsOneWidget);
    expect(app.sent, isEmpty);
  });

  testWidgets('a read command is sent and console mode ends with the page',
      (WidgetTester tester) async {
    final _ConsoleApp app = _ConsoleApp();
    await tester.pumpWidget(inApp(app, const RawConsoleView()));
    await tester.pump();
    await _send(tester, '0100');
    expect(app.sent, <String>['0100']);
    expect(find.text('41 00 BE 3E B8 13'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(app.modes, <bool>[true, false]);
  });
}
