# PATROL HUD for Android (Flutter): Technical Plan

Owner: architect. Date: 2026-12-24. Status legend: `planned` | `built` | `changed`. Every item is `planned` unless marked.
Goal: 1:1 copy of the iPhone app at `539759f`. The Swift source and `docs/DESIGN.md` are the specification; this file only says where things go and what differs. Parity checklist: `docs/ANDROID.md`.

**Fixed rules**
- Android only. Read-only towards the car: `RawCommandPolicy`, `ClearDTCGuard`, `ConsultIISafety`, `ProbeSafety` and their tests are ported before any code that sends bytes.
- No secrets, no personal data. Signed with the Android debug key.
- Location is asked for only by the feature that uses it (exception on Android 11 and older: see 3.3).
- Do not touch the Swift app, `PatrolCore`, `project.yml`, `release.yml`, backups.
- All work is on branch `android-flutter`, inside `android_flutter/` and `.github/workflows/android.yml` (plus the one `ci.yml` line in section 5).

## 1. Layout and file map

```
android_flutter/
  pubspec.yaml  analysis_options.yaml  .gitignore      C
  tool/prepare.sh                                      C  scaffold, assets, fonts, icon (section 5)
  android/app/src/main/AndroidManifest.xml             C
  android/app/src/main/kotlin/com/patrolhud/app/*.kt   C
  lib/main.dart                                        D
  lib/core/interfaces.dart                             architect (exists; developers do not edit it)
  lib/core/{pid,elm,sim,vehicle}/                      pure Dart; dart:io allowed, no Flutter import
  lib/app/                                             model, services, transports
  lib/ui/                                              screens; lib/ui/kit/ = HUDKit
  test/{core,app,support,fixtures}/
```
- `<same>` = snake_case name of each listed Swift file.
- **Naming rule**: a Swift file maps to the snake_case name of that file, and types keep their Swift names. Exceptions are in the tables. Types already in `interfaces.dart` are not declared again; the module adds their behaviour as extensions, functions or static classes.
- **Signature rule** (lets parts call each other before the code exists): unlabelled Swift argument = positional; labelled = named with the same label (`required` if there is no default); `mutating struct` = class with methods; `throws` = throws the error type from `interfaces.dart`; `Date` = UTC `DateTime`; `TimeInterval` = `double` seconds, except where `interfaces.dart` says `Duration`; `@Binding x` = `x` + `onXChanged`; `@ViewBuilder` = `Widget`.

### 1.1 Core (Swift tests: 553, all to be ported)

| Swift (PatrolCore) | Dart under `lib/core/` | Owner, milestone | Swift tests |
|---|---|---|---|
| PIDDecoding: CoreTypes, CustomPID, DTC, FormulaExpression, MetricSpec, SupportedPIDs | `pid/core_types.dart` (also `newUuid`, `SystemTimeSource`, `ManualTimeSource`, `NullLogSink`), `pid/custom_pid.dart`, `pid/dtc.dart`, `pid/formula_expression.dart`, `pid/metric_spec.dart`, `pid/supported_pids.dart` | A, M1 | CoreTypes 8, FormulaExpression 14, MetricSpec 32 = **54** |
| ELM327: BackoffPolicy, ClearDTCGuard, ELM327Client, NegotiationMachine, OBDProtocol, OBDSession, OBDTransport, PollScheduler, RawCommandPolicy, ResponseAccumulator, ResponseParser, SampleRateMeter, SessionTypes | `elm/<same>.dart`; OBDTransport and SessionTypes are already in `interfaces.dart` | A, M1 | ClientSession 17, Logic 48, Parsing 33 = **98** |
| Integration tests (session against simulator) | test only | A, M1 (needs B's simulator) | **13** |
| ELM327: ConsultIILive, ConsultIIMetrics | `elm/consult_ii_live.dart`, `elm/consult_ii_metrics.dart` | B, M1 | ConsultIILive 16, ConsultBackgroundPoll 4, ConsultIIMetrics 14 = **34** |
| ELM327: ConsultProbe | `elm/consult_probe.dart` | B, M2 | **10** |
| OBDSimulator: SimPhysics, SimSupport, SimulatedELM327 | `sim/<same>.dart` | B, M1 | **23** |
| VehicleState: VehicleSnapshot (reducer), Alerts, AppSettings, EngineProfile, BoostCalculator, LayoutRepair, PeakHold, ReadingFormatter, Throttles | `vehicle/<same>.dart`; `app_settings.dart` also holds the JSON codec for every type stored in the settings (gauge layout, thresholds, custom PIDs, fuel, pages) | B, M1 | Reducer 17, Alert 30, Settings 15, LayoutRepair 13, FormatterBandPeak 13, Throttle 13 = **101** |
| VehicleState: AccelerationTest, AccelerationRunStore, OffRoadAttitude, OffRoadDemo, OffRoadEngine, OffRoadHeading | `vehicle/<same>.dart` | B, M2 | Acceleration 12, OffRoad 21 = **33** |
| VehicleState: SpeedFusion, SpeedSmoother, HeroCollapse | `vehicle/<same>.dart` | D, M1 | SpeedSmoother 24, HeroCollapse 14 = **38** |
| VehicleState: FuelEconomy, FuelTank, Trips, TripStore, CSVExporter | `vehicle/<same>.dart` (`csv_exporter.dart`) | E, M1 | FuelEconomy 21, FuelTank 11, Trip 14, TripStore 11, CSV 7 = **64** |
| VehicleState: HistoryBuffer, DashboardOrientation, DashboardPage, DashboardPollPlanner, WidgetCatalogue, LandscapeFit | `vehicle/<same>.dart` | E, M1 | HistoryBuffer 4, DashboardOrientation 9, DashboardPage 7, DashboardPollPlanner 4, LandscapeFit 13 = **37** |
| VehicleState/SpeedLimit: BundledSpeedLimitData, OverpassClient, RoadLookup, RoadTileCache, SpeedLimit, SpeedLimitStatus | `vehicle/speed_limit/<same>.dart` | A, M2 | BundledSpeedLimit 7, OverpassFailover 12, SpeedLimit 15, SpeedLimitStatus 14 = **48** |

Milestone totals: M1 = 462, M2 = 91, together 553.

### 1.2 App

| Swift (`App/`) | Dart under `lib/` | Owner, milestone |
|---|---|---|
| AppModel, AppModel+DashboardPages | `app/app_model.dart`, `app/app_model_pages.dart` | A, M1; pages, acceleration and speed limit wiring M2 |
| SpeedLimitService | `app/speed_limit/speed_limit_service.dart` | A, inactive stub M1, real M2 |
| BLETransport, SerialCharacteristicSelector, BLEScanner, AdapterStore | `app/transport/ble_transport.dart`, `serial_characteristic_selector.dart`, `android_adapter_scanner.dart` (BLE + paired list), `adapter_store.dart` | C, M1 |
| (new) Bluetooth Classic, factory, permissions | `app/transport/classic_transport.dart`, `android_transport_factory.dart`, `bluetooth_permissions.dart` | C, M1 |
| SettingsStore, AppFileLocations | `app/services/file_stores.dart` | C, M1 |
| ScreenAwakeController, share sheet | `app/services/screen_channel.dart` (awake + rotation), `share_service.dart` | C, M1 |
| PhoneSensors | `app/services/phone_sensors.dart` (engine host), `motion_source.dart`, `location_source.dart`, `compass_source.dart` | C, inactive stub M1, real M2 |
| AlertNotifier, background mode | `app/services/alert_notifier.dart`, `background_session.dart` | C, no-op stub M1, real M2 |
| (new) wiring | `app/platform/android_services.dart` (`Future<AppServices> buildAndroidServices()`) | C, M1 |
| OrientationController | `app/services/orientation_controller.dart` | E, portrait-only stub M1, real M2 |
| PatrolHUDApp, RootView, AppTab | `main.dart`, `app/app_scope.dart`, `ui/root_view.dart`, `ui/app_tab.dart` | D, M1 |

App tests ported (21 of 50): AppModelDemo 2 (A), SerialCharacteristicSelector 8 (C), GaugePickerLogic 11 (D). Not applicable (29): CarPlayBuilder 11, LiveActivityMapping 12, LaunchOptions 6.

### 1.3 UI

| Swift | Dart under `lib/ui/` | Owner, milestone |
|---|---|---|
| Shared/HUDKit/* (7 files) | `kit/<same>.dart`; plus `kit/material.dart`, `kit/hud_icons.dart`, `kit/hud_fonts.dart` | D, M1 |
| Components/HUDChart, HUDControls, HUDList | `components/<same>.dart` | D, M1 |
| Dashboard: AlertBanner, ConnectionBanner, DashboardView, FuelEconomyCard, GaugeMotion, MetricInfo, RPMArcGauge, SecondaryStrip, SideGauge, SpeedReadoutDriver, StartupSweep | `dashboard/<same>.dart` | D, M1 |
| Dashboard: CompactHeroHeader, FuelRangeCard, GaugeDetailSheet, GaugePicker/*; Layout/GaugeLayoutEditor; SpeedLimitSignView | `dashboard/...`, `layout/gauge_layout_editor.dart`, `dashboard/speed_limit_sign_view.dart` | D, M2 |
| Dashboard/Landscape/*, Dashboard/Pages/* | `dashboard/landscape/<same>.dart`, `dashboard/pages/<same>.dart` | E, stub M1, real M2 |
| Settings: SettingsView, AdapterPickerView, DemoScenarioPicker; Diagnostics: DiagnosticsView | `settings/...`, `diagnostics/diagnostics_view.dart` | F, M1 |
| Settings: EngineProfileView, ThresholdsView, CustomPIDEditor; Diagnostics: RawConsoleView, ConsultIILive*, ConsultProbe*; Faults/FaultCodesView; Trips/*; Acceleration/AccelerationTestView; OffRoad/* | `settings/...`, `diagnostics/...`, `faults/...`, `trips/...`, `acceleration/...`, `offroad/...` | F, M2 |

**No Android version** (iOS-only): CarPlay, Live Activity and Dynamic Island, home-screen widget, Siri Shortcuts, `AppDelegate`, `Shared/Activity/*`, `SharedSnapshotWriter`, Bluetooth state restoration, `LaunchOptions`. `AccelerationGPS` is replaced by `LocationSource`.

## 2. Shared interfaces

`android_flutter/lib/core/interfaces.dart` (written, not compiled yet): data types and abstract interfaces only. If something is missing or does not compile, ask the architect; do not work around it.

| Contract | Implemented by |
|---|---|
| `TimeSource`, `CancelToken`, `LogSink`, `Observable` | A |
| `OBDTransport`, `TransportFactory`, `AdapterScanner` | C (real), B (`SimulatedELM327` as demo transport) |
| `OBDSession` | A: `LiveOBDSession(transport:, settings:, time:)` |
| `ConsultSession` | B: `ConsultIISession(transport:, time:, fastIDs:, slowIDs:, onceIDs:)` |
| `SnapshotSink`, `AlertNotifications`, `MotionSource`, `LocationSource`, `CompassSource`, `PhoneSensorsController`, `ShareService`, `ScreenAwakeControl`, `ScreenRotation`, `BackgroundSessionControl`, `SystemSettings`, `SettingsStorage`, `PreferenceStorage`, `AppServices` | C |
| `TripStore` / `FuelView` | E: `FileTripStore`, `FuelTracker` |
| `AccelerationView`, `AccelerationRunStore` | B: `AccelerationTest`, `FileAccelerationRunStore` |
| `SpeedLimitController` | A: `SpeedLimitService` |
| `OrientationControl` | E: `OrientationController({required ScreenRotation rotation, required TimeSource time, required DashboardOrientation Function() read, required void Function(DashboardOrientation) write})` |
| `AppController` | A: `AppModel(AppServices services, {required AppSettings settings})` |
| Fakes of every service for tests | C: `test/support/fake_services.dart` |

**How screens reach the model** (`lib/app/app_scope.dart`, owner D, verbatim):
```dart
import 'package:flutter/widgets.dart';
import '../core/interfaces.dart';

/// Makes any [Observable] usable with ListenableBuilder.
class ObservableListenable implements Listenable {
  const ObservableListenable(this.source);
  final Observable source;
  @override
  void addListener(VoidCallback listener) => source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
  @override
  bool operator ==(Object other) =>
      other is ObservableListenable && identical(other.source, source);
  @override
  int get hashCode => identityHashCode(source);
}

class AppScope extends InheritedNotifier<ObservableListenable> {
  AppScope({super.key, required this.controller, required super.child})
      : super(notifier: ObservableListenable(controller));
  final AppController controller;

  /// Rebuilds the caller when the model changes (at most 20 times a second).
  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.controller;

  /// For callbacks and initState: no rebuild.
  static AppController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.controller;
}
```

**Behaviour contracts**
- `AppModel extends ChangeNotifier implements AppController`. It groups changes into at most one notification per 50 ms. The dial, speed digits and tilt instrument animate from their own `Ticker` and `CustomPainter(repaint:)`, reading current values.
- `speedLimit`, `phone`, `orientation` and `scanner` notify separately: wrap them in `ListenableBuilder(listenable: ObservableListenable(x))`.
- Streams: transport `states`/`inbound`, session `events`, Consult `updates`/`stateStream` are single-subscription, buffered, created once in the constructor. Sensor, location and rotation streams are broadcast.
- Cancelling: Swift task cancellation becomes `CancelToken`; a cancelled wait throws `CancelledException`.
- Core code gets time only from `TimeSource`, so tests run on `ManualTimeSource`.

**Widget contracts between parts** (E and D write these first, as compiling stubs)
- D exports: `HUDThemeScope.of(context)` -> `HUDPalette`; every item of the DESIGN section 11 table; `RPMArcGauge({bool landscape = false, HeroTypeSizes? sizes, required SpeedReadoutDriver speedDriver})`; `SideGauge({required MetricKey metric, SideGaugeStyle style = SideGaugeStyle.card, double sweepDelay = 0, bool regular = false})`; `AlertBanner({required ActiveAlert alert, required MetricInfo info, required VoidCallback onAcknowledge, bool compact = false})`; `ConnectionBanner({required SessionState state, required bool isDemo, bool showsSymbol = true})`; `SpeedLimitSignView({required int limitKmh, double size = 44, bool approximate = false})`; `GaugePickerSheet`, `GaugeDetailSheet({required MetricKey metric})`.
  - `HeroTypeSizes` lives in `rpm_arc_gauge.dart`, `SideGaugeStyle` (Swift `SideGauge.Style`) in `side_gauge.dart`.
  - Swift `key:` becomes `metric:` in every widget, because `key` is taken in Flutter.
- E exports: `LandscapeMainPage`, `LandscapeCorners` (without `rotateFocus`), `LandscapeMessage`, `RotateButton`, `TurnRefusedStrip`, `DashboardPager`, `DashboardPageDots`, `WidgetPageView`, with the inputs of the Swift views by the signature rule.
- F exports (no inputs unless given): `SettingsView`, `DiagnosticsView`, `FaultCodesView`, `TripListView`, `AccelerationTestView`, `OffRoadView`, `AdapterPickerView`. D's root and dashboard open them; F's Settings opens D's `GaugeLayoutEditor()`.

## 3. Platform choices

### 3.1 Toolchain and packages (versions and licences read from pub.dev and the Flutter release list on 2026-12-24)
- **Flutter 3.50.4 stable** (Dart 3.14.4), Java 17, targetSdk 36, **minSdk 24** (Android 7), all template defaults; compileSdk 37, set by `prepare.sh` because permission_handler needs it.

| Need | Choice, exact version | Licence |
|---|---|---|
| Widgets | `material_ui 1.14.0` (`package:flutter/material.dart` is deprecated since 3.47). Everyone imports `ui/kit/material.dart`, which re-exports it, so there is one place to swap | BSD-3 (Flutter team) |
| Bluetooth LE | `universal_ble 3.5.1` | BSD-3 |
| Bluetooth Classic SPP | own Kotlin channel | none |
| Bluetooth permissions | `permission_handler 13.1.1` | MIT |
| Accelerometer | `sensors_plus 7.1.1` | BSD-3 |
| Location | `geolocator 14.0.1` | MIT |
| Share | `share_plus 13.3.1` | BSD-3 |
| Folders | `path_provider 2.1.7` | BSD-3 |
| Icons | `cupertino_icons 2.0.0` | MIT |
| Dev only | `flutter_lints 6.0.0`, `flutter_launcher_icons 0.14.4` | BSD-3, MIT |

- Rejected: `flutter_blue_plus` (custom licence, paid for commercial use), `flutter_blue_classic` (GPL-3.0), `flutter_bluetooth_serial` (2021, not Dart 3), `flutter_bluetooth_serial_plus` and `bluetooth_classic` (little used), `flutter_compass` (old build files). Not needed: `wakelock_plus`, `shared_preferences`, `flutter_local_notifications` (a few lines of Kotlin or files do it).
- BLE fallback if `universal_ble` fails to build or connect: `flutter_reactive_ble 5.6.0` (BSD-3), behind the same `OBDTransport`.
- HTTP: `dart:io` `HttpClient`; User-Agent `PatrolHUD/1.0` as on iPhone; only the bounding box is sent.

### 3.2 Bluetooth
- **BLE** (`ble_transport.dart`): same behaviour as `BLETransport.swift`.
  - Remembered UUIDs first; else rank by `SerialCharacteristicSelector`; one candidate = subscribe; several = probe each with `ATI` (0.3 s wait, 2.5 s limit, accept a reply with `ELM` or `>`).
  - Errors: "No serial characteristic found", "No candidate answered ATI". Bluetooth off or no adapter = `TransportIsUnavailable`.
  - Backoff `min(2^min(failures,5), 30)` s. Writes one at a time, without response when offered, in chunks of max(20, MTU - 3).
  - iPhone connects with no time limit; here use 20 s attempts in the retry loop.
  - Check the exact `universal_ble` 3.5.1 parameter names on pub.dev before use.
- **Classic SPP** (`classic_transport.dart` + `ClassicBluetoothChannel.kt`): UUID `00001101-0000-1000-8000-00805F9B34FB`; secure socket first, then insecure (cheap ELM327 clones). Connect and read run on their own thread, results are posted to the main thread, `close()` ends a blocked connect.
  - Pairing is done in Android settings (PIN usually 1234 or 0000); the picker says so when the paired list is empty.
- **Adapter picker**: paired Classic devices first, then BLE results; OBD-looking names first, then signal strength. Each row shows "Bluetooth" or "Bluetooth LE". A dual-mode device may appear in both lists.

### 3.3 Manifest and permissions

| Permission | Limits | Asked when |
|---|---|---|
| BLUETOOTH_SCAN (`neverForLocation`), BLUETOOTH_CONNECT | Android 12+ | adapter picker opens or a real session starts |
| BLUETOOTH, BLUETOOTH_ADMIN | `maxSdkVersion=30` | never (granted at install) |
| ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION | all | first use of speed limit, off-road GPS/compass, GPS widgets, GPS acceleration test |
| INTERNET | all | never |
| VIBRATE, POST_NOTIFICATIONS | M2 | first real session |
| FOREGROUND_SERVICE, FOREGROUND_SERVICE_CONNECTED_DEVICE | M2 | never |

- Android 11 and older cannot scan for BLE without location permission and location switched on. There only, the scan button asks for it with a one-line reason; the paired list works without it.
- `android:allowBackup="false"`, label "Patrol HUD", application id `com.patrolhud.app`. No personal names anywhere.

### 3.4 Own Kotlin channels (owner C, registered in `MainActivity.kt`)

| Channel | Methods | Events (`<channel>/events`) |
|---|---|---|
| `patrolhud/classic` | `paired` -> list of `{id, name}`; `open {id}`; `send {bytes}`; `close` | `{type: "data", bytes}`, `{type: "closed", reason}` |
| `patrolhud/screen` | `setAwake {on}` (FLAG_KEEP_SCREEN_ON); `setAllowed {names}`; `actual` -> name | name on every change (DisplayListener, because a 180 degree flip gives no configuration change) |
| `patrolhud/compass` (M2) | `setLocation {lat, lon, altitude}` | `{magnetic, trueHeading, accuracy}`; TYPE_ROTATION_VECTOR + GeomagneticField; trueHeading -1 without a place |
| `patrolhud/alerts` (M2) | `post {id, title, body, critical}`; `cancel {id}` | none |
| `patrolhud/background` (M2) | `start`, `stop` | none |

- **Background**: iPhone keeps the link alive in the background, so M2 adds a foreground service of type `connectedDevice` with a quiet "Connected to adapter" notification. Until then the link may stop when the app is not in front.

### 3.5 Storage
- `settings.json`, `prefs.json` (`hud.highContrast`, `hud.dim`, `dashboard.lastPage`, `offRoad.config`), `Trips/`, `AccelerationRuns/`, cache `SpeedLimitRoads/`, all in private app storage. Write to `.tmp`, flush, rename.
- JSON keys are the Swift keys; decoding is lenient in the same way. A broken file gives defaults, never a crash.
- Demo trips, refuels and runs are never saved. Fuel totals are saved at most every 30 s.

### 3.6 Motion and screen direction
- Android measures the reaction force in m/s2: upright and still = (0, +9.81, 0). `MotionSource` therefore emits `Vector3(-x/9.80665, -y/9.80665, -z/9.80665)`, so upright = (0, -1, 0) as on iPhone. The off-road engine is ported unchanged: **roll + = right side low, pitch + = nose up**.
- Phone axes to screen axes: portrait = (x, y, z); `landscapeRight` = (-y, x, z); `landscapeLeft` = (y, -x, z).
- Names are the iOS interface names (home-button side), which are easy to swap by mistake:

| `ScreenOrientation` | Top of the phone points | Android `Display.rotation` | `requestedOrientation` |
|---|---|---|---|
| portrait | up | ROTATION_0 | PORTRAIT |
| landscapeRight | left | ROTATION_90 | LANDSCAPE |
| landscapeLeft | right | ROTATION_270 | REVERSE_LANDSCAPE |
| both landscapes | either | | SENSOR_LANDSCAPE |
| portrait + both | any | | USER (respects the phone's rotation lock) |

- Check by calculation: top pointing left gives phone gravity (-1, 0, 0); `landscapeRight` turns it into (0, -1, 0) = upright. Unit test all three rows; confirm on a real phone.
- Do not use Flutter's `DeviceOrientation` names or `SystemChrome.setPreferredOrientations`.
- `OrientationPlan` has `allowed` and an optional `request`. Android has no one-time request: call `setAllowed(request)`, and once `actual` is in it (or after the 1 s check) call `setAllowed(allowed)`.
- Sideways, hide the system bars (`SystemUiMode.immersiveSticky`), as iPhone hides its status bar; upright, show them.
- `OrientationController`: notices "offer turn round" 6 s, "refused" 4 s; verify 1 s after a request.

### 3.7 Look
- **Text**: Inter (OFL) for body; Roboto Flex (OFL) with `FontVariation('wdth', 125)`, weight 600 and `FontFeature.tabularFigures()` for numbers; system `monospace` for codes. Sizes, colours, radii, spacing: DESIGN.md sections 3 to 6 and 16, unchanged (1 pt = 1 dp).
- **Icons**: `cupertino_icons` through `HUDIcons` (`hud_icons.dart`), one name per SF Symbol used; missing ones are drawn with `CustomPainter`. No Apple font or symbol file is copied.
- **Glass** (bars, toolbar, capsules only): opaque `surfaceHi` with the DESIGN edge line.
- Text scaling is followed up to the same caps as DESIGN; "reduce motion" = `MediaQuery.disableAnimations`.
- OFL texts and the OpenStreetMap credit appear under Settings > About.
- Launcher icon from `AppIcon-1024.png` with `flutter_launcher_icons` (`android: true`, `min_sdk_android: 24`, adaptive background `#070B0E`); the manifest uses `@mipmap/ic_launcher`.

## 4. Milestones and ownership

Every file has one owner (section 1). A part that needs a change in another part's file asks its owner. **Step 0, all parts:** create your cross-part files as compiling stubs with the final signatures, then fill them in.

### Milestone 1: early APK (connection, dashboard, demo, log sharing)

| Part | Work | Needs |
|---|---|---|
| **A** protocol + model | `core/pid`, `core/elm` (not Consult), `AppModel` without pages, acceleration, speed limit; 165 tests + AppModelDemo 2 | B simulator and reducer, E fuel and trips (for AppModel) |
| **B** Consult + vehicle base | Consult live + metrics, simulator, reducer, alerts, settings codec; 158 tests | A `core_types`, client, parser |
| **C** Android platform + CI | pubspec, `prepare.sh`, `android.yml`, manifest, Kotlin `classic` + `screen`, both transports, scanner, permissions, file stores, share, stubs and fakes; selector tests | interfaces only |
| **D** shell + dashboard | HUDKit, components, root with 5 tabs, upright dashboard with hero dial, side gauges, tiles, fuel card, banners; speed smoothing; 38 tests | E and F stubs |
| **E** fuel, trips and layout core | fuel, tank, trips, trip store, CSV, history, page and orientation rules, LandscapeFit; 101 tests; UI stubs | A `core_types` |
| **F** settings + diagnostics | SettingsView, adapter picker, demo picker, DiagnosticsView with session log share; stubs of its other screens | D components |

- In M1 the screen is fixed upright, and unfinished screens say "Not in this test version yet".
- Order: A `core_types` and D `kit` stubs first (everyone waits for them); then all six in parallel; `AppModel` and `DashboardView` last.
- **Done when**: CI is green and the APK, on a real phone, installs, runs the demo, connects to an adapter and shares the log. The phone part cannot be checked by us; say so when the APK is handed over.

### Milestone 2: full parity

| Part | Work | Needs |
|---|---|---|
| **A** | speed limit core + service, `AppModel` pages, acceleration, speed-limit wiring; 48 tests | C location, E page rules |
| **B** | Consult probe, acceleration test, off-road engine; 43 tests | none |
| **C** | sensors, location, compass, alerts, background service | B off-road engine |
| **D** | red digits + sign, collapsing header, fuel range + refuel, detail sheet, gauge picker, layout editor; picker tests | A speed limit |
| **E** | OrientationController, sideways dashboard, page 2 with editor, graph, pager | D gauges, A pages |
| **F** | trips, acceleration, off-road, fault codes, engine profile, thresholds, custom PIDs, raw console, Consult live and probe | B, C, D charts |

- **Sideways must show all six tiles** (three per side) on every size in the `LandscapeFit` tests; E adds a widget test at 640 x 360, 780 x 360 and 915 x 412 dp that finds all six on screen without scrolling. If 640 x 360 is below what `LandscapeFit` supports, report it to the architect instead of changing the maths.
- **Done when**: CI green with 553 + 21 ported tests (or each missing one listed with a reason) and QA has filled in `docs/ANDROID.md`.

### Behaviour to keep, easy to miss
- **Safety**: allowed services 01 02 03 05 06 07 09 0A 19 1A 21 22 3E; 04 only through the clear-codes flow (rpm sample under 2 s old, under 100 rpm, confirmed); forbidden AT prefixes ATPP ATBRD ATBRT ATMA ATMR ATMT ATWM ATPB.
- **AppModel**: 500 ms tick; poll-plan changes applied in order; a failed Consult session stops and keeps the last error; screen stays on only when the setting is on, readings arrive, the dashboard is visible and the app is in front; `dashboardVisible` settles for 0.5 s.
- **Speed limit**: runs only when switched on, a session is running and the dashboard or Diagnostics is visible; bundled UAE data, then tile cache, then Overpass with failover (8 s); 10 m filter; 500 m radius.
- **Off-road**: 30 Hz motion, 15 Hz display; stops in the background; demo levels never saved.

## 5. CI

**`.github/workflows/android.yml`** (owner C)
```yaml
name: Android
on:
  push:
    branches: [android-flutter]
    paths: ['android_flutter/**', '.github/workflows/android.yml']
  workflow_dispatch:
permissions:
  contents: read
concurrency:
  group: android-${{ github.ref }}
  cancel-in-progress: true
jobs:
  apk:
    runs-on: ubuntu-latest
    timeout-minutes: 40
    env:
      FLUTTER_VERSION: 3.50.4
    defaults:
      run:
        working-directory: android_flutter
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: { distribution: temurin, java-version: '17' }
      - name: Flutter
        working-directory: ${{ runner.temp }}
        run: |
          curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" | tar xJ
          echo "$PWD/flutter/bin" >> "$GITHUB_PATH"
      - uses: actions/cache@v4
        with: { path: ~/.android/debug.keystore, key: android-debug-key-v1 }
      - run: bash tool/prepare.sh
      - run: flutter pub get
      - run: dart run flutter_launcher_icons
      - run: flutter analyze --no-fatal-infos
      - run: flutter test
      - run: flutter build apk --release --build-number ${{ github.run_number }}
      - uses: actions/upload-artifact@v4
        with:
          name: PatrolHUD-android-apk
          path: |
            android_flutter/build/app/outputs/flutter-apk/app-release.apk
            android_flutter/pubspec.lock
          if-no-files-found: error
```
- **`tool/prepare.sh`** (`set -euo pipefail`), needed because this PC has no Flutter:
  1. `flutter create --platforms=android --org com.patrolhud --project-name app "$RUNNER_TEMP/scaffold"`, then `rsync -a --ignore-existing "$RUNNER_TEMP/scaffold/android/" android/`. Our manifest and Kotlin files win; Gradle files come from the template and give the id `com.patrolhud.app`.
  2. Copy `AppIcon-1024.png` and `uae-speedlimits.bin` to `assets/`, and `jumeirah-fixture.bin` to `test/fixtures/`.
  3. Fetch the fonts from `google/fonts` at commit `dbfdcd6cf817c18d0ea706577a40d9c490f2d821` (percent-encode `[`, `]`, `,`) and stop unless `git hash-object` matches: `ofl/inter/Inter[opsz,wght].ttf` = `047c92f6e2212473dc436020afed689527076d44`; `ofl/robotoflex/RobotoFlex[GRAD,XOPQ,XTRA,YOPQ,YTAS,YTDE,YTFI,YTLC,YTUC,opsz,slnt,wdth,wght].ttf` = `2a11e4cd5588a89e0047140b09c912059d1a150f`; and each `OFL.txt`.
  4. If `~/.android/debug.keystore` is missing, create it with `keytool` (alias `androiddebugkey`, password `android`).
  - Everything it creates is in `android_flutter/.gitignore`, together with `.dart_tool/` and `build/`.
- **Debug key**: without the cache every build would have a new key and Android would refuse to update the installed app. GitHub drops caches unused for 7 days; after that the app must be uninstalled once, which deletes its trips and settings.
- The first green run's `pubspec.lock` is committed by C, so later builds use the same packages.
- If the release build fails in R8 or the app closes at start: add `-dontwarn`/`-keep` rules in `android/app/proguard-rules.pro` for the class named in the error.

**Existing `ci.yml`: yes, it would start.** Its `push` has only `paths-ignore` for docs, so every Dart push to `android-flutter` starts `core-linux` and the macOS `ios` job. Minimal fix, committed on `android-flutter` together with or before the first Dart file:
```yaml
on:
  push:
    branches-ignore: ['android-flutter']   # add this line, keep paths-ignore
```
- A pull request from the branch would still start them. If one is opened, add `'android_flutter/**'` and `'.github/workflows/android.yml'` to the `pull_request` `paths-ignore`.

## 6. Dart rules (nothing can be compiled locally)

**Types**
- Annotate all public members, and all generics: `<int>[]`, `<String, Object?>{}`. No `dynamic`; read JSON through `Object?` with `is` checks.
- Avoid `!` and `late`. Copy a nullable field to a local variable before testing it (fields are not promoted).
- `switch` on enums and sealed types lists every case, without `default`, so the analyzer finds gaps.
- No macros, no code generation, no `part` files, no extension types.

**Numbers and bytes**
- `/` always gives a `double`; use `~/` for whole numbers. Dart `%` is never negative, Swift's can be, so use `remainder()` where the sign matters.
- Bytes are `List<int>`; mask with `& 0xFF`; do signed conversion by hand. Compare byte lists with `deepEquals`, never `==`.
- `round()` is away from zero at .5 in both languages. `toInt()` and `round()` throw on NaN and infinity: check `isFinite` first. Swift `Int(x)` = `truncate()`.
- `toStringAsFixed` can print `-0`; test it. CSV and JSON always use a decimal point.
- Dates: UTC inside, `toLocal()` only for display.

**Async**
- One `StreamController` per stream, created in the constructor, closed in `close()`. Check `isClosed` before `add`.
- Keep every `StreamSubscription` and `Timer` in a field and cancel it in `dispose`/`close`. Wrap unwaited futures in `unawaited()` and handle their errors.
- After each `await` in a widget: `if (!mounted) return;`. In the session: check the `CancelToken`.
- Dart code between two `await`s cannot be interrupted, but state can change across an `await`: read it again. Use a future queue where Swift used an actor to keep order.
- Tests move `ManualTimeSource`; no real waiting.

**Flutter**
- Import `ui/kit/material.dart`, never `package:flutter/material.dart` or `cupertino.dart`.
- No deprecated calls: `color.withValues(alpha:)`, `WidgetStateProperty`, `PopScope`, `TextScaler`.
- `const` where possible. Create controllers in `initState`, never in `build`. Painters: no allocation of `TextPainter` per frame when the text did not change.
- Wrap text in `Flexible`/`FittedBox` where the iPhone shrinks it; an overflow fails the widget tests.
- Only package calls that were checked on pub.dev for the pinned version. Unsure about an API: use the simpler, older one.

**Before handing in**: read the file once as the analyzer would (imports used, brackets, `required`, return on every path, missing cases) and list which Swift tests were ported, `ported / Swift`.

## 7. Open risks
- Nothing here has been compiled: `interfaces.dart`, the package set together, and `universal_ble` with the current Android build tools are first proven by CI.
- Real-phone checks nobody can do from here: BLE and Classic with real adapters, sensor signs when sideways, background service, battery saving of different brands.
- Text width differs slightly from Apple's font; sizes stay, and tight places shrink to fit.
- Android phones differ in size and cut-outs far more than iPhones; `LandscapeFit` gets the real safe areas from `MediaQuery.viewPadding`.
