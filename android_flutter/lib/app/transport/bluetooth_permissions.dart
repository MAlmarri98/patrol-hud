// bluetooth_permissions.dart. Asks for the Bluetooth permissions, only when they are needed.
// Android 12 and newer: "Nearby devices". Android 11 and older: location, for a scan only.

import 'package:permission_handler/permission_handler.dart';

abstract interface class BluetoothPermissions {
  /// Connecting and reading the paired list.
  Future<bool> mayConnect();

  /// Searching for Bluetooth LE adapters.
  Future<bool> mayScan();
}

class AndroidBluetoothPermissions implements BluetoothPermissions {
  AndroidBluetoothPermissions({required this.sdk});

  static const int _android12 = 31;

  final Future<int> Function() sdk;

  static Future<bool> _ask(List<Permission> permissions) async {
    for (final permission in permissions) {
      if (await permission.isGranted) continue;
      if (!(await permission.request()).isGranted) return false;
    }
    return true;
  }

  @override
  Future<bool> mayConnect() async {
    if (await sdk() < _android12) return true;
    return _ask(const <Permission>[Permission.bluetoothConnect]);
  }

  @override
  Future<bool> mayScan() async {
    if (await sdk() < _android12) {
      return _ask(const <Permission>[Permission.locationWhenInUse]);
    }
    return _ask(const <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ]);
  }
}
