// compass_source.dart. Heading of the phone. The native side is CompassChannel.kt.

import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/interfaces.dart';

class InactiveCompassSource implements CompassSource {
  const InactiveCompassSource();

  @override
  Stream<PhoneCompass> get headings => const Stream<PhoneCompass>.empty();

  @override
  void updateLocation(PhoneLocation location) {}
}

class ChannelCompassSource implements CompassSource {
  ChannelCompassSource();

  static const MethodChannel _methods = MethodChannel('patrolhud/compass');
  static const EventChannel _events = EventChannel('patrolhud/compass/events');

  /// True north differs from magnetic north by the place; a finer place changes nothing.
  static const double _minMoveDegrees = 0.05;

  PhoneLocation? _sent;

  /// The native side already turns the heading with the screen, and gives the direction the phone
  /// looks at from behind, or its top edge when it lies flat.
  @override
  Stream<PhoneCompass> get headings => _native.expand(_parse);

  /// Starts the sensor with the first listener and stops it with the last.
  final Stream<Object?> _native = _events.receiveBroadcastStream();

  static Iterable<PhoneCompass> _parse(Object? event) {
    if (event is! Map<Object?, Object?>) return const <PhoneCompass>[];
    final heading = event['trueHeading'];
    final accuracy = event['accuracy'];
    if (heading is! num || accuracy is! num) return const <PhoneCompass>[];
    return <PhoneCompass>[
      PhoneCompass(
        date: DateTime.now(),
        trueHeading: heading.toDouble(),
        accuracy: accuracy.toDouble(),
      ),
    ];
  }

  @override
  void updateLocation(PhoneLocation location) {
    if (location.horizontalAccuracy < 0) return;
    final sent = _sent;
    if (sent != null &&
        (sent.lat - location.lat).abs() < _minMoveDegrees &&
        (sent.lon - location.lon).abs() < _minMoveDegrees) {
      return;
    }
    _sent = location;
    unawaited(_send(location));
  }

  Future<void> _send(PhoneLocation location) async {
    try {
      await _methods.invokeMethod<void>('setLocation', <String, Object?>{
        'lat': location.lat,
        'lon': location.lon,
        'altitude': location.altitudeMeters,
      });
    } on PlatformException {
      _sent = null;
    } on MissingPluginException {
      _sent = null;
    }
  }
}
