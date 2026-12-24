// location_source.dart. GPS of the phone, on only while somebody listens. One instance is shared.

import 'dart:async';

import 'package:geolocator/geolocator.dart' as geo;

import '../../core/interfaces.dart';
import 'permission_gate.dart';

class InactiveLocationSource implements LocationSource {
  const InactiveLocationSource();

  @override
  Future<LocationPermission> permission() async => LocationPermission.denied;

  @override
  Future<LocationPermission> request() async => LocationPermission.denied;

  @override
  Stream<PhoneLocation> get fixes => const Stream<PhoneLocation>.empty();
}

class GeolocatorLocationSource implements LocationSource {
  /// [sdk] is the Android API level, 0 when it is not known.
  GeolocatorLocationSource({this.sdk = 0}) {
    _fixes = StreamController<PhoneLocation>.broadcast(
      onListen: _subscribe,
      onCancel: _unsubscribe,
    );
  }

  final int sdk;

  static const Duration _retryAfter = Duration(seconds: 5);

  /// Retries with the location switch on all the time, before the stream is opened again.
  static const int _maxWaits = 6;

  late final StreamController<PhoneLocation> _fixes;
  StreamSubscription<geo.Position>? _subscription;
  Timer? _retry;
  bool _wasOff = false;
  int _waits = 0;

  /// Android reports "denied" both before the question and after a no.
  bool _asked = false;
  Future<LocationPermission>? _request;

  @override
  Stream<PhoneLocation> get fixes => _fixes.stream;

  @override
  Future<LocationPermission> permission() async {
    try {
      return _answer(await geo.Geolocator.checkPermission());
    } on Exception {
      return LocationPermission.denied;
    }
  }

  @override
  Future<LocationPermission> request() {
    final running = _request;
    if (running != null) return running;
    final next = PermissionGate.run(_ask).whenComplete(() => _request = null);
    return _request = next;
  }

  Future<LocationPermission> _ask() async {
    try {
      final answer = await geo.Geolocator.requestPermission();
      _asked = true;
      return _answer(answer);
    } on Exception {
      return permission();
    }
  }

  LocationPermission _answer(geo.LocationPermission value) => switch (value) {
        geo.LocationPermission.whileInUse ||
        geo.LocationPermission.always =>
          LocationPermission.granted,
        geo.LocationPermission.deniedForever => LocationPermission.denied,
        geo.LocationPermission.denied ||
        geo.LocationPermission.unableToDetermine =>
          _asked ? LocationPermission.denied : LocationPermission.notAsked,
      };

  void _subscribe() {
    _retry?.cancel();
    _retry = null;
    _subscription ??= geo.Geolocator.getPositionStream(
      locationSettings: geo.AndroidSettings(
        accuracy: geo.LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        // Height above the sea, as on the iPhone.
        useMSLAltitude: true,
      ),
    ).listen(
      (position) => _fixes.add(phoneLocationOf(position, sdk: sdk)),
      onError: (Object _) => _restartLater(),
      onDone: _restartLater,
    );
  }

  void _unsubscribe() {
    _retry?.cancel();
    _retry = null;
    final old = _subscription;
    _subscription = null;
    if (old != null) unawaited(old.cancel().catchError((Object _) {}));
  }

  /// The stream ends when location is switched off. It is opened again when it is back on, not
  /// sooner: opening it makes Android show its "turn on location" window.
  void _restartLater() {
    if (_retry != null) return;
    _unsubscribe();
    if (!_fixes.hasListener) return;
    _wasOff = false;
    _waits = 0;
    _retry = Timer.periodic(_retryAfter, (timer) => unawaited(_check(timer)));
  }

  Future<void> _check(Timer timer) async {
    bool isOn;
    try {
      isOn = await geo.Geolocator.isLocationServiceEnabled();
    } on Exception {
      isOn = false;
    }
    if (!timer.isActive || !identical(timer, _retry)) return;
    if (!isOn) {
      _wasOff = true;
      return;
    }
    _waits += 1;
    if (_wasOff || _waits >= _maxWaits) _subscribe();
  }
}

/// Android gives 0 for an accuracy it does not know; the value itself is then invalid too. Before
/// API 26 Android has no accuracy for speed and course at all, so there the 0 is accepted.
PhoneLocation phoneLocationOf(geo.Position p, {int sdk = 0}) {
  final hasNoAccuracy = sdk > 0 && sdk < 26;
  double known(double accuracy) => accuracy > 0 ? accuracy : -1;
  final speedAccuracy = hasNoAccuracy ? 0.0 : known(p.speedAccuracy);
  // A course of exactly 0 is what the plugin gives when there is none, as when standing still.
  final courseAccuracy =
      hasNoAccuracy && p.heading != 0 ? 0.0 : known(p.headingAccuracy);
  return PhoneLocation(
    date: p.timestamp,
    lat: p.latitude,
    lon: p.longitude,
    horizontalAccuracy: known(p.accuracy),
    speedMps: speedAccuracy < 0 ? -1 : p.speed,
    speedAccuracy: speedAccuracy,
    courseDegrees: courseAccuracy < 0 ? -1 : p.heading,
    courseAccuracy: courseAccuracy,
    altitudeMeters: p.altitude,
    verticalAccuracy: known(p.altitudeAccuracy),
  );
}
