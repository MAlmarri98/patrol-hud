import 'package:app/app/transport/ble_link.dart';
import 'package:app/app/transport/ble_transport.dart';
import 'package:app/app/transport/serial_characteristic_selector.dart';
import 'package:app/app/transport/transport_support.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_links.dart';

const AdapterRecord vlink =
    AdapterRecord(id: 'AA:BB', name: 'IOS-Vlink', kind: AdapterKind.ble);

const CharacteristicInfo ffe1 = CharacteristicInfo(
  service: 'FFE0',
  uuid: 'FFE1',
  properties: <CharacteristicProp>{
    CharacteristicProp.notify,
    CharacteristicProp.writeWithoutResponse,
  },
);

const CharacteristicInfo other = CharacteristicInfo(
  service: 'E7810A71-73AE-499D-8C15-FAA9AEF0C3F2',
  uuid: 'BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F',
  properties: <CharacteristicProp>{
    CharacteristicProp.notify,
    CharacteristicProp.write,
  },
);

class Rig {
  Rig({AdapterRecord? adapter = vlink, bool allowed = true}) {
    link.characteristics = <CharacteristicInfo>[ffe1];
    transport = BLETransport(
      adapter: adapter,
      link: link,
      time: time,
      onResolved: resolved.add,
      mayConnect: () async => allowed,
    );
    transport.states.listen(states.add);
    transport.inbound.listen(inbound.addAll);
  }

  final ManualTimeSource time = ManualTimeSource();
  final FakeBle link = FakeBle();
  final List<AdapterRecord> resolved = <AdapterRecord>[];
  final List<TransportState> states = <TransportState>[];
  final List<int> inbound = <int>[];
  late final BLETransport transport;

  Future<void> wait(int milliseconds) =>
      time.advance(by: Duration(milliseconds: milliseconds));

  Future<void> openNow() async {
    final opening = transport.open();
    await time.settle();
    await opening;
    await time.settle();
  }
}

Matcher throwsKind(TransportErrorKind kind, {String? message}) => throwsA(
      isA<TransportError>()
          .having((e) => e.kind, 'kind', kind)
          .having((e) => e.message, 'message', message ?? anything),
    );

Matcher throwsUnavailable(TransportUnavailable why) => throwsA(
      isA<TransportError>().having((e) => e.unavailable, 'unavailable', why),
    );

void main() {
  group('BLETransport connecting', () {
    test('one candidate is used without a probe', () async {
      final rig = Rig();
      await rig.openNow();
      expect(rig.states, const <TransportState>[
        TransportConnecting(),
        TransportConnected('IOS-Vlink'),
      ]);
      expect(rig.link.subscribed, <String>['FFE1']);
      expect(rig.link.writes, isEmpty);
      expect(rig.resolved.single.serviceUUID, 'FFE0');
      expect(rig.resolved.single.writeUUID, 'FFE1');
      expect(rig.resolved.single.notifyUUID, 'FFE1');
    });

    test('a refused notify ends the attempt', () async {
      final rig = Rig();
      rig.link.subscribeError = StateError('no');
      final check = expectLater(
        rig.transport.open(),
        throwsKind(TransportErrorKind.openFailed, message: 'Notify failed'),
      );
      await rig.time.settle();
      await check;
      expect(rig.states.last, const TransportDisconnected('Notify failed'));
      expect(rig.time.pendingSleepers, 0);
    });

    test('several candidates: the one that answers ATI wins', () async {
      final rig = Rig();
      rig.link.characteristics = <CharacteristicInfo>[ffe1, other];
      rig.link.onWrite = (write) {
        if (write.uuid == other.uuid) {
          rig.link.receive(other.uuid, 'ELM327 v2.2\r\r>');
        }
      };
      final opening = rig.transport.open();
      await rig.wait(299);
      expect(rig.link.writes, isEmpty);
      await rig.wait(1);
      expect(rig.link.writes.single.bytes, 'ATI\r'.codeUnits);
      await rig.wait(2500);
      expect(rig.link.unsubscribed, <String>['FFE1']);
      await rig.wait(600);
      await opening;
      expect(rig.resolved.single.writeUUID, other.uuid);
      expect(rig.inbound, isEmpty);
    });

    test('nobody answers ATI', () async {
      final rig = Rig();
      rig.link.characteristics = <CharacteristicInfo>[ffe1, other];
      final check = expectLater(
        rig.transport.open(),
        throwsKind(TransportErrorKind.openFailed),
      );
      await rig.wait(6000);
      await check;
    });

    test('the remembered characteristics need no probe', () async {
      final rig = Rig(
        adapter: AdapterRecord(
          id: 'AA:BB',
          name: 'IOS-Vlink',
          kind: AdapterKind.ble,
          serviceUUID: other.service.toLowerCase(),
          writeUUID: other.uuid,
          notifyUUID: other.uuid,
        ),
      );
      rig.link.characteristics = <CharacteristicInfo>[ffe1, other];
      await rig.openNow();
      expect(rig.link.subscribed, <String>[other.uuid]);
      expect(rig.link.writes, isEmpty);
    });

    test('permission refused', () async {
      final rig = Rig(allowed: false);
      final check = expectLater(
        rig.transport.open(),
        throwsUnavailable(TransportUnavailable.unauthorized),
      );
      await rig.time.settle();
      await check;
      expect(
        rig.states.last,
        const TransportIsUnavailable(TransportUnavailable.unauthorized),
      );
      expect(rig.link.connects, 0);
    });

    test('no adapter chosen', () async {
      final rig = Rig(adapter: null);
      await expectLater(
        rig.transport.open(),
        throwsUnavailable(TransportUnavailable.noAdapterSelected),
      );
      await rig.time.settle();
      expect(rig.states, isEmpty);
    });

    test('close ends the wait for an absent adapter', () async {
      final rig = Rig();
      rig.link.absent = true;
      final check = expectLater(
        rig.transport.open(),
        throwsKind(TransportErrorKind.cancelled),
      );
      await rig.time.settle();
      await rig.transport.close();
      await check;
      await rig.time.settle();
      expect(rig.states.last, const TransportIdle());
      expect(rig.link.disconnects, 1);
      expect(rig.time.pendingSleepers, 0);
    });
  });

  group('BLETransport data', () {
    test('received bytes keep their order', () async {
      final rig = Rig();
      await rig.openNow();
      rig.link
        ..receive('FFE1', '41 0C')
        ..receive('FFE1', ' 0B B8\r>');
      await rig.time.settle();
      expect(String.fromCharCodes(rig.inbound), '41 0C 0B B8\r>');
    });

    test('writes are split to the link size and keep their order', () async {
      final rig = Rig();
      await rig.openNow();
      final long = List<int>.generate(200, (i) => i);
      await Future.wait<void>(<Future<void>>[
        rig.transport.send(long),
        rig.transport.send(<int>[7]),
      ]);
      expect(rig.link.writes.map((w) => w.bytes.length), <int>[182, 18, 1]);
      expect(rig.link.writes.expand((w) => w.bytes), <int>[...long, 7]);
      expect(rig.link.writes.first.withoutResponse, isTrue);
    });

    test('small pieces when the size request is refused', () async {
      final rig = Rig();
      rig.link.mtu = null;
      await rig.openNow();
      await rig.transport.send(List<int>.filled(45, 1));
      expect(rig.link.writes.map((w) => w.bytes.length), <int>[20, 20, 5]);
    });

    test('a failed write says so', () async {
      final rig = Rig();
      await rig.openNow();
      rig.link.writeError = StateError('no');
      await expectLater(
        rig.transport.send(<int>[1]),
        throwsKind(TransportErrorKind.writeFailed),
      );
    });

    test('sending without a connection', () async {
      final rig = Rig();
      await expectLater(
        rig.transport.send(<int>[1]),
        throwsKind(TransportErrorKind.notConnected),
      );
    });
  });

  group('BLETransport reconnecting', () {
    test('waiting times', () {
      expect(
        <int>[for (var n = 1; n <= 7; n++) reconnectDelay(n).inSeconds],
        <int>[2, 4, 8, 16, 30, 30, 30],
      );
    });

    test('a lost link comes back by itself', () async {
      final rig = Rig();
      await rig.openNow();
      rig.link.drop('Out of range');
      await rig.time.settle();
      expect(rig.states.skip(2), const <TransportState>[
        TransportDisconnected('Out of range'),
        TransportConnecting(),
      ]);
      await rig.wait(1999);
      expect(rig.link.connects, 1);
      await rig.wait(1);
      expect(rig.link.connects, 2);
      expect(rig.states.last, const TransportConnected('IOS-Vlink'));
    });

    test('an adapter that drops on the size request is not asked again',
        () async {
      final rig = Rig();
      rig.link.dropsOnMtu = true;
      final opening = rig.transport.open();
      await rig.time.settle();
      expect(rig.states.last, const TransportDisconnected('Lost'));
      await rig.wait(2000);
      await opening;
      expect(rig.link.mtuRequests, 1);
      expect(rig.link.connects, 2);
    });

    test('Bluetooth off is reported once, and on connects again', () async {
      final rig = Rig();
      await rig.openNow();
      rig.link.setRadio(BleRadioState.off);
      rig.link.drop();
      await rig.time.settle();
      expect(rig.states.skip(2), const <TransportState>[
        TransportIsUnavailable(TransportUnavailable.bluetoothOff),
      ]);
      rig.link.setRadio(BleRadioState.on);
      await rig.time.settle();
      expect(rig.states.skip(3), const <TransportState>[
        TransportConnecting(),
        TransportConnected('IOS-Vlink'),
      ]);
    });
  });
}
