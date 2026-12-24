// universal_ble_link.dart. BleLink and BleScan on the universal_ble package.

import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import 'ble_link.dart';
import 'serial_characteristic_selector.dart';

class UniversalBleLink implements BleLink, BleScan {
  UniversalBleLink();

  static const Duration _shortTimeout = Duration(seconds: 5);
  static const Duration _discoverTimeout = Duration(seconds: 15);

  static BleRadioState _radio(AvailabilityState state) => switch (state) {
        AvailabilityState.unknown => BleRadioState.unknown,
        AvailabilityState.resetting => BleRadioState.unknown,
        AvailabilityState.unsupported => BleRadioState.unsupported,
        AvailabilityState.unauthorized => BleRadioState.unauthorized,
        AvailabilityState.poweredOff => BleRadioState.off,
        AvailabilityState.poweredOn => BleRadioState.on,
      };

  static CharacteristicProp? _prop(CharacteristicProperty property) =>
      switch (property) {
        CharacteristicProperty.read => CharacteristicProp.read,
        CharacteristicProperty.write => CharacteristicProp.write,
        CharacteristicProperty.writeWithoutResponse =>
          CharacteristicProp.writeWithoutResponse,
        CharacteristicProperty.notify => CharacteristicProp.notify,
        CharacteristicProperty.indicate => CharacteristicProp.indicate,
        CharacteristicProperty.broadcast => null,
        CharacteristicProperty.authenticatedSignedWrites => null,
        CharacteristicProperty.extendedProperties => null,
      };

  @override
  Future<BleRadioState> radioState() async =>
      _radio(await UniversalBle.getBluetoothAvailabilityState());

  @override
  Stream<BleRadioState> get radioChanges =>
      UniversalBle.availabilityStream.map(_radio);

  @override
  Stream<BleScanHit> get hits => UniversalBle.scanStream.map(
        (device) => BleScanHit(
          id: device.deviceId,
          name: device.name,
          rssi: device.rssi,
        ),
      );

  @override
  Future<void> startScan() => UniversalBle.startScan();

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  @override
  Future<void> connect(String id, {required Duration timeout}) =>
      UniversalBle.connect(id, timeout: timeout);

  @override
  Future<void> disconnect(String id) =>
      UniversalBle.disconnect(id, timeout: _shortTimeout);

  @override
  Stream<BleLinkChange> connectionChanges(String id) =>
      UniversalBle.connectionChangeStream(id).map(
        (change) => BleLinkChange(
          connected: change.isConnected,
          reason: change.error,
        ),
      );

  @override
  Future<List<CharacteristicInfo>> discover(String id) async {
    final services =
        await UniversalBle.discoverServices(id, timeout: _discoverTimeout);
    return <CharacteristicInfo>[
      for (final service in services)
        for (final characteristic in service.characteristics)
          CharacteristicInfo(
            service: service.uuid,
            uuid: characteristic.uuid,
            properties: characteristic.properties
                .map(_prop)
                .whereType<CharacteristicProp>()
                .toSet(),
          ),
    ];
  }

  @override
  Future<int> requestMtu(String id, int wanted) =>
      UniversalBle.requestMtu(id, wanted, timeout: _shortTimeout);

  @override
  Stream<Uint8List> values(String id, CharacteristicInfo characteristic) =>
      UniversalBle.characteristicValueStream(id, characteristic.uuid);

  @override
  Future<void> subscribe(String id, CharacteristicInfo characteristic) {
    if (characteristic.properties.contains(CharacteristicProp.notify)) {
      return UniversalBle.subscribeNotifications(
        id,
        characteristic.service,
        characteristic.uuid,
        timeout: _shortTimeout,
      );
    }
    return UniversalBle.subscribeIndications(
      id,
      characteristic.service,
      characteristic.uuid,
      timeout: _shortTimeout,
    );
  }

  @override
  Future<void> unsubscribe(String id, CharacteristicInfo characteristic) =>
      UniversalBle.unsubscribe(
        id,
        characteristic.service,
        characteristic.uuid,
        timeout: _shortTimeout,
      );

  @override
  Future<void> write(
    String id,
    CharacteristicInfo characteristic,
    Uint8List bytes, {
    required bool withoutResponse,
  }) =>
      UniversalBle.write(
        id,
        characteristic.service,
        characteristic.uuid,
        bytes,
        withoutResponse: withoutResponse,
      );
}
