import 'package:app/app/transport/android_adapter_scanner.dart';
import 'package:app/app/transport/ble_link.dart';
import 'package:app/app/transport/classic_transport.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_links.dart';

Future<void> settle() => ManualTimeSource().settle();

void main() {
  late FakeBle ble;
  late FakeClassic classic;
  late FakePermissions permissions;
  late AndroidAdapterScanner scanner;

  setUp(() {
    ble = FakeBle();
    classic = FakeClassic();
    permissions = FakePermissions();
    scanner = AndroidAdapterScanner(
      ble: ble,
      classic: classic,
      permissions: permissions,
    );
  });

  group('AndroidAdapterScanner', () {
    test('shows both names of one adapter, and unknown names too', () async {
      classic.devices = const <PairedDevice>[
        PairedDevice(id: '1', name: 'Car radio'),
        PairedDevice(id: '2', name: 'Android-Vlink'),
      ];
      await scanner.start();
      ble
        ..hit('3', rssi: -40)
        ..hit('4', name: 'IOS-Vlink', rssi: -70);
      await settle();
      expect(scanner.adapters.map((a) => a.id), <String>['2', '1', '4', '3']);
      expect(scanner.adapters.first.kind, AdapterKind.classic);
      expect(scanner.adapters.first.isPaired, isTrue);
      expect(scanner.adapters[2].kind, AdapterKind.ble);
      expect(scanner.adapters[2].looksLikeOBD, isTrue);
      expect(scanner.isScanning, isTrue);
    });

    test('a later hit without a name keeps the name', () async {
      await scanner.start();
      ble
        ..hit('4', name: 'IOS-Vlink', rssi: -70)
        ..hit('4', rssi: -50);
      await settle();
      expect(scanner.adapters.single.name, 'IOS-Vlink');
      expect(scanner.adapters.single.rssi, -50);
    });

    test('permission refused', () async {
      permissions.connect = false;
      await scanner.start();
      expect(scanner.problem, TransportUnavailable.unauthorized);
      expect(scanner.isScanning, isFalse);
      expect(ble.scanStarts, 0);
    });

    test('the paired list stays when only the search is refused', () async {
      classic.devices = const <PairedDevice>[
        PairedDevice(id: '2', name: 'OBDII'),
      ];
      permissions.scan = false;
      await scanner.start();
      expect(scanner.adapters.single.id, '2');
      expect(scanner.problem, TransportUnavailable.unauthorized);
    });

    test('starts by itself when Bluetooth is switched on', () async {
      ble.radio = BleRadioState.off;
      await scanner.start();
      expect(scanner.problem, TransportUnavailable.bluetoothOff);
      ble.setRadio(BleRadioState.on);
      await settle();
      expect(scanner.problem, isNull);
      expect(scanner.isScanning, isTrue);
      expect(ble.scanStarts, 1);
    });

    test('stop ends the search', () async {
      await scanner.start();
      await scanner.stop();
      ble.hit('4', name: 'IOS-Vlink');
      await settle();
      expect(scanner.isScanning, isFalse);
      expect(scanner.adapters, isEmpty);
      expect(ble.scanStops, 1);
    });
  });
}
