import 'package:app/app/app_model.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:app/ui/app_tab.dart';
import 'package:app/ui/dashboard/dashboard_view.dart';
import 'package:app/ui/kit/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import 'ui_harness.dart';

/// The default test font is much wider than the app fonts, so layouts are
/// checked with the real ones.
Future<void> loadAppFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await (FontLoader('Inter')..addFont(rootBundle.load('assets/fonts/Inter.ttf')))
      .load();
  await (FontLoader('RobotoFlex')
        ..addFont(rootBundle.load('assets/fonts/RobotoFlex.ttf')))
      .load();
}

void setScreen(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// Shows the real dashboard, runs [check], then removes it so that no timer is
/// left when the test body ends.
Future<void> withDashboard(
  WidgetTester tester, {
  AppSettings settings = plainSettings,
  FakePreferenceStorage? preferences,
  required Future<void> Function(AppModel app) check,
}) async {
  final AppModel app = AppModel(
    fakeServices(
      time: ManualTimeSource(),
      preferences: preferences ?? FakePreferenceStorage(),
    ),
    settings: settings,
  );
  await tester.pumpWidget(
    inApp(
      app,
      Scaffold(body: DashboardView(openTab: (AppTab _) {})),
    ),
  );
  await pumpFor(tester, const Duration(seconds: 2));
  await check(app);
  await tester.pumpWidget(const SizedBox.shrink());
  app.dispose();
  await tester.pump(const Duration(seconds: 1));
}

/// Fixed frames: live widgets may keep asking for frames, so pumpAndSettle
/// could wait for ever.
Future<void> pumpFor(WidgetTester tester, Duration time) async {
  const Duration step = Duration(milliseconds: 50);
  for (Duration done = Duration.zero; done < time; done += step) {
    await tester.pump(step);
  }
}
