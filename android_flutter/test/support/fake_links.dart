// fake_links.dart. Bluetooth without a phone, for the transport and scanner tests.
import 'dart:async';
import 'dart:typed_data';

import 'package:app/app/transport/ble_link.dart';
import 'package:app/app/transport/bluetooth_permissions.dart';
import 'package:app/app/transport/classic_transport.dart';
import 'package:app/app/transport/serial_characteristic_selector.dart';
import 'package:flutter/services.dart';

class BleWrite {
  const BleWrite(this.uuid, this.bytes, {required this.withoutResponse});

  final String uuid;
  final List<int> bytes;
  final bool withoutResponse;
}

class FakeBle implements BleLink, BleScan {
  final StreamController<BleRadioState> _radio =
      StreamController<BleRadioState>.broadcast();
  final StreamController<BleLinkChange> _changes =
      StreamController<BleLinkChange>.broadcast();
  final StreamController<BleScanHit> _hits =
      StreamController<BleScanHit>.broadcast();
  final Map<String, StreamController<Uint8List>> _values =
      <String, StreamController<Uint8List>>{};

  BleRadioState radio = BleRadioState.on;
  List<CharacteristicInfo> characteristics = <CharacteristicInfo>[];

  /// The adapter is out of reach: connect never ends.
  bool absent = false;
  Object? connectError;
  Object? subscribeError;
  Object? writeError;

  /// Null: the adapter refuses the request.
  int? mtu = 185;

  /// The adapter drops the link when asked for a bigger size.
  bool dropsOnMtu = false;
  void Function(BleWrite write)? onWrite;

  int connects = 0;
  int disconnects = 0;
  int mtuRequests = 0;
  int scanStarts = 0;
  int scanStops = 0;
  final List<String> subscribed = <String>[];
  final List<String> unsubscribed = <String>[];
  final List<BleWrite> writes = <BleWrite>[];

  StreamController<Uint8List> _valuesOf(String uuid) => _values.putIfAbsent(
        uuid,
        () => StreamController<Uint8List>.broadcast(),
      );

  void setRadio(BleRadioState state) {
    radio = state;
    _radio.add(state);
  }

  void drop([String? reason]) =>
      _changes.add(BleLinkChange(connected: false, reason: reason));

  void receive(String uuid, String text) =>
      _valuesOf(uuid).add(Uint8List.fromList(text.codeUnits));

  void hit(String id, {String? name, int? rssi}) =>
      _hits.add(BleScanHit(id: id, name: name, rssi: rssi));

  @override
  Future<BleRadioState> radioState() async => radio;

  @override
  Stream<BleRadioState> get radioChanges => _radio.stream;

  @override
  Stream<BleScanHit> get hits => _hits.stream;

  @override
  Future<void> startScan() async => scanStarts += 1;

  @override
  Future<void> stopScan() async => scanStops += 1;

  @override
  Future<void> connect(String id, {required Duration timeout}) async {
    connects += 1;
    if (absent) await Completer<void>().future;
    final error = connectError;
    if (error != null) throw error;
    _changes.add(const BleLinkChange(connected: true));
  }

  @override
  Future<void> disconnect(String id) async => disconnects += 1;

  @override
  Stream<BleLinkChange> connectionChanges(String id) => _changes.stream;

  @override
  Future<List<CharacteristicInfo>> discover(String id) async =>
      characteristics;

  @override
  Future<int> requestMtu(String id, int wanted) async {
    mtuRequests += 1;
    if (dropsOnMtu) {
      drop('Lost');
      await Completer<void>().future;
    }
    final value = mtu;
    if (value == null) throw PlatformException(code: 'mtu');
    return value;
  }

  @override
  Stream<Uint8List> values(String id, CharacteristicInfo characteristic) =>
      _valuesOf(characteristic.uuid).stream;

  @override
  Future<void> subscribe(String id, CharacteristicInfo characteristic) async {
    final error = subscribeError;
    if (error != null) throw error;
    subscribed.add(characteristic.uuid);
  }

  @override
  Future<void> unsubscribe(
    String id,
    CharacteristicInfo characteristic,
  ) async =>
      unsubscribed.add(characteristic.uuid);

  @override
  Future<void> write(
    String id,
    CharacteristicInfo characteristic,
    Uint8List bytes, {
    required bool withoutResponse,
  }) async {
    final error = writeError;
    if (error != null) throw error;
    final write = BleWrite(
      characteristic.uuid,
      List<int>.of(bytes),
      withoutResponse: withoutResponse,
    );
    writes.add(write);
    onWrite?.call(write);
  }
}

class FakeClassic implements ClassicLink {
  final StreamController<ClassicEvent> _events =
      StreamController<ClassicEvent>.broadcast();

  List<PairedDevice> devices = <PairedDevice>[];
  bool absent = false;
  Object? openError;
  Object? sendError;
  final List<String> opened = <String>[];
  final List<List<int>> sent = <List<int>>[];
  int closes = 0;

  /// Number of the latest open().
  int session = 0;

  void receive(String text, {int? session}) => _events.add(
        ClassicEvent.data(
          session ?? this.session,
          Uint8List.fromList(text.codeUnits),
        ),
      );

  void end(String? reason, {int? session}) =>
      _events.add(ClassicEvent.closed(session ?? this.session, reason));

  @override
  Future<List<PairedDevice>> paired() async => devices;

  @override
  Future<int> sdk() async => 34;

  @override
  Stream<ClassicEvent> get events => _events.stream;

  @override
  Future<void> open(String id, int session) async {
    opened.add(id);
    this.session = session;
    if (absent) await Completer<void>().future;
    final error = openError;
    if (error != null) throw error;
  }

  @override
  Future<void> send(Uint8List bytes) async {
    final error = sendError;
    if (error != null) throw error;
    sent.add(List<int>.of(bytes));
  }

  @override
  Future<void> close() async => closes += 1;
}

class FakePermissions implements BluetoothPermissions {
  bool connect = true;
  bool scan = true;

  @override
  Future<bool> mayConnect() async => connect;

  @override
  Future<bool> mayScan() async => scan;
}
