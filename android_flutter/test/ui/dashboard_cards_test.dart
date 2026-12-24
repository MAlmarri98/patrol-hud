import 'package:app/core/interfaces.dart';
import 'package:app/core/vehicle/fuel_economy.dart';
import 'package:app/ui/dashboard/connection_banner.dart';
import 'package:app/ui/dashboard/fuel_economy_card.dart';
import 'package:app/ui/dashboard/fuel_range_card.dart';
import 'package:app/ui/kit/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

/// A full tank on a standard OBD-II car; [consult] makes the estimates valid.
class _FuelController extends FakeAppController {
  _FuelController({required this.consult});

  final bool consult;

  @override
  AppSettings get settings =>
      super.settings.copyWith(transport: const BluetoothTransport());

  @override
  final FuelView fuel = FuelTracker();

  @override
  FuelTank get fuelTank => const FuelTank(litersAtRefuel: 100);

  @override
  bool get hasSession => true;

  @override
  bool get isConsultSession => consult;
}

Widget _page(Widget child) =>
    Scaffold(body: SingleChildScrollView(child: child));

void main() {
  testWidgets('ConnectionBanner shows the last error on a second line',
      (WidgetTester tester) async {
    await tester.pumpWidget(inApp(
      FakeAppController(),
      _page(const ConnectionBanner(
        state: SessionIdle(),
        isDemo: false,
        lastError: 'No answer from the ECU',
      )),
    ));
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('No answer from the ECU'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('No answer from the ECU')).dy,
      greaterThan(tester.getTopLeft(find.text('Not connected')).dy),
    );
  });

  testWidgets('fuel economy shows -- while the estimates are not valid',
      (WidgetTester tester) async {
    await tester.pumpWidget(inApp(
      _FuelController(consult: false),
      _page(const FuelEconomyCard()),
    ));
    expect(find.text('--'), findsNWidgets(2));
  });

  testWidgets('fuel range shows -- while the estimates are not valid',
      (WidgetTester tester) async {
    await tester.pumpWidget(inApp(
      _FuelController(consult: false),
      _page(const FuelRangeCard()),
    ));
    expect(find.text('--'), findsWidgets);
    expect(find.textContaining('\u2248'), findsNothing);
  });

  testWidgets('fuel range shows the distance when the estimates are valid',
      (WidgetTester tester) async {
    await tester.pumpWidget(inApp(
      _FuelController(consult: true),
      _page(const FuelRangeCard()),
    ));
    // Range and liters left.
    expect(find.textContaining('\u2248'), findsNWidgets(2));
  });
}
