// ble_link.dart. The few Bluetooth LE calls the transport and the scanner need, so both can be
// tested without a phone. The real one is universal_ble_link.dart.

import 'dart:typed_data';

import 'serial_characteristic_selector.dart';

enum BleRadioState { unknown, off, unauthorized, unsupported, on }

class BleLinkChange {
  const BleLinkChange({required this.connected, this.reason});

  final bool connected;
  final String? reason;
}

class BleScanHit {
  const BleScanHit({required this.id, this.name, this.rssi});

  final String id;
  final String? name;
  final int? rssi;
}

abstract interface class BleRadio {
  Future<BleRadioState> radioState();

  /// Broadcast.
  Stream<BleRadioState> get radioChanges;
}

abstract interface class BleScan implements BleRadio {
  /// Broadcast.
  Stream<BleScanHit> get hits;
  Future<void> startScan();
  Future<void> stopScan();
}

abstract interface class BleLink implements BleRadio {
  /// Completes when connected; throws on failure or after [timeout].
  Future<void> connect(String id, {required Duration timeout});
  Future<void> disconnect(String id);
  Stream<BleLinkChange> connectionChanges(String id);
  Future<List<CharacteristicInfo>> discover(String id);

  /// The link payload size limit; throws when the adapter refuses.
  Future<int> requestMtu(String id, int wanted);
  Stream<Uint8List> values(String id, CharacteristicInfo characteristic);
  Future<void> subscribe(String id, CharacteristicInfo characteristic);
  Future<void> unsubscribe(String id, CharacteristicInfo characteristic);
  Future<void> write(
    String id,
    CharacteristicInfo characteristic,
    Uint8List bytes, {
    required bool withoutResponse,
  });
}
