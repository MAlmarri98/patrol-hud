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
  const ForegroundServiceSession();

  static const MethodChannel _methods = MethodChannel('patrolhud/background');

  @override
  Future<void> start() => _call('start');

  @override
  Future<void> stop() => _call('stop');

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
