// android_transport_factory.dart. Picks the transport for the remembered adapter.

import '../../core/interfaces.dart';
import 'ble_link.dart';
import 'ble_transport.dart';
import 'bluetooth_permissions.dart';
import 'classic_transport.dart';

class AndroidTransportFactory implements TransportFactory {
  const AndroidTransportFactory({
    required this.time,
    required this.ble,
    required this.classic,
    required this.permissions,
    required this.scanner,
  });

  final TimeSource time;
  final BleLink ble;
  final ClassicLink classic;
  final BluetoothPermissions permissions;
  final AdapterScanner scanner;

  @override
  OBDTransport create(
    AdapterRecord? adapter, {
    required void Function(AdapterRecord resolved) onResolved,
  }) {
    if (adapter?.kind == AdapterKind.classic) {
      return ClassicTransport(
        adapter: adapter,
        link: classic,
        radio: ble,
        time: time,
        onResolved: onResolved,
        mayConnect: permissions.mayConnect,
        beforeOpen: scanner.stop,
      );
    }
    return BLETransport(
      adapter: adapter,
      link: ble,
      time: time,
      onResolved: onResolved,
      mayConnect: permissions.mayConnect,
      beforeOpen: scanner.stop,
    );
  }
}
