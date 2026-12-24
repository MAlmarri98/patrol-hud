import 'dart:async';

import 'package:app/app/services/background_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/drain.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('patrolhud/background');
  late List<String> calls;

  setUp(() {
    calls = <String>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c.method);
      return null;
    });
  });
  tearDown(() =>
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

  test('starts the service only after the Bluetooth grant', () async {
    final answer = Completer<bool>();
    final session = ForegroundServiceSession(mayConnect: () => answer.future);
    final started = session.start();
    await drain();
    expect(calls, isEmpty);
    answer.complete(true);
    await started;
    expect(calls, <String>['start']);
  });

  test('does not start the service after a refusal', () async {
    final session = ForegroundServiceSession(mayConnect: () async => false);
    await session.start();
    expect(calls, isEmpty);
  });

  test('a stop during the question wins', () async {
    final answer = Completer<bool>();
    final session = ForegroundServiceSession(mayConnect: () => answer.future);
    final started = session.start();
    await session.stop();
    answer.complete(true);
    await started;
    expect(calls, <String>['stop']);
  });
}
