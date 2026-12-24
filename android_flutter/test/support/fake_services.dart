// fake_services.dart. In-memory versions of every AppServices member, for model and widget tests.
import 'dart:async';
import 'dart:typed_data';

import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/core_types.dart';

/// Plain settings that need no defaults from the app.
const AppSettings plainSettings = AppSettings(
  session: SessionSettings(),
  alerts: AlertSettings(rules: <ThresholdRule>[]),
  layout: GaugeLayout.standard,
  engine: EngineProfile(
    name: 'Test',
    gaugeMaxRPM: 7000,
    redlineRPM: 6000,
    idleMaxRPM: 1000,
    highMinRPM: 4500,
  ),
  transport: DemoTransport(Scenario.idle),
);

class FakeSettingsStorage implements SettingsStorage {
  FakeSettingsStorage([this.current = plainSettings]);

  AppSettings current;
  final List<AppSettings> saved = <AppSettings>[];

  @override
  Future<AppSettings> load() async => current;

  @override
  Future<void> save(AppSettings settings) async {
    current = settings;
    saved.add(settings);
  }
}

class FakePreferenceStorage implements PreferenceStorage {
  final Map<String, Object?> values = <String, Object?>{};

  @override
  Object? read(String key) => values[key];

  @override
  void write(String key, Object? value) {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

class FakeTripStore implements TripStore {
  final Map<String, Trip> trips = <String, Trip>{};

  @override
  Future<void> save(Trip trip) async => trips[trip.id] = trip;

  @override
  Future<List<TripSummaryRef>> list() async {
    final sorted = trips.values.toList()
      ..sort((a, b) => b.start.compareTo(a.start));
    return <TripSummaryRef>[
      for (final trip in sorted) TripSummaryRef(trip.id, trip.start, trip.summary),
    ];
  }

  @override
  Future<Trip> load(String id) async {
    final trip = trips[id];
    if (trip == null) throw StateError('No trip $id');
    return trip;
  }

  @override
  Future<void> delete(String id) async => trips.remove(id);
}

class FakeAccelerationRunStore implements AccelerationRunStore {
  final Map<String, AccelerationRun> runs = <String, AccelerationRun>{};

  @override
  Future<void> save(AccelerationRun run) async => runs[run.id] = run;

  @override
  Future<List<AccelerationRun>> list() async =>
      runs.values.toList()..sort((a, b) => b.date.compareTo(a.date));

  @override
  Future<void> delete(String id) async => runs.remove(id);
}

/// Opens at once, records what is sent, and says only what the test tells it to.
class FakeTransport implements OBDTransport {
  FakeTransport(this.adapter);

  final AdapterRecord? adapter;
  final StreamController<TransportState> stateEvents =
      StreamController<TransportState>();
  final StreamController<Uint8List> inboundEvents =
      StreamController<Uint8List>();
  final List<List<int>> sent = <List<int>>[];
  int closeCount = 0;

  @override
  Stream<TransportState> get states => stateEvents.stream;

  @override
  Stream<Uint8List> get inbound => inboundEvents.stream;

  @override
  Future<void> open() async {
    stateEvents
      ..add(const TransportConnecting())
      ..add(TransportConnected(adapter?.name ?? 'Adapter'));
  }

  @override
  Future<void> close() async {
    closeCount += 1;
    stateEvents.add(const TransportIdle());
  }

  @override
  Future<void> send(List<int> bytes) async => sent.add(List<int>.of(bytes));
}

class FakeTransportFactory implements TransportFactory {
  final List<FakeTransport> created = <FakeTransport>[];

  @override
  OBDTransport create(
    AdapterRecord? adapter, {
    required void Function(AdapterRecord resolved) onResolved,
  }) {
    final transport = FakeTransport(adapter);
    created.add(transport);
    return transport;
  }
}

class FakeAdapterScanner implements AdapterScanner {
  final List<void Function()> _listeners = <void Function()>[];

  @override
  List<DiscoveredAdapter> adapters = <DiscoveredAdapter>[];

  @override
  bool isScanning = false;

  @override
  TransportUnavailable? problem;

  @override
  bool scanNeedsLocation = false;

  int startCount = 0;
  int stopCount = 0;

  void notify() {
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);

  @override
  Future<void> start() async {
    startCount += 1;
    isScanning = true;
    notify();
  }

  @override
  Future<void> stop() async {
    stopCount += 1;
    isScanning = false;
    notify();
  }
}

class FakeMotionSource implements MotionSource {
  final StreamController<Vector3> events =
      StreamController<Vector3>.broadcast();
  bool available = false;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Stream<Vector3> get gravity => events.stream;
}

class FakeLocationSource implements LocationSource {
  final StreamController<PhoneLocation> events =
      StreamController<PhoneLocation>.broadcast();
  LocationPermission current = LocationPermission.notAsked;

  /// What the user answers to [request].
  LocationPermission answer = LocationPermission.granted;
  int requestCount = 0;

  @override
  Future<LocationPermission> permission() async => current;

  @override
  Future<LocationPermission> request() async {
    requestCount += 1;
    return current = answer;
  }

  @override
  Stream<PhoneLocation> get fixes => events.stream;
}

class FakeCompassSource implements CompassSource {
  final StreamController<PhoneCompass> events =
      StreamController<PhoneCompass>.broadcast();
  PhoneLocation? lastLocation;

  @override
  Stream<PhoneCompass> get headings => events.stream;

  @override
  void updateLocation(PhoneLocation location) => lastLocation = location;
}

class SharedFile {
  const SharedFile(this.fileName, this.text, this.mimeType);

  final String fileName;
  final String text;
  final String mimeType;
}

class FakeShareService implements ShareService {
  final List<SharedFile> shared = <SharedFile>[];

  @override
  Future<void> shareTextFile({
    required String fileName,
    required String text,
    String mimeType = 'text/plain',
  }) async =>
      shared.add(SharedFile(fileName, text, mimeType));
}

class FakeScreenAwake implements ScreenAwakeControl {
  final List<bool> calls = <bool>[];

  @override
  Future<void> setAwake(bool on) async => calls.add(on);
}

class FakeBackgroundSession implements BackgroundSessionControl {
  bool isRunning = false;

  @override
  Future<void> start() async => isRunning = true;

  @override
  Future<void> stop() async => isRunning = false;
}

class FakeAlertNotifications implements AlertNotifications {
  final List<AlertTransition> transitions = <AlertTransition>[];
  Duration? cooldown;
  int permissionRequests = 0;

  @override
  Future<void> requestPermission() async => permissionRequests += 1;

  @override
  void configure({required Duration cooldown}) => this.cooldown = cooldown;

  @override
  void publish(VehicleSnapshot snapshot, List<AlertTransition> transitions) =>
      this.transitions.addAll(transitions);
}

class FakeScreenRotation implements ScreenRotation {
  final StreamController<ScreenOrientation> _changes =
      StreamController<ScreenOrientation>.broadcast();
  final List<Set<ScreenOrientation>> allowed = <Set<ScreenOrientation>>[];

  @override
  ScreenOrientation actual = ScreenOrientation.portrait;

  @override
  Stream<ScreenOrientation> get changes => _changes.stream;

  void turn(ScreenOrientation orientation) {
    actual = orientation;
    _changes.add(orientation);
  }

  @override
  Future<void> setAllowed(Set<ScreenOrientation> allowed) async =>
      this.allowed.add(allowed);
}

class FakeSystemSettings implements SystemSettings {
  int openCount = 0;

  @override
  Future<void> openAppSettings() async => openCount += 1;
}

Future<({int status, Uint8List body})> _noServer(Uri url, String body) async =>
    (status: 503, body: Uint8List(0));

/// Every service faked. Pass your own fake to look at it or prepare it.
AppServices fakeServices({
  TimeSource? time,
  SettingsStorage? settings,
  PreferenceStorage? preferences,
  TripStore? trips,
  AccelerationRunStore? accelerationRuns,
  TransportFactory? transports,
  AdapterScanner? scanner,
  MotionSource? motion,
  LocationSource? location,
  CompassSource? compass,
  HttpPost httpPost = _noServer,
  ShareService? share,
  ScreenAwakeControl? screenAwake,
  BackgroundSessionControl? background,
  AlertNotifications? notifications,
  ScreenRotation? rotation,
  SystemSettings? system,
  Future<Uint8List> Function()? bundledSpeedLimits,
}) =>
    AppServices(
      time: time ?? ManualTimeSource(),
      folders: const AppFolders(documents: 'documents', cache: 'cache'),
      settings: settings ?? FakeSettingsStorage(),
      preferences: preferences ?? FakePreferenceStorage(),
      trips: trips ?? FakeTripStore(),
      accelerationRuns: accelerationRuns ?? FakeAccelerationRunStore(),
      transports: transports ?? FakeTransportFactory(),
      scanner: scanner ?? FakeAdapterScanner(),
      motion: motion ?? FakeMotionSource(),
      location: location ?? FakeLocationSource(),
      compass: compass ?? FakeCompassSource(),
      httpPost: httpPost,
      share: share ?? FakeShareService(),
      screenAwake: screenAwake ?? FakeScreenAwake(),
      background: background ?? FakeBackgroundSession(),
      notifications: notifications ?? FakeAlertNotifications(),
      rotation: rotation ?? FakeScreenRotation(),
      system: system ?? FakeSystemSettings(),
      bundledSpeedLimits: bundledSpeedLimits,
    );
