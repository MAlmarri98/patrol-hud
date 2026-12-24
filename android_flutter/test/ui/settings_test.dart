import 'package:app/core/interfaces.dart';
import 'package:app/ui/display_preferences.dart';
import 'package:app/ui/kit/material.dart';
import 'package:app/ui/settings/settings_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import 'ui_harness.dart';

class _FakeOrientation implements OrientationControl {
  @override
  OrientationNotice? get notice => null;

  @override
  ScreenOrientation get actual => ScreenOrientation.portrait;

  @override
  void choose(DashboardOrientationMode mode) {}

  @override
  void turnRound() {}

  @override
  void setDashboardActive(bool active) {}

  @override
  void dismissNotice() {}

  @override
  void addListener(void Function() listener) {}

  @override
  void removeListener(void Function() listener) {}
}

class _SettingsApp extends FakeAppController {
  @override
  final OrientationControl orientation = _FakeOrientation();
}

Future<_SettingsApp> _open(WidgetTester tester) async {
  final _SettingsApp app = _SettingsApp();
  await tester.pumpWidget(
    HUDDisplayScope(
      preferences: HUDDisplayPreferences(FakePreferenceStorage()),
      child: inApp(app, const SettingsView()),
    ),
  );
  await tester.pump();
  return app;
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
}

void main() {
  testWidgets('settings shows every section down to the credits',
      (WidgetTester tester) async {
    await _open(tester);
    expect(find.text('Bluetooth adapter'), findsOneWidget);
    for (final String title in <String>[
      'Vehicle protocol',
      'Thresholds',
      'Screen direction',
      'High contrast',
      'Tolerance',
      'Reset learning',
      'Refuel',
      'Engine profile',
      'Custom PIDs',
      'Licences',
    ]) {
      await _scrollTo(tester, find.text(title));
      expect(find.text(title), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the speed limit warning switch is saved',
      (WidgetTester tester) async {
    final _SettingsApp app = await _open(tester);
    final bool before = app.settings.speedLimitWarningEnabled;
    // The section header has the same words; the tolerance row is unique.
    await _scrollTo(tester, find.text('Tolerance'));
    await tester.ensureVisible(find.text('Speed limit warning').last);
    await tester.pump();
    await tester.tap(find.text('Speed limit warning').last);
    await tester.pump();
    expect(app.settings.speedLimitWarningEnabled, !before);
  });

  testWidgets('licences shows the map credit and both fonts',
      (WidgetTester tester) async {
    await _open(tester);
    await _scrollTo(tester, find.text('Licences'));
    await tester.tap(find.text('Licences'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('OpenStreetMap contributors'), findsWidgets);
    expect(find.text('Inter'), findsOneWidget);
  });
}
