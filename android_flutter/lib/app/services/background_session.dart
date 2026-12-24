// background_session.dart. Keeps the connection alive in the background with a foreground service.
// The native side is BackgroundChannel.kt and ConnectionService.kt.

import 'package:flutter/services.dart';

import '../../core/interfaces.dart';

class InactiveBackgroundSession implements BackgroundSessionControl {
  const InactiveBackgroundSession();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}

class ForegroundServiceSession implements BackgroundSessionControl {
  /// [mayConnect] asks for the Bluetooth permission: Android refuses the service without it.
  ForegroundServiceSession({required this.mayConnect});

  final Future<bool> Function() mayConnect;

  /// Goes up on every start and stop, so a start that still waits for the answer ends quietly.
  int _run = 0;

  static const MethodChannel _methods = MethodChannel('patrolhud/background');

  @override
  Future<void> start() async {
    final run = ++_run;
    if (!await mayConnect() || run != _run) return;
    await _call('start');
  }

  @override
  Future<void> stop() {
    _run += 1;
    return _call('stop');
  }

  static Future<void> _call(String method) async {
    try {
      await _methods.invokeMethod<void>(method);
    } on PlatformException {
      // The app still works while it is open.
    } on MissingPluginException {
      // The app still works while it is open.
    }
  }
}
