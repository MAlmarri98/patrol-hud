// The service around the road data: when the GPS runs, what a fix does, when the digits turn red.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app/app/speed_limit/speed_limit_service.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import '../support/mock_transport_b.dart';

const String _roads = '{"elements":[{"type":"way","id":7,'
    '"tags":{"highway":"primary","maxspeed":"70"},'
    '"geometry":[{"lat":25.0,"lon":55.0},{"lat":25.001,"lon":55.0}]}]}';

class _Rig {
  factory _Rig({int status = 200}) {
    final Directory folder = Directory.systemTemp.createTempSync('speed_limit_service');
    addTearDown(() => folder.deleteSync(recursive: true));
    final FakeLocationSource location = FakeLocationSource();
    final ManualTimeSource time = ManualTimeSource();
    final List<String> requests = <String>[];
    final SpeedLimitService service = SpeedLimitService(
      location: location,
      time: time,
      cacheDirectory: folder,
      httpPost: (Uri url, String body) async {
        requests.add(body);
        return (status: status, body: Uint8List.fromList(utf8.encode(_roads)));
      },
    );
    addTearDown(service.dispose);
    return _Rig._(location, time, requests, service);
  }

  _Rig._(this.location, this.time, this.requests, this.service);

  final FakeLocationSource location;
  final ManualTimeSource time;
  final List<String> requests;
  final SpeedLimitService service;

  void context({bool session = true, bool dashboard = true, bool enabled = true}) =>
      service.setContext(
        sessionRunning: session,
        dashboardVisible: dashboard,
        enabled: enabled,
        toleranceKmh: 5,
        isDemo: false,
      );

  Future<void> listen() async {
    context();
    expect(await waitFor(() => location.events.hasListener), isTrue);
  }

  void fix(double lat, {double kmh = 60}) => location.events.add(PhoneLocation(
        date: time.now(),
        lat: lat,
        lon: 55,
        horizontalAccuracy: 5,
        speedMps: kmh / 3.6,
        speedAccuracy: 0.5,
        courseDegrees: 0,
        courseAccuracy: 5,
      ));

  void vehicle(double kmh, {int times = 3}) {
    for (int i = 0; i < times; i++) {
      service.updateVehicleSpeed(kmh, enabled: true, toleranceKmh: 5);
    }
  }
}

Future<void> _settle() => waitFor(() => false, maxTurns: 50);

void main() {
  test('the location is not asked for until it is needed', () async {
    final _Rig rig = _Rig();
    rig.context(session: false);
    rig.context(dashboard: false);
    rig.context(enabled: false);
    await _settle();
    expect(rig.location.requestCount, 0);
    expect(rig.location.events.hasListener, isFalse);
    expect(rig.service.status.inactiveReason, SpeedLimitInactiveReason.settingOff);

    await rig.listen();
    expect(rig.location.requestCount, 1);
    expect(rig.service.status.lookupActive, isTrue);
  });

  test('Diagnostics alone keeps the lookup on', () async {
    final _Rig rig = _Rig();
    rig.service.setDiagnosticsVisible(
      true,
      sessionRunning: true,
      enabled: true,
      toleranceKmh: 5,
      isDemo: false,
    );
    expect(await waitFor(() => rig.location.events.hasListener), isTrue);
  });

  test('a refused location is reported and asked for once', () async {
    final _Rig rig = _Rig();
    rig.location.answer = LocationPermission.denied;
    rig.context();
    await _settle();
    rig.context();
    await _settle();
    expect(rig.location.requestCount, 1);
    expect(rig.location.events.hasListener, isFalse);
    expect(rig.service.status.inactiveReason, SpeedLimitInactiveReason.locationDenied);
  });

  test('a fix finds the limit, three readings over it turn the digits red', () async {
    final _Rig rig = _Rig();
    await rig.listen();
    rig.fix(25.0005);
    expect(await waitFor(() => rig.service.limitKmh != null), isTrue);
    expect(rig.service.limitKmh, 70);
    expect(rig.service.gpsSpeedKmh, closeTo(60, 0.01));
    expect(rig.requests.length, 1);

    rig.vehicle(75);
    expect(rig.service.isOver, isFalse);
    rig.vehicle(90, times: 2);
    expect(rig.service.isOver, isFalse);
    rig.vehicle(90, times: 1);
    expect(rig.service.isOver, isTrue);
    expect(rig.service.status.speedSource, 'vehicle');
    rig.vehicle(60);
    expect(rig.service.isOver, isFalse);
  });

  test('a move under 10 m is ignored, a longer one needs no new request', () async {
    final _Rig rig = _Rig();
    await rig.listen();
    rig.fix(25.0005);
    expect(await waitFor(() => rig.service.limitKmh != null), isTrue);
    rig.fix(25.00053, kmh: 40);
    await _settle();
    expect(rig.service.gpsSpeedKmh, closeTo(60, 0.01));
    rig.fix(25.0007, kmh: 40);
    await _settle();
    expect(rig.service.gpsSpeedKmh, closeTo(40, 0.01));
    expect(rig.requests.length, 1);
  });

  test('servers that fail are not asked again at the next fix', () async {
    final _Rig rig = _Rig(status: 500);
    await rig.listen();
    rig.fix(25.0005);
    expect(await waitFor(() => rig.service.status.requestOutcome != null), isTrue);
    expect(rig.service.limitKmh, isNull);
    expect(rig.service.status.nextRetryDate, isNotNull);
    final int count = rig.requests.length;
    rig.fix(25.0009);
    await _settle();
    expect(rig.requests.length, count);
  });

  test('the end of the session stops the GPS and clears the limit', () async {
    final _Rig rig = _Rig();
    await rig.listen();
    rig.fix(25.0005);
    expect(await waitFor(() => rig.service.limitKmh != null), isTrue);
    rig.context(session: false);
    expect(rig.location.events.hasListener, isFalse);
    expect(rig.service.limitKmh, isNull);
    expect(rig.service.gpsSpeedKmh, isNull);
    expect(rig.service.status.inactiveReason, SpeedLimitInactiveReason.noSession);
  });
}
