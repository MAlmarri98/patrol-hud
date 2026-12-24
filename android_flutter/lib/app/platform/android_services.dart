// android_services.dart. Builds everything the app needs from Android.
// Call after WidgetsFlutterBinding.ensureInitialized().
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart' as handler;

import '../../core/interfaces.dart';
import '../../core/pid/core_types.dart';
import '../../core/vehicle/acceleration_run_store.dart';
import '../../core/vehicle/app_settings.dart';
import '../../core/vehicle/trip_store.dart';
import '../services/alert_notifier.dart';
import '../services/background_session.dart';
import '../services/compass_source.dart';
import '../services/file_stores.dart';
import '../services/location_source.dart';
import '../services/motion_source.dart';
import '../services/screen_channel.dart';
import '../services/share_service.dart';
import '../transport/android_adapter_scanner.dart';
import '../transport/android_transport_factory.dart';
import '../transport/bluetooth_permissions.dart';
import '../transport/classic_transport.dart';
import '../transport/universal_ble_link.dart';

Future<AppServices> buildAndroidServices() async {
  final documents = (await getApplicationDocumentsDirectory()).path;
  final cache = (await getApplicationCacheDirectory()).path;
  const time = SystemTimeSource();

  final ble = UniversalBleLink();
  final classic = ChannelClassicLink();
  final sdk = await _sdkOf(classic);
  final permissions = AndroidBluetoothPermissions(sdk: classic.sdk);
  final scanner = AndroidAdapterScanner(
    ble: ble,
    classic: classic,
    permissions: permissions,
    scanNeedsLocation: sdk > 0 && sdk < 31,
  );
  final screen = ScreenChannel();
  await screen.begin();

  return AppServices(
    time: time,
    folders: AppFolders(documents: documents, cache: cache),
    settings: FileSettingsStore(
      path: '$documents/settings.json',
      defaults: AppSettingsDefaults.defaults,
      decode: AppSettingsCodec.fromJson,
      encode: AppSettingsCodec.toJson,
    ),
    preferences: await FilePreferenceStore.open('$documents/prefs.json'),
    trips: FileTripStore(directory: '$documents/Trips'),
    accelerationRuns: FileAccelerationRunStore(
      directory: '$documents/AccelerationRuns',
    ),
    transports: AndroidTransportFactory(
      time: time,
      ble: ble,
      classic: classic,
      permissions: permissions,
      scanner: scanner,
    ),
    scanner: scanner,
    motion: GravityMotionSource(),
    location: GeolocatorLocationSource(sdk: sdk),
    compass: ChannelCompassSource(),
    httpPost: _post,
    share: AndroidShareService(cacheFolder: cache),
    screenAwake: screen,
    background: ForegroundServiceSession(mayConnect: permissions.mayConnect),
    notifications: AlertNotifier(time: time),
    rotation: screen,
    system: const _AndroidSystemSettings(),
    bundledSpeedLimits: _loadBundledSpeedLimits,
  );
}

/// The Android API level, 0 when it is not known.
Future<int> _sdkOf(ClassicLink classic) async {
  try {
    return await classic.sdk();
  } on Exception {
    return 0;
  }
}

Future<Uint8List> _loadBundledSpeedLimits() async {
  final data = await rootBundle.load('assets/uae-speedlimits.bin');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

Future<({int status, Uint8List body})> _post(Uri url, String body) async {
  final client = HttpClient()..userAgent = 'PatrolHUD/1.0';
  try {
    return await _send(client, url, body).timeout(const Duration(seconds: 8));
  } finally {
    // Also ends a request that timed out.
    client.close(force: true);
  }
}

Future<({int status, Uint8List body})> _send(
  HttpClient client,
  Uri url,
  String body,
) async {
  final request = await client.postUrl(url);
  request.headers.set(
    HttpHeaders.contentTypeHeader,
    'application/x-www-form-urlencoded',
  );
  request.add(utf8.encode(body));
  final response = await request.close();
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    bytes.add(chunk);
  }
  return (status: response.statusCode, body: bytes.takeBytes());
}

class _AndroidSystemSettings implements SystemSettings {
  const _AndroidSystemSettings();

  @override
  Future<void> openAppSettings() async {
    await handler.openAppSettings();
  }
}
