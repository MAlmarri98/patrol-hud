// android_adapter_scanner.dart. Paired Classic devices and nearby Bluetooth LE devices in one list
// (Swift: BLEScanner.swift). Names only change the order; nothing is hidden because of its name.

import 'dart:async';

import '../../core/interfaces.dart';
import 'ble_link.dart';
import 'bluetooth_permissions.dart';
import 'classic_transport.dart';

class AndroidAdapterScanner implements AdapterScanner {
  AndroidAdapterScanner({
    required BleScan ble,
    required ClassicLink classic,
    required BluetoothPermissions permissions,
    this.scanNeedsLocation = false,
  })  : _ble = ble,
        _classic = classic,
        _permissions = permissions;

  static const List<String> nameHints = <String>[
    'OBD',
    'ELM',
    'V-LINK',
    'VLINK',
    'VEEPEAK',
    'VGATE',
  ];

  static bool looksLikeOBD(String? name) {
    if (name == null) return false;
    final upper = name.toUpperCase();
    return nameHints.any(upper.contains);
  }

  @override
  final bool scanNeedsLocation;

  final BleScan _ble;
  final ClassicLink _classic;
  final BluetoothPermissions _permissions;
  final List<void Function()> _listeners = <void Function()>[];
  final List<DiscoveredAdapter> _paired = <DiscoveredAdapter>[];
  final List<DiscoveredAdapter> _nearby = <DiscoveredAdapter>[];
  StreamSubscription<BleScanHit>? _hits;
  StreamSubscription<BleRadioState>? _radio;
  TransportUnavailable? _problem;
  bool _isScanning = false;

  /// Goes up on every start and stop, so an older start() ends quietly.
  int _run = 0;

  @override
  List<DiscoveredAdapter> get adapters => List<DiscoveredAdapter>.unmodifiable(
        <DiscoveredAdapter>[..._paired, ..._nearby],
      );

  @override
  bool get isScanning => _isScanning;

  @override
  TransportUnavailable? get problem => _problem;

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _notify() {
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }

  @override
  Future<void> start() async {
    final run = ++_run;
    _cancelSubscriptions();
    _paired.clear();
    _nearby.clear();
    _problem = null;
    _isScanning = true;
    _notify();

    try {
      // The paired list needs less than a scan does, so it comes first.
      if (!await _permissions.mayConnect()) {
        if (run == _run) _fail(TransportUnavailable.unauthorized);
        return;
      }
      if (run != _run) return;
      _radio = _ble.radioChanges.listen((state) => _onRadio(run, state));
      final state = await _ble.radioState();
      if (run != _run) return;
      final problem = _problemFor(state);
      if (problem != null) {
        _fail(problem);
        return;
      }
      await _loadPaired(run);
      if (run != _run) return;
      final mayScan = await _permissions.mayScan();
      if (run != _run) return;
      if (!mayScan) {
        _fail(TransportUnavailable.unauthorized);
        return;
      }
      _hits = _ble.hits.listen(_onHit);
      await _ble.startScan();
      if (run != _run && !_isScanning) await _ble.stopScan();
    } catch (_) {
      if (run != _run) return;
      _cancelSubscriptions();
      _isScanning = false;
      _notify();
    }
  }

  @override
  Future<void> stop() async {
    _run += 1;
    if (!_isScanning) {
      _cancelSubscriptions();
      return;
    }
    _cancelSubscriptions();
    _isScanning = false;
    _notify();
    try {
      await _ble.stopScan();
    } catch (_) {
      // Bluetooth is off or the scan never started.
    }
  }

  static TransportUnavailable? _problemFor(BleRadioState state) =>
      switch (state) {
        BleRadioState.off => TransportUnavailable.bluetoothOff,
        BleRadioState.unauthorized => TransportUnavailable.unauthorized,
        BleRadioState.unsupported => TransportUnavailable.unsupported,
        BleRadioState.unknown => null,
        BleRadioState.on => null,
      };

  /// The radio subscription stays, so the search starts again when Bluetooth is switched on.
  void _fail(TransportUnavailable why) {
    final hits = _hits;
    _hits = null;
    if (hits != null) unawaited(hits.cancel());
    _problem = why;
    _isScanning = false;
    _notify();
  }

  void _onRadio(int run, BleRadioState state) {
    if (run != _run) return;
    if (state == BleRadioState.on) {
      if (_problem == TransportUnavailable.bluetoothOff) unawaited(start());
      return;
    }
    final problem = _problemFor(state);
    if (problem != null && _problem != problem) _fail(problem);
  }

  void _cancelSubscriptions() {
    final hits = _hits;
    final radio = _radio;
    _hits = null;
    _radio = null;
    if (hits != null) unawaited(hits.cancel());
    if (radio != null) unawaited(radio.cancel());
  }

  Future<void> _loadPaired(int run) async {
    final List<PairedDevice> devices;
    try {
      devices = await _classic.paired();
    } catch (_) {
      return;
    }
    if (run != _run) return;
    for (final device in devices) {
      _paired.add(
        DiscoveredAdapter(
          id: device.id,
          name: device.name.isEmpty ? null : device.name,
          kind: AdapterKind.classic,
          isPaired: true,
          looksLikeOBD: looksLikeOBD(device.name),
        ),
      );
    }
    _sort(_paired);
    _notify();
  }

  void _onHit(BleScanHit hit) {
    final index = _nearby.indexWhere((adapter) => adapter.id == hit.id);
    final old = index < 0 ? null : _nearby[index];
    final fresh = hit.name;
    final name = fresh == null || fresh.isEmpty ? old?.name : fresh;
    final adapter = DiscoveredAdapter(
      id: hit.id,
      name: name,
      kind: AdapterKind.ble,
      rssi: hit.rssi ?? old?.rssi,
      looksLikeOBD: looksLikeOBD(name),
    );
    if (adapter == old) return;
    if (index < 0) {
      _nearby.add(adapter);
    } else {
      _nearby[index] = adapter;
    }
    _sort(_nearby);
    _notify();
  }

  static void _sort(List<DiscoveredAdapter> list) {
    list.sort((a, b) {
      if (a.looksLikeOBD != b.looksLikeOBD) return a.looksLikeOBD ? -1 : 1;
      final signal = (b.rssi ?? -127).compareTo(a.rssi ?? -127);
      if (signal != 0) return signal;
      return a.id.compareTo(b.id);
    });
  }
}
