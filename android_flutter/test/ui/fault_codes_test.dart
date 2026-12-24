import 'package:app/core/interfaces.dart';
import 'package:app/ui/faults/fault_codes_view.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

class _FaultApp extends FakeAppController {
  _FaultApp(this.engine);

  final EngineStatus engine;
  final List<bool> clears = <bool>[];

  @override
  VehicleSnapshot get snapshot =>
      VehicleSnapshot(engine: engine, updated: DateTime(2026));

  @override
  Future<List<DTC>> readDTCs() async =>
      clears.isEmpty ? const <DTC>[DTC('P0171', DTCKind.stored)] : <DTC>[];

  @override
  Future<void> clearDTCs({required bool confirmed}) async =>
      clears.add(confirmed);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('clearing needs the engine-off confirmation',
      (WidgetTester tester) async {
    final _FaultApp app = _FaultApp(EngineStatus.off);
    await tester.pumpWidget(inApp(app, const FaultCodesView()));
    await tester.tap(find.text('Read codes'));
    await _settle(tester);
    expect(find.text('P0171'), findsOneWidget);

    await tester.tap(find.text('Clear codes'));
    await _settle(tester);
    expect(find.text('Clear fault codes?'), findsOneWidget);
    expect(app.clears, isEmpty);

    // Not confirmed yet: the red button does nothing.
    final Finder clear = find.text('Clear codes').last;
    await tester.ensureVisible(clear);
    await tester.pump();
    await tester.tap(clear, warnIfMissed: false);
    await _settle(tester);
    expect(app.clears, isEmpty);
    expect(find.text('Clear fault codes?'), findsOneWidget);

    await tester.ensureVisible(find.text('Engine is off').last);
    await tester.pump();
    await tester.tap(find.text('Engine is off').last);
    await _settle(tester);
    await tester.ensureVisible(clear);
    await tester.pump();
    await tester.tap(clear);
    await _settle(tester);
    expect(app.clears, <bool>[true]);
    expect(find.text('P0171'), findsNothing);
  });

  testWidgets('clearing is off while the engine is not known to be off',
      (WidgetTester tester) async {
    for (final EngineStatus engine in EngineStatus.values) {
      if (engine == EngineStatus.off) continue;
      final _FaultApp app = _FaultApp(engine);
      await tester.pumpWidget(inApp(app, const FaultCodesView()));
      await tester.pump();
      await tester.tap(find.text('Clear codes'), warnIfMissed: false);
      await _settle(tester);
      expect(find.text('Clear fault codes?'), findsNothing);
      expect(app.clears, isEmpty);
    }
  });
}
