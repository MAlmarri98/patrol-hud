import 'dart:async';

import 'package:app/app/transport/bluetooth_permissions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

import '../support/drain.dart';

void main() {
  test('overlapping requests wait for each other', () async {
    final asked = <Permission>[];
    final first = Completer<bool>();
    final permissions = AndroidBluetoothPermissions(
      sdk: () async => 34,
      isGranted: (_) async => false,
      request: (permission) {
        asked.add(permission);
        return asked.length == 1 ? first.future : Future<bool>.value(true);
      },
    );
    final connect = permissions.mayConnect();
    final again = permissions.mayConnect();
    await drain();
    final scan = permissions.mayScan();
    await drain();
    expect(asked, <Permission>[Permission.bluetoothConnect]);
    first.complete(true);
    expect(await connect, isTrue);
    expect(await again, isTrue);
    expect(await scan, isTrue);
    expect(asked.skip(1), <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ]);
  });

  test('an exception counts as refused', () async {
    final permissions = AndroidBluetoothPermissions(
      sdk: () async => 34,
      isGranted: (_) async => false,
      request: (_) async => throw PlatformException(code: 'busy'),
    );
    expect(await permissions.mayConnect(), isFalse);
    expect(await permissions.mayScan(), isFalse);
  });

  test('before Android 12 only a scan asks, for location', () async {
    final asked = <Permission>[];
    final permissions = AndroidBluetoothPermissions(
      sdk: () async => 30,
      isGranted: (_) async => false,
      request: (permission) async {
        asked.add(permission);
        return true;
      },
    );
    expect(await permissions.mayConnect(), isTrue);
    expect(asked, isEmpty);
    expect(await permissions.mayScan(), isTrue);
    expect(asked, <Permission>[Permission.locationWhenInUse]);
  });
}
