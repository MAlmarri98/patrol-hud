// What AppModel connects: acceleration test, refuelling, speed limit, fault codes.

import 'package:app/app/app_model.dart';
import 'package:app/core/elm/consult_ii_live.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import '../support/mock_transport_b.dart';

/// A CAN car whose speed and RPM the test sets.
class _Car implements TransportFactory {
  final List<MockTransport> links = <MockTransport>[];
  int Function() speed = () => 0;
  int rpm = 800;

  List<String> get sent => <String>[for (final MockTransport link in links) ...link.sent];

  Iterable<String> get requests => sent.where((String command) => !command.startsWith('AT'));

  static String _hex(int value, int digits) =>
      value.toRadixString(16).toUpperCase().padLeft(digits, '0');

  List<List<int>>? _answer(String command) {
    if (command.startsWith('010C')) {
      final String raw = _hex(rpm * 4, 4);
      return MockTransport.reply('41 0C ${raw.substring(0, 2)} ${raw.substring(2)}');
    }
    if (command.startsWith('010D')) return MockTransport.reply('41 0D ${_hex(speed(), 2)}');
    if (command.startsWith('0105')) return MockTransport.reply('41 05 69');
    return MockTransport.reply(switch (command) {
      'ATZ' => 'ELM327 v1.5',
      'ATDPN' => 'A6',
      'ATRV' => '12.6V',
      ConsultIISession.startRequest => 'BUS INIT: ERROR',
      '0100' => '41 00 BE 1F A8 13',
      '0120' => '41 20 00 00 00 00',
      '04' => '44',
      _ => command.startsWith('AT') ? 'OK' : 'NO DATA',
    });
  }

  @override
  OBDTransport create(
    AdapterRecord? adapter, {
    required void Function(AdapterRecord resolved) onResolved,
  }) {
    final MockTransport link = MockTransport(_answer);
    links.add(link);
    return link;
  }
}

class _Rig {
  factory _Rig({bool demo = false}) {
    final ManualTimeSource time = ManualTimeSource();
    final _Car car = _Car();
    final FakeAccelerationRunStore runs = FakeAccelerationRunStore();
    final FakeLocationSource location = FakeLocationSource();
    final AppModel model = AppModel(
      fakeServices(time: time, transports: car, accelerationRuns: runs, location: location),
      settings: plainSettings.copyWith(
        transport: demo ? const DemoTransport(Scenario.driving) : const BluetoothTransport(),
        vehicleProtocol: VehicleProtocol.standardOBD2,
      ),
    );
    addTearDown(model.dispose);
    return _Rig._(time, car, runs, location, model);
  }

  _Rig._(this.time, this.car, this.runs, this.location, this.model);

  final ManualTimeSource time;
  final _Car car;
  final FakeAccelerationRunStore runs;
  final FakeLocationSource location;
  final AppModel model;

  AccelerationPhase? get phase => model.acceleration?.phase;

  Future<bool> until(bool Function() condition) => waitFor(condition, time: time);

  Future<void> start() async {
    model.startSession();
    expect(
      await until(() =>
          model.sessionState is SessionPolling &&
          model.snapshot.standard(MetricID.rpm).value != null),
      isTrue,
    );
  }

  /// The kind of the refusal, null when the codes were cleared.
  Future<ClearDTCErrorKind?> clear({required bool confirmed}) async {
    bool done = false;
    ClearDTCErrorKind? refusal;
    final Future<void> work = model.clearDTCs(confirmed: confirmed).then<void>(
      (_) => done = true,
      onError: (Object error) {
        done = true;
        if (error is! ClearDTCError) fail('$error');
        refusal = error.kind;
      },
    );
    expect(await until(() => done), isTrue);
    await work;
    return refusal;
  }
}

void main() {
  group('acceleration test', () {
    test('needs a running session', () {
      final _Rig rig = _Rig();
      rig.model.startAccelerationTest();
      expect(rig.model.acceleration, isNull);
    });

    test('a run is timed, saved, and reads only speed and coolant', () async {
      final _Rig rig = _Rig();
      await rig.start();
      rig.model.startAccelerationTest();
      expect(await rig.until(() => rig.phase == AccelerationPhase.ready), isTrue);
      expect(rig.location.events.hasListener, isTrue);

      // 20 km/h more each second up to 130, then braking.
      final int before = rig.car.requests.length;
      final DateTime go = rig.time.now();
      rig.car.speed = () {
        final double seconds = rig.time.now().difference(go).inMilliseconds / 1000;
        return seconds < 6.5 ? (seconds * 20).round() : 60;
      };
      expect(await rig.until(() => rig.phase == AccelerationPhase.running), isTrue);
      expect(await rig.until(() => (rig.model.acceleration?.speedKmh ?? 0) > 110), isTrue);
      for (final String command in rig.car.requests.skip(before)) {
        expect(command.startsWith('010D') || command.startsWith('0105'), isTrue, reason: command);
      }
      expect(await rig.until(() => rig.phase == AccelerationPhase.finished), isTrue);
      expect(rig.location.events.hasListener, isFalse);

      expect(await rig.until(() => rig.model.accelerationHistory.isNotEmpty), isTrue);
      final AccelerationRun run = rig.runs.runs.values.single;
      expect(run.source, AccelerationSource.car);
      expect(run.results.zeroTo100, closeTo(5, 1));

      // Normal polling again.
      final int after = rig.car.requests.length;
      expect(
        await rig.until(() =>
            rig.car.requests.skip(after).any((String command) => command.startsWith('010C'))),
        isTrue,
      );
    });

    test('Stop cancels, the end of the session loses the signal, nothing is saved', () async {
      final _Rig rig = _Rig();
      await rig.start();
      rig.model.startAccelerationTest();
      rig.model.stopAccelerationTest();
      expect(rig.phase, AccelerationPhase.cancelled);
      expect(rig.model.acceleration?.cancelReason, AccelerationCancelReason.user);

      rig.model.startAccelerationTest();
      expect(rig.phase, AccelerationPhase.armed);
      rig.model.stopSession();
      expect(rig.phase, AccelerationPhase.cancelled);
      expect(rig.model.acceleration?.cancelReason, AccelerationCancelReason.signalLost);
      expect(rig.runs.runs, isEmpty);
    });

    test('a demo test does not use the GPS', () async {
      final _Rig rig = _Rig(demo: true);
      await rig.start();
      rig.model.startAccelerationTest();
      expect(rig.phase, AccelerationPhase.armed);
      await waitFor(() => false, maxTurns: 50);
      expect(rig.location.requestCount, 0);
      expect(rig.location.events.hasListener, isFalse);
    });
  });

  test('a fill-up is saved for the car, not for the demo', () {
    final _Rig car = _Rig();
    car.model.refuel(liters: 60, full: true);
    expect(car.model.fuelTank.remainingLiters, isNotNull);
    expect(car.model.settings.fuelTank, car.model.fuelTank);

    final _Rig demo = _Rig(demo: true);
    demo.model.refuel(liters: 60, full: true);
    expect(demo.model.fuelTank.remainingLiters, isNotNull);
    expect(demo.model.settings.fuelTank, const FuelTank());
  });

  test('the speed limit is compared with the car speed', () async {
    final _Rig rig = _Rig();
    rig.car.speed = () => 80;
    await rig.start();
    expect(await rig.until(() => rig.model.speedLimit.status.speedSource == 'vehicle'), isTrue);
    expect(rig.model.speedLimit.status.speedKmh, 80);
    expect(rig.model.speedLimit.isOver, isFalse);
    expect(rig.location.requestCount, 0);
  });

  group('clearing fault codes', () {
    test('refused without a session', () async {
      expect(await _Rig().clear(confirmed: true), ClearDTCErrorKind.engineStateUnknown);
    });

    test('refused while the engine runs and without the confirmation', () async {
      final _Rig rig = _Rig();
      await rig.start();
      expect(await rig.clear(confirmed: true), ClearDTCErrorKind.engineRunning);
      rig.car.rpm = 0;
      expect(await rig.clear(confirmed: false), ClearDTCErrorKind.notConfirmed);
      expect(rig.car.requests.where((String command) => command.startsWith('04')), isEmpty);
    });

    test('sent once with the engine off and confirmed', () async {
      final _Rig rig = _Rig();
      rig.car.rpm = 0;
      await rig.start();
      expect(await rig.clear(confirmed: true), isNull);
      expect(rig.car.requests.where((String command) => command.startsWith('04')).length, 1);
    });
  });
}
