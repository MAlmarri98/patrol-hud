// bluetooth_permissions.dart. Asks for the Bluetooth permissions, only when they are needed.
// Android 12 and newer: "Nearby devices". Android 11 and older: location, for a scan only.

import 'package:permission_handler/permission_handler.dart';

import '../services/permission_gate.dart';

abstract interface class BluetoothPermissions {
  /// Connecting and reading the paired list. Never throws.
  Future<bool> mayConnect();

  /// Searching for Bluetooth LE adapters. Never throws.
  Future<bool> mayScan();
}

class AndroidBluetoothPermissions implements BluetoothPermissions {
  AndroidBluetoothPermissions({
    required this.sdk,
    Future<bool> Function(Permission permission)? isGranted,
    Future<bool> Function(Permission permission)? request,
  })  : _isGranted = isGranted ?? ((permission) => permission.isGranted),
        _request = request ??
            ((permission) async => (await permission.request()).isGranted);

  static const int _android12 = 31;

  final Future<int> Function() sdk;
  final Future<bool> Function(Permission permission) _isGranted;
  final Future<bool> Function(Permission permission) _request;

  /// The background service and the connection ask at the same time; one question answers both.
  Future<bool>? _connecting;

  @override
  Future<bool> mayConnect() => _connecting ??= _ask(
        const <Permission>[Permission.bluetoothConnect],
        before12: const <Permission>[],
      ).whenComplete(() => _connecting = null);

  @override
  Future<bool> mayScan() => _ask(
        const <Permission>[Permission.bluetoothScan, Permission.bluetoothConnect],
        before12: const <Permission>[Permission.locationWhenInUse],
      );

  Future<bool> _ask(
    List<Permission> permissions, {
    required List<Permission> before12,
  }) async {
    try {
      final wanted = await sdk() < _android12 ? before12 : permissions;
      for (final permission in wanted) {
        if (await _isGranted(permission)) continue;
        final granted = await PermissionGate.run(
          // Another question may have answered this one while it waited in line.
          () async => await _isGranted(permission) || await _request(permission),
        );
        if (!granted) return false;
      }
      return true;
    } on Exception {
      return false;
    }
  }
}
