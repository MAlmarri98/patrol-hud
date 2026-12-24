// screen_channel.dart. Keep the screen on, the screen direction, and leaving to the home screen.
// The native side is ScreenChannel.kt.

import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/interfaces.dart';

class ScreenChannel implements ScreenAwakeControl, ScreenRotation {
  ScreenChannel();

  static const MethodChannel _methods = MethodChannel('patrolhud/screen');
  static const EventChannel _events = EventChannel('patrolhud/screen/events');

  final StreamController<ScreenOrientation> _changes =
      StreamController<ScreenOrientation>.broadcast();
  StreamSubscription<Object?>? _subscription;
  ScreenOrientation _actual = ScreenOrientation.portrait;

  /// Reads the direction once and follows it from then on. Never throws.
  Future<void> begin() async {
    _subscription ??= _events.receiveBroadcastStream().listen(
          _onName,
          onError: (Object _) {},
        );
    try {
      _onName(await _methods.invokeMethod<String>('actual'));
    } on PlatformException {
      // Stays upright.
    } on MissingPluginException {
      // Stays upright.
    }
  }

  /// Shows the home screen and keeps the app and its session running. Never throws.
  static Future<void> moveToBack() async {
    try {
      await _methods.invokeMethod<bool>('moveToBack');
    } on PlatformException {
      // The app stays in front.
    } on MissingPluginException {
      // The app stays in front.
    }
  }

  void _onName(Object? name) {
    final next = switch (name) {
      'portrait' => ScreenOrientation.portrait,
      'landscapeLeft' => ScreenOrientation.landscapeLeft,
      'landscapeRight' => ScreenOrientation.landscapeRight,
      _ => null,
    };
    if (next == null || next == _actual) return;
    _actual = next;
    _changes.add(next);
  }

  static String _nameOf(ScreenOrientation orientation) =>
      switch (orientation.side) {
        null => 'portrait',
        ScreenSide.left => 'landscapeLeft',
        ScreenSide.right => 'landscapeRight',
      };

  @override
  ScreenOrientation get actual => _actual;

  @override
  Stream<ScreenOrientation> get changes => _changes.stream;

  @override
  Future<void> setAllowed(Set<ScreenOrientation> allowed) =>
      _methods.invokeMethod<void>('setAllowed', <String, Object?>{
        'names': <String>[for (final item in allowed) _nameOf(item)],
      });

  @override
  Future<void> setAwake(bool on) =>
      _methods.invokeMethod<void>('setAwake', <String, Object?>{'on': on});
}
