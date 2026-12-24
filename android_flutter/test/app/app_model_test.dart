// Protocol selection on Android: Consult II first, then standard OBD-II, never an endless wait.

import 'package:app/app/app_model.dart';
import 'package:app/core/elm/consult_ii_metrics.dart';
import 'package:app/core/elm/consult_ii_live.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/consult_replies.dart';
import '../support/fake_services.dart';
import '../support/mock_transport_b.dart';

/// One new link per attempt, all to the same car.
class _CarFactory implements TransportFactory {
  _CarFactory(this.responder);

  final MockResponder responder;
  final List<MockTransport> links = <MockTransport>[];

  List<String> get sent => <String>[for (final MockTransport link in links) ...link.sent];

  @override
  OBDTransport create(
    AdapterRecord? adapter, {
    required void Function(AdapterRecord resolved) onResolved,
  }) {
    final MockTransport link = MockTransport(responder);
    links.add(link);
    return link;
  }
}

List<List<int>>? _consultCar(String command) {
  if (command == 'ATZ') return MockTransport.reply('ELM327 v2.3');
  if (command.startsWith('AT')) return MockTransport.reply('OK');
  if (command == ConsultIISession.startRequest) {
    return MockTransport.reply('BUS INIT: OK\r85FC10621201006A70');
  }
  return MockTransport.reply(consultReplies[command] ?? consultGenericReply(command));
}

List<List<int>>? _canCar(String command) => MockTransport.reply(switch (command) {
      'ATZ' => 'ELM327 v1.5',
      'ATDPN' => 'A6',
      'ATRV' => '12.6V',
      ConsultIISession.startRequest => 'BUS INIT: ERROR',
      '0100' => '41 00 BE 1F A8 13',
      '0120' => '41 20 00 00 00 00',
      '010C' => '41 0C 1A F8',
      '010D' => '41 0D 32',
      '0105' => '41 05 69',
      '0110' => '41 10 05 00',
      _ => command.startsWith('AT') ? 'OK' : 'NO DATA',
    });

List<List<int>>? _silentCar(String command) {
  if (command == 'ATZ') return MockTransport.reply('ELM327 v1.5');
  if (command.startsWith('AT')) return MockTransport.reply('OK');
  if (command == ConsultIISession.startRequest) return MockTransport.reply('BUS INIT: ERROR');
  return MockTransport.reply('UNABLE TO CONNECT');
}

class _Rig {
  factory _Rig(MockResponder responder, {VehicleProtocol protocol = VehicleProtocol.nissanConsultII}) {
    final ManualTimeSource time = ManualTimeSource();
    final _CarFactory cars = _CarFactory(responder);
    final FakeBackgroundSession background = FakeBackgroundSession();
    final AppModel model = AppModel(
      fakeServices(time: time, transports: cars, background: background),
      settings: plainSettings.copyWith(
        transport: const BluetoothTransport(),
        vehicleProtocol: protocol,
      ),
    );
    addTearDown(model.dispose);
    return _Rig._(time, cars, background, model);
  }

  _Rig._(this.time, this.cars, this.background, this.model);

  final ManualTimeSource time;
  final _CarFactory cars;
  final FakeBackgroundSession background;
  final AppModel model;

  List<String> get log => <String>[for (final LogEntry entry in model.log) entry.message];

  Future<bool> until(bool Function() condition) => waitFor(condition, time: time);

  Future<bool> untilRPM() => until(
        () =>
            model.sessionState is SessionPolling &&
            model.snapshot.standard(MetricID.rpm).value != null,
      );
}

void main() {
  test('Consult II car: connects without trying standard OBD-II', () async {
    final _Rig rig = _Rig(_consultCar);
    rig.model.startSession();
    expect(await rig.untilRPM(), isTrue);

    expect(rig.model.isConsultSession, isTrue);
    expect(rig.model.settings.vehicleProtocol, VehicleProtocol.nissanConsultII);
    expect(rig.cars.links.length, 1);
    expect(rig.cars.sent, isNot(contains('0100')));
    expect(rig.log, contains('protocol found: ${ConsultIIMetrics.protocolDescription}'));
    expect(rig.log, contains('> ${ConsultIISession.startRequest}'));
  });

  test('Consult II car is found when the settings say standard OBD-II', () async {
    final _Rig rig = _Rig(_consultCar, protocol: VehicleProtocol.standardOBD2);
    rig.model.startSession();
    expect(await rig.untilRPM(), isTrue);
    expect(rig.model.isConsultSession, isTrue);
    expect(rig.model.settings.vehicleProtocol, VehicleProtocol.nissanConsultII);
  });

  test('CAN-only car: falls back to standard OBD-II without Patrol estimates', () async {
    final _Rig rig = _Rig(_canCar);
    rig.model.startSession();
    expect(await rig.untilRPM(), isTrue);

    expect(rig.model.isConsultSession, isFalse);
    expect(rig.model.settings.vehicleProtocol, VehicleProtocol.standardOBD2);
    expect(rig.cars.links.length, 2);
    expect(rig.model.snapshot.standard(MetricID.rpm).value, closeTo(1726, 0.01));

    await rig.time.advance(by: const Duration(seconds: 1));
    for (final MetricKey key in <MetricKey>[
      ConsultIIMetrics.horsepower.key,
      ConsultIIMetrics.fuelEconomy.key,
      ConsultIIMetrics.instFuel.key,
      ConsultIIMetrics.fuelUsed.key,
      ConsultIIMetrics.fuelRange.key,
    ]) {
      expect(rig.model.snapshot.reading(key).value, isNull, reason: '$key');
    }

    final List<String> log = rig.log;
    expect(log.any((String line) => line.startsWith('No answer (')), isTrue);
    expect(log.any((String line) => line.startsWith('protocol found: ')), isTrue);
    expect(log.any((String line) => line.startsWith('supported PIDs (mode 01): ')), isTrue);
    expect(log, contains('> 0100'));
    expect(log, contains('< 41 00 BE 1F A8 13'));
  });

  for (final VehicleProtocol protocol in <VehicleProtocol>[
    VehicleProtocol.nissanConsultII,
    VehicleProtocol.standardOBD2,
  ]) {
    test('car answering neither ends with a clear message (${protocol.name})', () async {
      final _Rig rig = _Rig(_silentCar, protocol: protocol);
      rig.model.startSession();
      expect(rig.model.hasSession, isTrue);
      expect(await rig.until(() => !rig.model.hasSession), isTrue);

      expect(rig.model.sessionState, const SessionIdle());
      expect(
        rig.model.diagnostics.lastError,
        startsWith('The car did not answer on Nissan Consult II or standard OBD-II.'),
      );
      expect(rig.cars.links.length, 2);
      expect(rig.model.settings.vehicleProtocol, protocol);
      expect(rig.background.isRunning, isFalse);

      // Nothing keeps running, and Start works again.
      final int sent = rig.cars.sent.length;
      await waitFor(() => false, time: rig.time, maxTurns: 1000);
      expect(rig.cars.sent.length, sent);
      rig.model.startSession();
      expect(rig.model.hasSession, isTrue);
    });
  }

  test('Mercedes profile never sends a Consult II request', () async {
    final _Rig rig = _Rig(_silentCar, protocol: VehicleProtocol.mercedesE63W213);
    rig.model.startSession();
    expect(await rig.until(() => !rig.model.hasSession), isTrue);
    expect(rig.model.diagnostics.lastError, startsWith('The car did not answer on standard OBD-II.'));
    expect(rig.cars.sent, isNot(contains(ConsultIISession.startRequest)));
  });

  test('starting a session sends no clear, write or VIN request', () async {
    for (final MockResponder car in <MockResponder>[_consultCar, _canCar, _silentCar]) {
      final _Rig rig = _Rig(car);
      rig.model.startSession();
      await rig.until(() => rig.model.sessionState is SessionPolling || !rig.model.hasSession);
      final Iterable<String> requests =
          rig.cars.sent.where((String command) => !command.startsWith('AT'));
      expect(requests, isNotEmpty);
      for (final String command in requests) {
        expect(command.startsWith('01') || command.startsWith('22'), isTrue, reason: command);
      }
    }
  });
}
