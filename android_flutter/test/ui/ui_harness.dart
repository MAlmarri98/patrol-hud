import 'package:app/app/app_scope.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/ui/kit/material.dart';

import '../support/fake_services.dart';

/// Only what the settings and diagnostics screens touch. Anything else throws.
class FakeAppController implements AppController {
  FakeAppController({
    FakeAdapterScanner? scanner,
    FakeShareService? share,
    this.log = const <LogEntry>[],
  })  : scanner = scanner ?? FakeAdapterScanner(),
        services = fakeServices(share: share);

  final List<void Function()> _listeners = <void Function()>[];

  @override
  final FakeAdapterScanner scanner;

  @override
  final AppServices services;

  @override
  final List<LogEntry> log;

  AppSettings _settings = plainSettings;

  @override
  AppSettings get settings => _settings;

  @override
  set settings(AppSettings value) {
    _settings = value;
    for (final void Function() l in List<void Function()>.of(_listeners)) {
      l();
    }
  }

  @override
  Diagnostics get diagnostics => const Diagnostics(adapterName: 'OBDII');

  @override
  SessionState get sessionState => const SessionIdle();

  @override
  void startSession() {}

  @override
  void stopSession() {}

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);

  @override
  Object? noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

Widget inApp(AppController controller, Widget child) => AppScope(
      controller: controller,
      child: MaterialApp(home: child),
    );
