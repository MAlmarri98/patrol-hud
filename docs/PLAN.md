# PATROL HUD: Technical Plan

Status legend: `planned` | `built` | `changed`. Owner of this file: architect. Visual spec: `docs/DESIGN.md` (ui-ux-designer). Android version: `docs/ANDROID_PLAN.md`.
Plan date: 2026-12-19. Every item below is `planned` unless it says otherwise.
Status 2026-12-20 (conformance review): WP0-WP9 `built` (stages 1-5 code present; not yet compiled or tested on macOS/CI because the host is Windows). Items that differ from the original plan are marked `changed` and logged in DECISIONS.md.

## 1. Goals and hard rules
- Native iPhone app, iOS 26 minimum, Swift 6 (strict concurrency), SwiftUI, CoreBluetooth, ActivityKit, WidgetKit, Swift Charts, App Intents. No third-party runtime deps, no backend, no analytics. (XcodeGen is a build-time tool only.)
- Works with any ELM327-compatible BLE adapter and any Patrol engine. Nothing is hardcoded to one adapter UUID or one engine.
- **Read-only.** No ECU writes, coding or actuator tests. The only write-like command is mode 04 (clear DTCs). It needs the engine off, verified, plus explicit two-step confirmation.
- **Never invent a value.** Missing, unsupported, stale or errored data shows `--`. The startup sweep and needle smoothing are decorative only: the digits always show the last real sample.
- Host is Windows. All protocol, decoding and state logic lives in a pure-Swift package (`PatrolCore`) that compiles and tests on Linux and Windows. Apple-only code lives in the Xcode targets.

## 2. Repository layout and ownership (work packages)
Every path has exactly **one** owning work package (WP). Other WPs may read or import a path but must not edit it. If you need a change in a file you don't own, ask the owning WP or the architect.

```
/
├─ project.yml                         WP0  XcodeGen spec (all targets defined up front)
├─ Config/
│  ├─ Base.xcconfig                    WP0  shared settings, Swift 6, iOS 26
│  ├─ Signing.xcconfig                 WP0  placeholders; `#include? "Signing.local.xcconfig"`
│  ├─ Features.xcconfig                WP0  PATROL_CARPLAY = NO + derived toggles (sec. 6)
│  └─ Signing.local.xcconfig           (gitignored; user's DEVELOPMENT_TEAM, BUNDLE_ID_PREFIX)
├─ PatrolCore/                         SwiftPM package (no Apple-only imports)
│  ├─ Package.swift                    WP0
│  ├─ Sources/PIDDecoding/             WP1
│  ├─ Sources/ELM327/                  WP2
│  ├─ Sources/VehicleState/            WP3
│  ├─ Sources/OBDSimulator/            WP4
│  └─ Tests/{PIDDecodingTests,ELM327Tests,VehicleStateTests,OBDSimulatorTests,IntegrationTests}/
│                                      each owned by the WP of the matching source target; IntegrationTests = WP4
├─ App/                                iOS app target "PatrolHUD"
│  ├─ PatrolHUDApp.swift, AppDelegate.swift, AppModel.swift      WP6
│  ├─ Services/                        WP6
│  ├─ Transport/                       WP6  (BLE)
│  ├─ UI/                              WP5
│  ├─ LiveActivity/                    WP7
│  ├─ CarPlay/                         WP8  (every file wrapped in #if CARPLAY_DRIVING_TASK)
│  ├─ Resources/                       WP5 (Assets, sounds), WP0 creates the folder
│  ├─ PatrolHUD.entitlements           WP0
│  └─ PatrolHUD-CarPlay.entitlements   WP8
├─ Shared/                             compiled into App + Widget
│  ├─ HUDKit/                          WP5
│  └─ Activity/                        WP7
├─ Widget/                             widget extension "PatrolHUDWidget"   WP7
├─ AppTests/                           app unit tests (UI-free)  per-file owner listed in sec. 8
├─ scripts/                            WP9
├─ .github/workflows/                  WP9
├─ .gitignore                          WP0
└─ docs/  INDEX.md, PLAN.md, DECISIONS.md (architect) | DESIGN.md (ui-ux-designer) | INSTALL.md, FIRST_DRIVE.md, TESTING_LIMITS.md, README (documenter)
```

| WP | Scope | Stage | Depends on |
|---|---|---|---|
<!-- Status 2026-12-20: every WP below is `built`. -->
| WP0 | Skeleton: project.yml, xcconfigs, Package.swift, every file in sec. 3-6 created with the signatures below and stub bodies so it compiles | 1 (first, small) | none |
| WP1 | PIDDecoding: formulas, bitmaps, DTC decode, custom formula parser | 1 | WP0 |
| WP2 | ELM327: buffering, parsing, client, negotiation, scheduler, rate meter, backoff, raw policy, clear guard, `OBDSession` | 1 (core + demo path), 2 (fallback hardening, raw console, DTC) | WP0, WP1 |
| WP3 | VehicleState: reducer, staleness, formatter, peak hold, alerts, trips, CSV, stores, throttles, settings | 1 (reducer, formatter, peak hold), 3 (alerts, trips, CSV) | WP0, WP1 |
| WP4 | OBDSimulator + IntegrationTests | 1 | WP0, WP1; integration tests need WP2 |
| WP5 | HUDKit + all phone screens (per DESIGN.md) | 1 (dashboard), 2 (diagnostics, console, faults), 3 (trips, alerts settings) | WP0, DESIGN.md |
| WP6 | App shell, AppModel, BLE transport, services (settings, alerts, screen awake, widget snapshot) | 1 (demo), 2 (BLE), 3 (alerts/trips services) | WP0, WP2, WP3 |
| WP7 | Live Activity, systemSmall widget, App Intents | 4 | WP3, WP5 (HUDKit), WP6 |
| WP8 | CarPlay Phase B (flagged) | 5 | WP3, WP5, WP6 |
| WP9 | CI workflows, scripts | 1 (test CI), 4 (archive jobs) | WP0 |

## 3. PatrolCore package (WP0 writes the signatures, owners fill them in)
`Package.swift`: `swift-tools-version:6.2`, platforms `.iOS(.v26), .macOS(.v15)`. Library products: `PIDDecoding`, `ELM327`, `VehicleState`, `OBDSimulator`.
- Dependency graph, acyclic: `PIDDecoding` <- `ELM327` <- `VehicleState`. `OBDSimulator` depends on `PIDDecoding` + `ELM327`.
- Shared value types (`MetricKey`, `Sample`, `Reading`, `EngineStatus`, `Scenario`, ...) live in `PIDDecoding/CoreTypes.swift`, **owned by WP0**, so every target can use them without a cycle.
- Tests use **Swift Testing** (`import Testing`), which ships with Swift 6 toolchains on Linux, Windows and macOS.
- Imports allowed: the Swift stdlib and `Foundation` only (no os.log, Combine, CoreBluetooth or SwiftUI).

### 3.0 CoreTypes (WP0, file `Sources/PIDDecoding/CoreTypes.swift`; changes need architect approval)
```swift
public struct PID: Hashable, Sendable, Codable { public let mode: UInt8; public let code: UInt8 }   // e.g. 0x01,0x0C
public enum MetricID: String, CaseIterable, Sendable, Codable {
  case rpm, coolant, speed, voltage, load, intakeTemp, throttle, maf, timing, stft1, ltft1 }
public enum MetricKey: Hashable, Sendable, Codable { case standard(MetricID); case custom(UUID) }
public enum PollClass: Sendable, Codable { case fast, medium, slow, verySlow }   // intervals in 3.2 scheduler
public struct Sample: Sendable, Equatable { public let key: MetricKey; public let value: Double; public let date: Date }
public struct Reading: Sendable, Equatable, Codable { public var value: Double?; public var date: Date?; public var status: Status
  public enum Status: Sendable, Codable { case fresh, stale, unsupported, missing } }
public enum EngineStatus: String, Sendable, Codable { case running, off, unknown }   // running: fresh rpm >= 300
public enum Scenario: String, Sendable, Codable, CaseIterable { case coldStart, idle, driving, overheating, lowVoltage, disconnection }
public protocol TimeSource: Sendable { func now() -> Date; func sleep(for: Duration) async throws }
public struct SystemTimeSource: TimeSource { public init() }
public final class ManualTimeSource: TimeSource, @unchecked Sendable {   // tests: advance(by:) resumes sleepers deterministically
  public init(start: Date); public func advance(by: Duration) async }
public protocol LogSink: Sendable { func log(_ e: LogEntry) }
public struct LogEntry: Sendable { public let date: Date; public let level: Level; public let category: Category; public let message: String
  public enum Level: Sendable { case debug, info, warning, error }
  public enum Category: Sendable { case transport, elm, session, alert, trip } }
```

### 3.1 PIDDecoding (WP1)
```swift
public struct MetricSpec: Sendable {
  public let id: MetricID; public let pid: PID; public let name: String; public let unit: String
  public let dataBytes: Int; public let range: ClosedRange<Double>; public let decimals: Int; public let pollClass: PollClass
  public func decode(_ data: [UInt8]) -> Double?          // nil if too few bytes or result out of physical range
}
public enum StandardPIDs { public static let all: [MetricSpec]; public static func spec(_ id: MetricID) -> MetricSpec }
```
Formulas (A,B = data bytes after the `41 xx` echo). Each must have unit tests at min, max and one known value:
| Metric | PID | Formula | Class |
|---|---|---|---|
| rpm | 010C | (256A+B)/4 | fast |
| speed | 010D | A km/h | medium |
| throttle | 0111 | A*100/255 % | medium |
| load | 0104 | A*100/255 % | medium |
| coolant | 0105 | A-40 °C | slow |
| voltage | 0142 | (256A+B)/1000 V; fallback `ATRV` ("12.6V") | slow |
| intakeTemp | 010F | A-40 °C | verySlow |
| maf | 0110 | (256A+B)/100 g/s | slow |
| timing | 010E | A/2-64 ° | slow |
| stft1 / ltft1 | 0106 / 0107 | (A-128)*100/128 % | verySlow |

```swift
public struct SupportedPIDs: Sendable, Equatable, Codable {
  public init()
  public mutating func merge(base: UInt8, bitmap: [UInt8])   // base 0x00/0x20/0x40, 4 bytes
  public func supports(_ code: UInt8) -> Bool                  // mode 01
  public func shouldQuery(nextBase base: UInt8) -> Bool        // bit 0x20/0x40 set
}
public struct DTC: Hashable, Sendable, Codable { public let code: String; public let kind: Kind   // "P0123"
  public enum Kind: Sendable, Codable { case stored /*03*/, pending /*07*/ }
  public static func decode(_ hi: UInt8, _ lo: UInt8, kind: Kind) -> DTC? }   // 0x0000 -> nil
public struct FormulaExpression: Sendable, Codable {          // custom PIDs: A..H, numbers, + - * / ( )
  public init(parsing text: String) throws(FormulaError)
  public func evaluate(_ bytes: [UInt8]) -> Double?            // nil on missing byte or divide by zero
}
public struct CustomPID: Identifiable, Sendable, Codable {
  public var id: UUID; public var name: String; public var unit: String
  public var header: String?        // optional ATSH value, e.g. "7E1"
  public var command: String        // hex, e.g. "2101" or "221234"; must pass RawCommandPolicy
  public var dataOffset: Int        // index of byte A after the positive-response echo bytes
  public var formula: FormulaExpression; public var range: ClosedRange<Double>
  public var pollClass: PollClass   // .slow or .verySlow only
  public var enabled: Bool }
```
No Nissan-specific PIDs ship (no gearbox temp etc.). The user adds them as `CustomPID`.

### 3.2 ELM327 (WP2)
```swift
// Transport contract, implemented by BLETransport (app) and SimulatedELM327.
public protocol OBDTransport: Sendable {
  var states: AsyncStream<TransportState> { get }   // created once per instance; single consumer = OBDSession
  var inbound: AsyncStream<[UInt8]> { get }         // arbitrary chunking (BLE notifications)
  func open() async throws(TransportError)          // returns when writable; may wait indefinitely for the device (BLE pending connect); cancellable
  func close() async
  func send(_ bytes: [UInt8]) async throws(TransportError)   // transport handles MTU chunking
}
public enum TransportState: Sendable, Equatable { case idle, connecting, connected(name: String), disconnected(reason: String?), unavailable(TransportUnavailable) }
public enum TransportUnavailable: Sendable, Equatable { case bluetoothOff, unauthorized, unsupported, noAdapterSelected }
public enum TransportError: Error, Sendable, Equatable { case notConnected, unavailable(TransportUnavailable), noSerialCharacteristic, writeFailed(String), cancelled }
// Implementers expose `states`/`inbound` as `nonisolated let` streams (actors) or immutable lets (classes).

public struct ResponseAccumulator: Sendable {        // buffers until '>'; strips \0, \r\n -> line breaks
  public mutating func append(_ bytes: [UInt8]) -> [String]   // zero or more complete raw responses
  public mutating func reset() }
public enum ELMResponse: Sendable, Equatable {
  case ok, text(String)                 // ATI, ATDPN, ATRV, ...
  case data([[UInt8]])                  // one payload per ECU line; ISO-TP multi-frame reassembled
  case noData, unableToConnect, busInitError, stopped, canError, bufferFull, busBusy, unknownCommand /* "?" */
  case error(String) }
public enum ResponseParser {
  // Strips "SEARCHING...", "BUS INIT: ...OK", echo lines. Accepts spaced/unspaced hex. Handles CAN multi-frame
  // ("00A" + "0:" "1:" lines). For OBD requests keeps only lines whose first bytes match (mode+0x40, pid); the rest are dropped.
  public static func parse(_ raw: String, for command: String) -> ELMResponse }
public enum OBDProtocol: Int, Sendable, Codable, CaseIterable { case auto = 0, j1850pwm, j1850vpw, iso9141, kwpSlow, kwpFast, can11_500, can29_500, can11_250, can29_250
  public init?(atdpn: String)            // "A6" / "6"
  public var isCAN: Bool; public var isKLine: Bool; public var defaultHeader: String?   // verify vs ELM327 datasheet
  public var initTimeout: Duration; public var requestTimeout: Duration }            // K-line: long init (~12 s) and ~3 s requests

public actor ELM327Client {               // ONE request in flight, always
  public init(transport: any OBDTransport, time: any TimeSource, log: any LogSink)
  public func send(_ command: String, timeout: Duration) async throws(ELMError) -> ELMResponse }
public enum ELMError: Error, Sendable, Equatable { case timeout, disconnected, transport(TransportError), stoppedTwice }
```
Client rules: clear the accumulator before each send. Append `\r`. On `STOPPED`, retry once. On timeout, wait up to 1 s for a late `>`, then discard it; late or mismatched responses never get attributed to the next request (the parser echo check also enforces this).

```swift
// Pure, synchronous: unit-testable without I/O.
public struct NegotiationMachine: Sendable {
  public init(remembered: OBDProtocol?)
  public enum Step: Sendable, Equatable { case send(String, timeout: Duration), succeeded(OBDProtocol), failed(reason: String) }
  public mutating func start() -> Step
  public mutating func next(after: Result<ELMResponse, ELMError>) -> Step }
```
Sequence:
1. If a protocol is remembered: `ATZ`, `ATE0`, `ATL0`, `ATS0`, `ATH0`, `ATSP{n}`, `0100`. If that fails, fall through to step 2.
2. Full init: `ATZ` (1.5 s), `ATE0`, `ATL0`, `ATS0`, `ATH0`, `ATSP0`, `0100` (10 s timeout, tolerates SEARCHING), then `ATDPN`, which is logged and its result remembered.
3. If `0100` fails (NO DATA, UNABLE TO CONNECT, BUS INIT ERROR, timeout): for n in [3,4,5,6,7,8,9], send `ATSP{n}` + `0100` with `n.initTimeout`. Stop at the first positive `41 00`.
4. If everything fails: `.failed`. The session backs off and retries (ignition may be off).
Also on success: `ATI` (version, for diagnostics), `0100`/`0120`/`0140` bitmaps, and `0142` support decides voltage source = PID or `ATRV`.

```swift
public struct PollItem: Sendable, Equatable { public let key: MetricKey; public let command: String; public let header: String?; public let pollClass: PollClass }
public struct PollScheduler: Sendable {       // deadline-based, deterministic
  public init(items: [PollItem])              // only supported/enabled items; never unsupported ones
  public mutating func next(now: Date) -> PollItem   // most overdue by (now-last)/interval; fall back to fast
  public mutating func didComplete(_ item: PollItem, at: Date) }
// Intervals: fast = every free slot, medium 0.5 s, slow 3 s, verySlow 5 s. Expected ratio at ~5 req/s: rpm >= 2x speed >= slow.
public struct SampleRateMeter: Sendable { public mutating func record(_ key: MetricKey, at: Date); public func rate(_ key: MetricKey?, now: Date) -> Double }  // 5 s window, nil key = total
public struct BackoffPolicy: Sendable { public init(base: Duration = .seconds(1), max: Duration = .seconds(60)); public mutating func nextDelay() -> Duration; public mutating func reset() }  // x2 + jitter
public enum RawCommandPolicy {
  public static func validate(_ cmd: String) -> Result<RawCommand, RawRejection> }
public struct RawCommand: Sendable { public let text: String; public let requiresReinit: Bool }   // ATZ/ATD/ATWS/ATE/ATL/ATS/ATH/ATSP/ATCAF/ATSH -> reinit after console
public enum RawRejection: Error, Sendable { case writeService(UInt8), forbiddenAT(String), clearUseDedicatedFlow, malformed }
// Allowed OBD services: 01,02,03,05,06,07,09,0A,19,21,22. Rejected: 04 (use clear flow), 08,10,11,14,27,2E,2F,31,34-37,3B,3D and anything else.
// Rejected AT: ATPP* (EEPROM), ATBRD/ATBRT, ATMA/ATMR/ATMT (monitor floods), ATWM, ATPB. Other AT allowed.
public enum ClearDTCGuard {                  // engine verified OFF = an rpm sample < 2 s old (proves ECU responds) with value < 100
  public static func check(lastRPM: Sample?, confirmed: Bool, now: Date) -> Result<Void, ClearDTCError> }
  // nil or old sample -> .engineStateUnknown; >= 100 -> .engineRunning; !confirmed -> .notConfirmed. Session fetches a fresh 010C first.
public enum ClearDTCError: Error, Sendable { case engineRunning, engineStateUnknown, notConfirmed, failed(String) }

public actor OBDSession {
  public init(transport: any OBDTransport, settings: SessionSettings, time: any TimeSource = SystemTimeSource())
  public var events: AsyncStream<SessionEvent> { get }       // single consumer: AppModel
  public func start()                                        // connect -> negotiate -> discover -> poll; auto-reconnect w/ BackoffPolicy on errors
  public func stop() async
  public func update(settings: SessionSettings)              // custom PIDs, enabled metrics
  public func readDTCs() async throws(SessionError) -> [DTC] // modes 03 + 07, queued between polls
  public func clearDTCs(confirmed: Bool) async throws(ClearDTCError)   // mode 04 only after ClearDTCGuard passes
  public func sendRaw(_ text: String) async throws(SessionError) -> String  // policy-checked, raw text minus '>'
  public func setConsoleMode(_ on: Bool) async   // on: pause polling; off: re-init if any requiresReinit command ran, then resume
}
public struct SessionSettings: Sendable, Codable { public var rememberedProtocol: OBDProtocol?; public var customPIDs: [CustomPID]; public var disabledMetrics: Set<MetricID> }
public enum SessionEvent: Sendable { case state(SessionState), sample(Sample), unsupported(MetricKey), diagnostics(Diagnostics), protocolLearned(OBDProtocol), log(LogEntry) }
public enum SessionState: Sendable, Equatable { case idle, connecting, initializing(String), negotiating(OBDProtocol?), discovering, polling, waitingForECU(retryIn: Duration), reconnecting(attempt: Int, retryIn: Duration), unavailable(TransportUnavailable) }
public enum SessionError: Error, Sendable { case notReady, rejected(RawRejection), elm(ELMError), noData }
public struct Diagnostics: Sendable, Equatable { public var adapterName: String?; public var elmVersion: String?; public var protocolDescription: String?
  public var voltageSource: VoltageSource; public var totalRateHz: Double; public var rateHz: [MetricKey: Double]
  public var supported: SupportedPIDs; public var timeouts: Int; public var noData: Int; public var lastError: String? }
public enum VoltageSource: Sendable, Equatable { case pid0142, atrv, none }
```
Session error handling:
- Backoff applies only to *failures*: transport errors, init or negotiation failure, or 3 consecutive timeouts (then a fast re-init, and a transport reopen if that also fails).
- Waiting for an absent adapter is `open()` blocking. It does not count as a failure.
- A NO DATA for one PID 3 times in a row demotes it to `.unsupported` for the rest of the session.
- User commands (DTC, raw, clear) wait in a priority queue that runs between polls. Polling pauses while the raw console is open, and the session re-inits after any `requiresReinit` command.
- Custom PIDs with a header: `ATSH x` -> request -> `ATSH defaultHeader`.

### 3.3 VehicleState (WP3)
```swift
public enum ConnectionStatus: String, Sendable, Codable { case demo, disconnected, connecting, connected, polling }
public enum AlertLevel: Int, Sendable, Codable, Comparable { case none, warning, critical }
public enum RPMBand: String, Sendable, Codable { case idle, cruise, high
  public static func classify(_ rpm: Double?, profile: EngineProfile) -> RPMBand? }
public struct EngineProfile: Sendable, Codable, Equatable {   // user-editable, approximate presets, not Nissan specs
  public var name: String; public var gaugeMaxRPM: Double; public var redlineRPM: Double; public var idleMaxRPM: Double; public var highMinRPM: Double
  public static let petrol48, petrol45, diesel30: EngineProfile }   // e.g. 7000/6000/1000/4000; diesel 5000/4200/900/3000

public struct VehicleSnapshot: Sendable, Equatable, Codable {
  public var readings: [MetricKey: Reading]; public var engine: EngineStatus; public var connection: ConnectionStatus
  public var alerts: [ActiveAlert]; public var maxAlert: AlertLevel; public var updated: Date
  public func reading(_ k: MetricKey) -> Reading }            // .missing if absent
public struct VehicleStateReducer: Sendable {
  public init(staleAfter: [PollClass: Duration] = [.fast: .seconds(2), .medium: .seconds(3), .slow: .seconds(10), .verySlow: .seconds(15)])
  public mutating func apply(_ e: SessionEvent)               // samples, unsupported, state
  public func snapshot(now: Date, alerts: [ActiveAlert]) -> VehicleSnapshot }   // recomputes staleness
public enum ReadingFormatter { public static func string(_ r: Reading, decimals: Int) -> String }   // "--" unless .fresh
public struct PeakHold: Sendable { public init(hold: Duration = .seconds(3)); public mutating func update(_ v: Double?, at: Date) -> Double? }
// `changed` 2026-12-20: the dashboard marker is drawn by WP5 `PeakTracker` (App/UI/Dashboard/GaugeMotion.swift; 5 s hold, 400 rpm/s decay, per DESIGN.md).
// Core PeakHold stays as a tested utility; AppModel must not keep a second, unused peak value.

public struct ThresholdRule: Identifiable, Sendable, Codable, Equatable {
  public var id: UUID; public var metric: MetricKey; public var warnAbove: Double?; public var critAbove: Double?
  public var warnBelow: Double?; public var critBelow: Double?; public var requiresEngineRunning: Bool; public var hysteresis: Double
  public var isGenericDefault: Bool }   // UI labels it: "Generic default, not a Nissan specification"
public struct AlertSettings: Sendable, Codable, Equatable { public var rules: [ThresholdRule]; public var consecutiveSamples: Int /*3*/; public var renotifyAfter: Duration /*5 min*/
  public static let defaults: AlertSettings }  // coolant warn>105 crit>112 (hyst 2); voltage warn<13.0 / >15.0 running-only (hyst 0.2)
public struct ActiveAlert: Sendable, Codable, Equatable, Identifiable { public var id: UUID /*rule id*/; public var metric: MetricKey; public var level: AlertLevel; public var value: Double; public var since: Date }
public enum AlertTransition: Sendable, Equatable { case raised(ActiveAlert), escalated(ActiveAlert), cleared(UUID) }
public struct AlertEngine: Sendable {
  public init(settings: AlertSettings)
  public mutating func evaluate(_ s: Sample, engine: EngineStatus) -> [AlertTransition]   // N consecutive to raise; N inside (hyst) to clear
  public var active: [ActiveAlert] { get } }

public struct TripRow: Sendable, Codable, Equatable { public var date: Date; public var values: [MetricKey: Double] }   // absent key = no data
public struct Trip: Identifiable, Sendable, Codable { public var id: UUID; public var start: Date; public var end: Date?; public var rows: [TripRow]; public var summary: TripSummary }
public struct TripSummary: Sendable, Codable, Equatable { public var duration: Duration; public var distanceKm: Double?; public var maxRPM: Double?; public var maxCoolant: Double?; public var minVoltage: Double? }
public struct TripRecorder: Sendable {         // auto start: engine running 10 s; auto end: off/disconnected 60 s; 1 Hz rows (last value per second)
  public mutating func apply(_ s: Sample, engine: EngineStatus, now: Date) -> TripEvent?
  public mutating func forceEnd(now: Date) -> Trip? }
public enum TripEvent: Sendable { case started(UUID), ended(Trip) }
public enum CSVExporter { public static func csv(_ t: Trip, names: [MetricKey: (name: String, unit: String)]) -> String }  // ISO8601 time, elapsed_s, one column per metric, empty cell if absent, RFC 4180 quoting
public protocol TripStore: Sendable { func save(_ t: Trip) throws; func list() throws -> [TripSummaryRef]; func load(_ id: UUID) throws -> Trip; func delete(_ id: UUID) throws }
public struct TripSummaryRef: Sendable, Codable, Identifiable { public var id: UUID; public var start: Date; public var summary: TripSummary }
public final class FileTripStore: TripStore, @unchecked Sendable { public init(directory: URL) }   // one JSON per trip + index.json

public struct ChangeThrottle: Sendable {      // Live Activity / widget: publish only on meaningful change
  public init(minInterval: Duration, heartbeat: Duration, deltas: [MetricKey: Double])
  public mutating func shouldPublish(_ s: VehicleSnapshot, now: Date) -> Bool }
  // LA: min 5 s, heartbeat 60 s, coolant 2 °C, voltage 0.2 V; alert/engine/connection change bypasses minInterval
public struct RefreshGate: Sendable { public init(minInterval: Duration); public mutating func allow(now: Date) -> Bool }   // CarPlay: 10 s, never bypassed

public struct GaugeLayout: Sendable, Codable, Equatable { public var left: MetricKey; public var right: MetricKey; public var strip: [MetricKey] /*<= 6*/
  public static let `default`: GaugeLayout }   // center = RPM arc + speed (fixed); left coolant, right voltage; strip load, throttle, IAT, MAF, timing, STFT
public struct AppSettings: Sendable, Codable, Equatable {
  public var session: SessionSettings; public var alerts: AlertSettings; public var layout: GaugeLayout; public var engine: EngineProfile
  public var transport: TransportChoice; public var adapter: AdapterRecord?; public var keepAwake: Bool; public var nightMode: NightMode
  public static let defaults: AppSettings }
public enum TransportChoice: Sendable, Codable, Equatable { case demo(Scenario), bluetooth }
public struct AdapterRecord: Sendable, Codable, Equatable { public var peripheralID: UUID; public var name: String; public var serviceUUID: String?; public var writeUUID: String?; public var notifyUUID: String? }
public enum NightMode: String, Sendable, Codable { case auto, on, off }
```
The remembered protocol is stored only in `SessionSettings.rememberedProtocol`. AppModel writes it when it receives `SessionEvent.protocolLearned`.

### 3.4 OBDSimulator (WP4)
```swift
public actor SimulatedELM327: OBDTransport {
  public init(scenario: Scenario, options: SimOptions = .init(), time: any TimeSource = SystemTimeSource())
  public func setScenario(_ s: Scenario) }
public struct SimOptions: Sendable { public var failAutoDetect = false; public var workingProtocol: OBDProtocol = .can11_500
  public var kLineInitDelay: Duration = .seconds(3); public var supportsPID42 = true; public var splitChunkSize: ClosedRange<Int> = 1...20
  public var responseLatency: Duration = .milliseconds(60); public var seed: UInt64 = 1 }
```
- Behaves like a real ELM327 at the text level: echo until ATE0, `SEARCHING...`, `BUS INIT: ...OK` on K-line, `NO DATA` for unsupported PIDs, `?` for unknown commands. Bitmaps are consistent with the PIDs it supports, and responses arrive split into random chunks.
- Scenarios are time-based physical models:
  - coldStart: coolant climbs from 15 °C.
  - idle: about 750 rpm.
  - driving: rpm and speed cycles.
  - overheating: coolant ramps past 112 °C.
  - lowVoltage: 12.4 V while running.
  - disconnection: closes the transport periodically, and `open()` fails twice before it succeeds.
- Mode 03/07 return a fixed set of demo DTCs. Mode 04 clears them.
- IntegrationTests run `OBDSession` against the simulator with a manual `TestTimeSource` for every scenario: fallback to protocol 3 with slow init, alert raise/clear, ATRV fallback, reconnect with backoff, and no values after disconnect (stale -> `--`).

### 3.5 WP0 contract deltas (as built, 2026-12-19; the stub source is authoritative where it differs from 3.0-3.4)
- Public memberwise-style `init`s on every cross-module value type (Swift does not synthesize public inits).
- `Equatable` added to `SessionSettings`, `CustomPID`, `FormulaExpression`, `RawCommand`, `RawRejection`, `ClearDTCError` and `SessionError`. `PollClass` is `Hashable`.
- New `FormulaError` (thrown by `FormulaExpression.init(parsing:)`). `FormulaExpression` is `Codable` as its source text.
- `PollScheduler.next(...)` returns an optional (nil means nothing is due).
- `OBDSession.events` is a `nonisolated let` stream, built with `AsyncStream.makeStream`. The same pattern applies to transport `states`/`inbound`.
- `AlertLevel` is `Comparable` through a manual `<` (none < warning < critical).
- `LogEntry.Level` and `LogEntry.Category` have `String` raw values.
- Added `NullLogSink`, `Duration.timeInterval`, `Date.adding(_:)`, `ManualTimeSource.pendingSleepers` (test aid), `TripStoreError`, `AlertSettings.coolantRuleID` / `voltageRuleID` and `PID.command` (for example "010C").
- App/Shared: `WidgetSnapshot` is `Sendable` and `Equatable`, and `PatrolActivityAttributes.ContentState` is `Sendable`. `AppModel` has an internal `init(settingsStore:trips:)` for tests (`shared` uses it), and `trips` is a `let`.
- App helper types: `CharacteristicInfo` (with `Prop`), `SerialCandidate`, `DiscoveredAdapter`, `LastReadingsEntry` / `LastReadingsProvider`, and `LiveActivityController.contentState(for:profile:)` (static, pure, used by `LiveActivityMappingTests`).
- `Tests/PIDDecodingTests/CoreTypesTests.swift` is owned by WP0. The other test targets hold placeholder files that their WP replaces.

## 4. App target "PatrolHUD" (Apple frameworks)
### 4.1 Shell and services (WP6)
```swift
@MainActor @Observable final class AppModel {
  static let shared: AppModel
  private(set) var snapshot: VehicleSnapshot; private(set) var sessionState: SessionState; private(set) var diagnostics: Diagnostics
  private(set) var log: [LogEntry]   /* ring buffer 500 */;  var settings: AppSettings   // didSet persists + pushes to session
  func startSession(); func stopSession()
  func readDTCs() async throws -> [DTC]; func clearDTCs(confirmed: Bool) async throws(ClearDTCError); func sendRaw(_ s: String) async throws -> String
  func setConsoleMode(_ on: Bool)            // RawConsoleView onAppear/onDisappear
  func addSink(_ s: any SnapshotSink)
  var trips: any TripStore { get } }
@MainActor protocol SnapshotSink: AnyObject { func publish(_ snapshot: VehicleSnapshot, transitions: [AlertTransition]) }
```
- AppModel owns `OBDSession`, `VehicleStateReducer`, `AlertEngine`, `TripRecorder` and `PeakHold`.
- It ticks staleness at 2 Hz and fans out to the sinks: AlertNotifier, SharedSnapshotWriter, LiveActivityController, and CarPlay (when the flag is on).
- Transport: `TransportChoice.demo` -> `SimulatedELM327`, `.bluetooth` -> `BLETransport`. CoreBluetooth is created lazily, so the Simulator and tests never touch it.
- Changing `settings.transport` from demo to demo only calls `setScenario` (a live switch). Any other change stops the session and restarts it with the new transport.
- `App/PatrolHUDApp.swift`: `@main`, `@UIApplicationDelegateAdaptor`, root scene, `scenePhase` handling.
- `App/AppDelegate.swift`: handles `launchOptions[.bluetoothCentrals]` (creates the BLE transport early for state restoration), notification delegate, and, under `#if CARPLAY_DRIVING_TASK`, `application(_:configurationForConnecting:options:)` returning the CarPlay scene config for role `.carTemplateApplication`.
- `App/Services/SettingsStore.swift`: JSON in Application Support, file protection `.completeUntilFirstUserAuthentication` (needs to work while locked and in CarPlay).
- `App/Services/AlertNotifier.swift` (SnapshotSink):
  - Sends a local `UNNotification` (category `alert`) on raise or escalate, with a re-notify cooldown.
  - Plays a sound with AVAudioPlayer in the foreground. The audio session is activated only while playing, `.playback` + `.duckOthers`, and deactivated afterwards.
  - Requests authorization on first session start.
- `App/Services/ScreenAwakeController.swift`: `isIdleTimerDisabled = keepAwake && polling && foreground`.
- `App/Services/SharedSnapshotWriter.swift` (SnapshotSink):
  - Writes a `WidgetSnapshot` to the App Group at most once per 60 s and at session end.
  - Calls `WidgetCenter.reloadTimelines(ofKind:)` at most once per 15 min and at session end.
- `App/Services/AppFileLocations.swift`: Application Support / App Group URLs and file protection helpers.

### 4.2 BLE transport (WP6)
- `App/Transport/BLETransport.swift`: `final class BLETransport: NSObject, OBDTransport, @unchecked Sendable`.
  - Uses its own serial queue and `CBCentralManager(options: [RestoreIdentifierKey: "patrolhud.central"])`.
  - Restores the remembered peripheral via `retrievePeripherals(withIdentifiers:)`.
  - `open()` issues a pending `connect` with no timeout (iOS completes it in the background when the adapter appears), then discovers. On disconnect it re-issues the pending connect.
  - Chunks writes to `maximumWriteValueLength(for:)` and prefers `.withoutResponse`.
- `App/Transport/SerialCharacteristicSelector.swift`: pure ranking over `struct CharacteristicInfo { service: String; uuid: String; properties: Set<Prop> }`.
  - Skips SIG services (1800, 1801, 180A, 180F).
  - Prefers a single characteristic with notify+write, then a notify+write pair in the same service.
  - Common UUIDs (FFF0, FFE0, 18F0, E7810A71-...) are ranking hints only.
  - If several candidates remain, probe each with `ATI\r` and expect "ELM" within 2 s.
  - Caches the winner in `AdapterRecord` and re-validates it on connect.
- `App/Transport/BLEScanner.swift`: foreground-only `scanForPeripherals(withServices: nil)` for the picker. It lists every device by RSSI and shows name hints (OBD, ELM, V-LINK, VEEPEAK, OBDLINK, VGATE, VLINKER) first.
- `App/Transport/AdapterStore.swift`: reads and writes `AdapterRecord` via SettingsStore.
- Info.plist (set in project.yml by WP0):
  - `NSBluetoothAlwaysUsageDescription`
  - `UIBackgroundModes: [bluetooth-central]`
  - `NSSupportsLiveActivities: YES`
  - `UIApplicationSceneManifest { UIApplicationSupportsMultipleScenes: YES }`
  - `NSUserActivityTypes` as needed by the intents

### 4.3 Phone UI (WP5; visuals strictly per docs/DESIGN.md)
```
App/UI/RootView.swift                       tab/nav shell: Dashboard | Trips | Faults | Diagnostics | Settings
App/UI/Dashboard/DashboardView.swift        portrait + landscape layouts, TimelineView(.animation) for 60 fps
App/UI/Dashboard/RPMArcGauge.swift          solid tapered arc (`changed` 2026-12-22, Ridge), redline from EngineProfile, peak-hold marker (`changed`: WP5 PeakTracker, reset on long-press and trip start), speed inside
App/UI/Dashboard/SideGauge.swift            coolant / voltage (any MetricKey per GaugeLayout)
App/UI/Dashboard/SecondaryStrip.swift       up to 6 small gauges
App/UI/Dashboard/StartupSweep.swift         decorative needle sweep; digits show "--" during sweep
App/UI/Dashboard/ConnectionBanner.swift     session state, unavailable reasons, demo badge
App/UI/Layout/GaugeLayoutEditor.swift       pick metrics for left/right/strip (supported + custom only)
App/UI/Trips/TripListView.swift, TripDetailView.swift (Swift Charts: rpm, speed, coolant, voltage; ShareLink CSV via Transferable file)
App/UI/Faults/FaultCodesView.swift          stored + pending, read; clear = engine-off check + 2-step destructive confirm
App/UI/Diagnostics/DiagnosticsView.swift    adapter, ELM version, ATDPN, voltage source, true Hz total + per metric, counters, log
App/UI/Diagnostics/RawConsoleView.swift     command field, history, policy rejections shown inline
App/UI/Settings/SettingsView.swift, ThresholdsView.swift (labelled "generic defaults, not Nissan specs"), CustomPIDEditor.swift (with "Test" probe),
                AdapterPickerView.swift, EngineProfileView.swift, DemoScenarioPicker.swift
Shared/HUDKit/HUDTheme.swift                colors, fonts (monospaced digits), glow, night dimming, Reduce Motion
Shared/HUDKit/ArcGaugeShape.swift           segmented arc + ticks (reused by widget, LA, CarPlay renderer)
Shared/HUDKit/MiniArcGauge.swift            small arc for LA small family, widget, CarPlay images
Shared/HUDKit/NeedleSmoother.swift          critically damped interpolation between real samples; snaps when Reduce Motion
Shared/HUDKit/TaperedArc.swift, HUDComponents.swift   Ridge shapes and shared text/stat components (`changed` 2026-12-22)
App/UI/Components/HUDChart.swift, HUDControls.swift, HUDList.swift   Ridge charts, buttons, list rows (`changed` 2026-12-22)
```
Smoothing applies to the arc and needle only. Numbers show the latest real sample through `ReadingFormatter`.

### 4.4 Live Activity, widget, intents (WP7, stage 4)
```swift
// Shared/Activity/PatrolActivityAttributes.swift (App + Widget)
struct PatrolActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable { var coolant: Double?; var voltage: Double?; var rpmBand: RPMBand?; var engine: EngineStatus
    var alertLevel: AlertLevel; var alertText: String?; var connection: ConnectionStatus; var updated: Date }
  var title: String }   // "PATROL HUD"
// Shared/Activity/WidgetSnapshot.swift + AppGroup.swift
struct WidgetSnapshot: Codable { var coolant: Double?; var voltage: Double?; var rpm: Double?; var speed: Double?; var alertLevel: AlertLevel; var updated: Date }
enum AppGroup { static let id: String /* from Info.plist key PatrolAppGroupID = $(APP_GROUP_ID) */; static func snapshotURL() -> URL? }
```
- `App/LiveActivity/LiveActivityController.swift` (SnapshotSink):
  - `start()`, `end()`, and updates gated by `ChangeThrottle`.
  - `staleDate = now + 2 min`. Views show `--` when `context.isStale`.
  - Ends the activity on session stop.
  - The system ends activities after about 8 h. If the session is still polling when that happens, the controller starts a new activity on the next foreground or next intent. It never loops in the background.
  - If `ActivityAuthorizationInfo().areActivitiesEnabled` is false, it logs that and does nothing else.
- `App/LiveActivity/SessionIntents.swift`:
  - `StartPatrolSessionIntent: LiveActivityIntent` calls `AppModel.shared.startSession()` and starts the activity. A LiveActivityIntent runs in the app process, which allows starting while backgrounded.
  - `StopPatrolSessionIntent`.
  - `PatrolShortcuts: AppShortcutsProvider`, used for the Shortcuts automation "When CarPlay connects".
- `Widget/PatrolWidgetBundle.swift`: `@main` bundle containing the two below.
- `Widget/PatrolLiveActivity.swift`:
  - `ActivityConfiguration(for: PatrolActivityAttributes.self)` with a lock screen view, the required Dynamic Island compact/minimal/expanded views, and `.supplementalActivityFamilies([.small])`.
  - Switches on `@Environment(\.activityFamily)`. `.small` is the CarPlay Dashboard and Watch Smart Stack size: mini arcs for coolant and voltage, engine status, alert state.
- `Widget/LastReadingsWidget.swift`: `StaticConfiguration`, `.supportedFamilies([.systemSmall])`. It reads `WidgetSnapshot` from the App Group and shows absolute "As of HH:mm" (`changed` 2026-12-20: no relative time, per DESIGN section 13). With no file, it shows `--`. No `disfavoredLocations`: it shows useful info in CarPlay and does not exist mainly to launch the app.
- The widget target links `VehicleState`, and through it `ELM327` and `PIDDecoding`, for enums and `ReadingFormatter`. It also compiles `Shared/`.

### 4.5 CarPlay Phase B (WP8, stage 5, flag `CARPLAY_DRIVING_TASK`, off by default) `built`, tabs `changed` 2026-12-20
```
App/CarPlay/CarPlaySceneDelegate.swift      CPTemplateApplicationSceneDelegate; forwards connect/disconnect to the coordinator
App/CarPlay/CarPlayTemplateBuilder.swift    CPTabBarTemplate(tabs: [Engine CPGridTemplate, Status CPListTemplate, Faults CPListTemplate]) (count <= CPTabBarTemplate.maximumTabCount)
App/CarPlay/CarPlayGaugeRenderer.swift      ImageRenderer(HUDKit MiniArcGauge) at given point size x carTraitCollection.displayScale; light+dark via UIImageAsset
App/CarPlay/CarPlayCoordinator.swift        SnapshotSink; RefreshGate(10 s) for every template update (no bypass, alerts included); holds CPInterfaceController; starts session if idle; CarPlay notification category
App/PatrolHUD-CarPlay.entitlements          com.apple.developer.carplay-driving-task = true (+ App Group)
```
- Engine grid: at most 8 buttons (coolant, voltage, RPM band idle/cruise/high, engine, alerts). Icons are 40x40 pt mini arcs. Tapping pushes one detail CPListTemplate; push is guarded so depth stays at 2 or less.
- Status list: first item is a `CPListImageRowItem` with gauge images clamped to `CPListImageRowItem.maximumImageSize`, then `CPListItem`s ("Coolant 92 °C", detail "updated 10:42:05") at `CPListItem.maximumImageSize`. At most 12 items.
- Faults list: read-only stored DTCs, read once per CarPlay connection (`readDTCs()`), at most 12 items. No clearing in CarPlay.
- No real-time tachometer, no custom canvas or video, no settings, no raw console, no DTC clearing, and no text telling the driver to use the phone ("Adapter not connected", not "open the app").
- Notifications in CarPlay: request with `.carPlay` and create the category with `.allowInCarPlay`, only when the flag is on.

## 5. Apple CarPlay Developer Guide findings (read 2026-12-19; edition dated October 2026)
- Phase A works without any entitlement. Widgets and Live Activities appear in CarPlay on iOS 26:
  - Live Activity needs `.supplementalActivityFamilies([.small])`. Without it, CarPlay falls back to the compact leading/trailing views.
  - Widget needs `.supportedFamilies([.systemSmall])`. `.disfavoredLocations([.carPlay], for:)` is only for non-functional widgets. A widget can launch the app in CarPlay only if the app is a CarPlay app.
- CarPlay is usually used with the iPhone locked. Files with `NSFileProtectionComplete` / `CompleteUnlessOpen` and when-unlocked Keychain items are unreadable then, so all shared and app files use `.completeUntilFirstUserAuthentication`.
- Entitlement `com.apple.developer.carplay-driving-task` (iOS 14+):
  - Requested at developer.apple.com/carplay, which means agreeing to the CarPlay Entitlement Addendum. It needs a provisioning profile with the CarPlay capability and manual signing.
  - Once present, the icon appears for all users. CarPlay categories can't be combined.
- Driving-task rules:
  - Tasks must actually help the drive. Use templates only (no custom maps or real-time video).
  - **Do not refresh data items more than once every 10 s (explicitly: no real-time engine data).**
  - No unrelated settings or maintenance features. No out-of-vehicle use cases. Never ask the driver to pick up the iPhone. Every flow must be possible without the iPhone.
- Templates: an unsupported template throws at runtime. Driving task supports the Grid, List, Tab bar, Information, Alert, Action sheet and POI templates. We use only Tab bar, Grid and List.
- Depth limit for driving task: 2 templates on iOS 26.3 and earlier, 3 on iOS 26.4 and later, counting the root. **We design for 2.**
- Grid: up to 8 buttons. List: be ready for the car limiting it to 12 items. Read `maximumImageSize` on `CPListItem` / `CPListImageRowItem`. Tab bar: up to 5 tabs for non-audio apps, but read `maximumTabCount`.
- Image maximum sizes (points; px = 3x/2x):

  | Element | Max size |
  |---|---|
  | Contact action button | 50x50 |
  | Grid icon | 40x40 (120/80 px) |
  | Now playing button | 20x20 |
  | Tab bar icon | 24x24 |
  | Voice control | 150x150 |

  Provide 2x/3x and light/dark images (UIImageAsset when rendering in code). Use `carTraitCollection.displayScale`.
- A CarPlay scene can be declared dynamically or in the manifest (`CPTemplateApplicationSceneSessionRoleApplication`, `CPTemplateApplicationScene`). The app may launch **only** on the CarPlay screen, so handle that.
- Notifications are allowed for driving-task apps since iOS 18.4. They need the `.carPlay` authorization option and an `.allowInCarPlay` category. Use them sparingly.
- Audio: activate the session only at the moment of playback.
- Testing: CarPlay Simulator ships in Xcode 27 Device Hub (needs a USB-connected iPhone), or as a standalone app in Additional Tools for Xcode. A Mac is needed. No Windows path.

## 6. Build configuration (WP0)
- `project.yml` targets:
  - `PatrolHUD` (app): sources `App/` + `Shared/`, packages PatrolCore (all 4 products).
  - `PatrolHUDWidget` (app-extension, widgetkit-extension): sources `Widget/` + `Shared/`.
  - `PatrolHUDTests` (bundle.unit-test, host PatrolHUD): sources `AppTests/`.
  - One scheme, `PatrolHUD`, that also runs the PatrolCore test targets.
- Bundle IDs: `$(BUNDLE_ID_PREFIX).patrolhud` and `.patrolhud.widget`. `APP_GROUP_ID = group.$(BUNDLE_ID_PREFIX).patrolhud`.
  - Both entitlements files reference `$(APP_GROUP_ID)`.
  - Both Info.plists carry `PatrolAppGroupID = $(APP_GROUP_ID)`, which `AppGroup.id` reads.
- `Config/Features.xcconfig` (the flag):
  ```
  PATROL_CARPLAY = NO
  CARPLAY_COND_YES = CARPLAY_DRIVING_TASK
  CARPLAY_COND_NO =
  PATROL_SWIFT_CONDITIONS = $(CARPLAY_COND_$(PATROL_CARPLAY))
  APP_ENTITLEMENTS_YES = App/PatrolHUD-CarPlay.entitlements
  APP_ENTITLEMENTS_NO = App/PatrolHUD.entitlements
  PATROL_APP_ENTITLEMENTS = $(APP_ENTITLEMENTS_$(PATROL_CARPLAY))
  ```
  (WP0 change.) `project.yml` applies these at target level: every target gets `SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) $(PATROL_SWIFT_CONDITIONS)`, and only the app target gets `CODE_SIGN_ENTITLEMENTS = $(PATROL_APP_ENTITLEMENTS)`. Why: XcodeGen's project-level DEBUG preset cannot shadow these values, and the widget and test targets never pick up the app entitlements.
  Turn it on with `xcodebuild ... PATROL_CARPLAY=YES` or by editing the value. The CarPlay scene is declared dynamically in AppDelegate under `#if`, so Info.plist differs only by the CarPlay UISceneConfigurations role, added via the preprocessed App/PatrolHUD-Info.plist when the flag is on.
- Signing: `Signing.xcconfig` sets `CODE_SIGN_STYLE = Automatic`, `DEVELOPMENT_TEAM =` (empty) and `BUNDLE_ID_PREFIX = com.example`, then `#include? "Signing.local.xcconfig"`. CI overrides via command-line settings. No certificates, profiles or team secrets in the repo. `.gitignore` covers `*.xcodeproj` (generated), `Signing.local.xcconfig`, `*.p12`, `*.mobileprovision`, `build/` and `.build/`.

## 7. CI and scripts (WP9)
- `.github/workflows/ci.yml` (push/PR):
  1. `core-linux`: ubuntu + `swift:6.2` container, `swift test --package-path PatrolCore`. This proves the package is portable.
  2. `ios` on `macos-26` (latest Xcode via `xcode-select`):
     - `brew install xcodegen` and `xcodegen generate`
     - `swift test --package-path PatrolCore`
     - `xcodebuild test -scheme PatrolHUD -destination "$(scripts/pick-simulator.sh)" CODE_SIGNING_ALLOWED=NO`
     - a compile-only build with `PATROL_CARPLAY=YES CODE_SIGNING_ALLOWED=NO`
     - upload `.xcresult` on failure
- `.github/workflows/release.yml` (workflow_dispatch):
  - `unsigned-ipa`: archive with `CODE_SIGNING_ALLOWED=NO`, zip `Payload/` -> `PatrolHUD-unsigned.ipa` artifact, for re-signing on Windows with Sideloadly/AltStore and a free or paid Apple ID.
  - `signed-ipa`: runs only if the secrets exist. Secrets: `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `APP_PROFILE_BASE64`, `WIDGET_PROFILE_BASE64`, `KEYCHAIN_PASSWORD`, `TEAM_ID`, `BUNDLE_ID_PREFIX`. It uses a temporary keychain, manual signing, and `ExportOptions.plist` generated at runtime (`method: release-testing` / `debugging`). The keychain and profiles are deleted in an `always()` step.
- `scripts/pick-simulator.sh`: picks the newest available iPhone simulator. `scripts/test-core.ps1` and `scripts/test-core.sh`: run `swift test --package-path PatrolCore` if `swift` is on PATH, otherwise print where to get the toolchain.

## 8. Tests (UI-free)
- **PIDDecodingTests (WP1):** every formula (min/max/known), `nil` on short payloads, bitmap merge + chaining (e.g. `0100 -> BE 1F A8 13`), DTC letters P/C/B/U + 0000 skip, formula parser (precedence, errors, divide by zero).
- **ELM327Tests (WP2):**
  - Accumulator: byte-by-byte, two prompts in one chunk, `\0` noise, trailing `>` only.
  - Parser cases: SEARCHING, BUS INIT OK and ERROR, NO DATA, UNABLE TO CONNECT, STOPPED, CAN ERROR, `?`, spaced and unspaced input, multi-ECU, CAN multi-frame mode 03, K-line mode 03 (no count byte, 3 DTCs/line), echo mismatch dropped.
  - NegotiationMachine: auto OK; auto fails -> 3 OK; all fail; remembered OK; remembered fails -> full.
  - Scheduler ratios and unsupported exclusion; rate meter; backoff growth/cap/reset; RawCommandPolicy allow/deny table; ClearDTCGuard; client timeout + late-response discard + STOPPED retry (using a scripted fake transport).
- **VehicleStateTests (WP3):** staleness per class, formatter `--`, engine status, alert debounce, hysteresis, running-only gating, escalate, re-notify cooldown, trip auto start/end and 1 Hz downsample, CSV (header, empty cells, quoting), FileTripStore round-trip (temp dir), ChangeThrottle, RefreshGate (never faster than 10 s), RPMBand, PeakHold.
- **OBDSimulatorTests + IntegrationTests (WP4):** see 3.4.
- **AppTests (Xcode, simulator), each file owned by the matching WP:**
  - `AppModelDemoTests` (WP6): demo reaches `.polling` with values; stopping makes values stale.
  - `SerialCharacteristicSelectorTests` (WP6).
  - `LiveActivityMappingTests` (WP7): snapshot -> ContentState, `--` when nil.
  - `CarPlayBuilderTests` (WP8, `#if` flag).

## 9. Build stages (run all tests after each stage; fix before moving on)
1. `built` WP0 skeleton -> WP1, WP3 core, WP4, WP2 core (client/parser/session, auto protocol), WP5 dashboard + HUDKit, WP6 demo shell, WP9 ci.yml. **Exit:** the demo dashboard runs in the Simulator, and Linux + macOS CI is green.
2. `built` WP2 fallback + K-line + raw console + DTC; WP6 BLE transport + picker + restoration; WP5 diagnostics, console, faults, custom PID editor.
3. `built` WP3 alerts, trips, CSV; WP6 AlertNotifier + trip persistence; WP5 trips (Charts, CSV share), thresholds, layout editor.
4. `built` WP7 Live Activity + widget + intents; WP6 SharedSnapshotWriter; WP9 release.yml.
5. `built` WP8 CarPlay Phase B behind the flag; CI compile-only check with the flag on.

## 10. Open items (to verify, not blockers)
- Free Apple ID ("Personal Team") support for **App Groups** and for **sideloaded widget extensions** (Sideloadly/AltStore rewrite bundle IDs and may break the group ID). Fallback: the widget shows `--`. The Live Activity is unaffected because it gets data via ActivityKit, not the App Group. Owner: documenter + developer.
- XcodeGen behaviour of the `$(CARPLAY_COND_$(PATROL_CARPLAY))` nested-variable pattern in an xcconfig, and dynamic CarPlay scene configuration with the SwiftUI lifecycle. Verify in the stage 5 CI compile and in the CarPlay Simulator (needs a Mac).
- Background polling cadence while the phone is locked. Responses wake the app, but `Task.sleep`-based timeouts may stretch. Measure on a real device.
- `OBDProtocol.defaultHeader` values: check them against the ELM327 datasheet.
- WP0 was hand-reviewed only, because there was no Swift toolchain on the Windows host. On the first Mac or CI run, check:
  - the XcodeGen scheme syntax for package test targets (`package: PatrolCore/<X>Tests`);
  - `@escaping @Sendable` completions in `LastReadingsProvider` against the iOS 26 `TimelineProvider` SDK;
  - whether `PatrolHUDTests` can import the PatrolCore modules through the host app (it may need the package products added as test dependencies);
  - the isolation of the `UNUserNotificationCenterDelegate` conformance on `AppDelegate`.
- Resolved 2026-12-20: peak hold follows DESIGN (5 s + decay, WP5 PeakTracker); widget footer uses absolute time (DESIGN).
- CarPlay App Review risk: the read-only Faults tab could be read as a "maintenance feature" under the driving-task rules. If Apple objects, drop the Faults tab (builder change only).
- DESIGN section 14 says alert-state changes refresh "immediately"; the code and this plan keep the strict 10 s gate with no bypass. DESIGN wording to be aligned by ui-ux-designer.
- Untestable without hardware: real adapter discovery, K-line timing on the Patrol, which PIDs the real ECU supports, state restoration, Live Activity in a real CarPlay dashboard, and CarPlay Phase B (needs the entitlement plus a Mac/CarPlay Simulator).

## 11. Off-road screen and second dashboard page (2026-12-22) `built`
The iOS code has not been compiled yet; the first CI run must confirm it. Changes from the approved plan are marked `changed`.

Visuals, wording and component names: DESIGN sections 13-15. This section owns logic, files, data and polling. Page 1 must stay exactly as it is.

### 11.1 Placement
- **Off-road**: `NavigationLink` in the Trips toolbar beside "Acceleration test" (`TripListView`). A sixth tab would push Settings into iOS "More". Second link in the page 2 edit menu.
- **Page 2 ("My page")**: opt-in from the existing Gauges sheet. Swipe sideways below the pinned status row and alert banner.

### 11.2 Owners (no file has two owners)
| Dev | New files | Edits |
|---|---|---|
| **A** core off-road | `PatrolCore/Sources/VehicleState/OffRoadAttitude.swift`, `OffRoadHeading.swift`, `OffRoadEngine.swift`, `OffRoadDemo.swift`; `Tests/VehicleStateTests/OffRoadTests.swift` | none |
| **B** core page 2 + model wiring | `PatrolCore/Sources/VehicleState/DashboardPage.swift`, `WidgetCatalogue.swift`, `HistoryBuffer.swift`, `DashboardPollPlanner.swift`; `App/AppModel+DashboardPages.swift`; `Tests/VehicleStateTests/{DashboardPageTests,HistoryBufferTests,DashboardPollPlannerTests}.swift`, `Tests/ELM327Tests/ConsultBackgroundPollTests.swift` | `AppSettings.swift`, `ConsultIILive.swift`, `App/AppModel.swift` |
| **C** app off-road | `App/Services/PhoneSensors.swift`; `App/UI/OffRoad/{OffRoadView,OffRoadWarningSheet,TiltInstrument,VehicleShapes}.swift` | `TripListView.swift`, `App/PatrolHUD-Info.plist` |
| **D** page 2 UI | `App/UI/Dashboard/Pages/{DashboardPager,DashboardPageDots,WidgetPageView,WidgetGrid,WidgetCard,WidgetStyles,GraphWidget,WidgetEditBar,WidgetDataPicker,WidgetStyleEditor,WidgetSourceInfo}.swift` | `DashboardView.swift`, `GaugePicker/GaugePickerSheet.swift` |

**Order**: step 0, A, B and C first land the public signatures below as compiling stubs (missing values, empty lists); then all four work in parallel. Signatures are abbreviated: grouped properties and unmarked members are `public` in PatrolCore. `WidgetStyles` holds the number, bar and gauge widgets, `WidgetGrid` the empty state, `WidgetEditBar` the undo bar, `VehicleShapes` the rear and side shapes. `ConsultIIMetrics`, `LayoutRepair`, `PollScheduler`, `OBDSession`, `CoreTypes`, `SpeedLimitService` and `App/Acceleration/*` are not edited. `project.yml` needs no change.

### 11.3 Off-road logic (A; Foundation only)
```swift
public struct Vector3: Sendable, Equatable, Codable { public var x, y, z: Double }
public enum MountOrientation: String, Sendable, Codable, CaseIterable { case portrait, landscapeLeft, landscapeRight } // UIInterfaceOrientation names
public struct Attitude: Sendable, Equatable { public var rollDegrees, pitchDegrees: Double }
public enum OffRoadAttitude {
    static func screenVector(_ device: Vector3, _ o: MountOrientation) -> Vector3
    static func attitude(gravity: Vector3, level: Vector3) -> Attitude?      // both in screen axes
    static func defaultLevel(for gravity: Vector3, wasFlat: Bool) -> (level: Vector3, isFlat: Bool)
}
public struct GravityFilter { mutating func add(_ g: Vector3, at: Date) -> Vector3; mutating func reset() }  // tau 0.5 s
public struct HeldDegree { mutating func show(_ value: Double?) -> Int? }   // keeps the shown digit until the value is 0.6 away; nil clears
public struct TiltMax: Sendable, Equatable { public var left, right, up, down: Double; mutating func add(_ a: Attitude) }
public struct OffRoadConfig: Sendable, Equatable, Codable {
    public var levels: [String: StoredLevel]          // MountOrientation.rawValue
    public var warning: TiltWarning                   // enabled = false, roll = 25, pitch = 25 (5...45, step 5)
}
public struct StoredLevel: Sendable, Equatable, Codable { public var gravity: Vector3; public var date: Date }
public enum LevelState: Sendable, Equatable { case notSet, set(Date), capturing, phoneMoved }
public enum LevelResult: Sendable, Equatable { case saved, moving, notSteady }
public struct PhoneLocation: Sendable, Equatable { date, speedMps, speedAccuracy, courseDegrees, courseAccuracy, altitudeMeters, verticalAccuracy } // raw CLLocation values
public struct PhoneCompass: Sendable, Equatable { date, trueHeading, accuracy }                                                               // raw CLHeading values
public struct HeadingResult: Sendable, Equatable { public var degrees: Double; public var source: Source; public var isInaccurate: Bool; enum Source { case gps, compass } }
public struct OffRoadHeading { mutating func resolve(location: PhoneLocation?, compass: PhoneCompass?, now: Date) -> HeadingResult?; static func cardinal(_ degrees: Double) -> String }
public struct PhoneReadings: Sendable, Equatable {    // nil = "--"
    public var attitude: Attitude?; heading: HeadingResult?; altitudeMeters, gpsSpeedKmh: Double?
    public var level: LevelState; max: TiltMax; rollWarning, pitchWarning: Bool; isSimulated: Bool
}
public struct OffRoadEngine: Sendable {
    public var config: OffRoadConfig
    public init(config: OffRoadConfig)
    public mutating func setOrientation(_ o: MountOrientation)
    public mutating func add(gravity: Vector3, at: Date); add(location: PhoneLocation); add(compass: PhoneCompass)
    public mutating func beginLevel(at: Date); finishLevel(at: Date, vehicleSpeedKmh: Double?) -> LevelResult
    public mutating func resetLevel(); resetMax() -> TiltMax; restoreMax(_: TiltMax)      // returned value is for Undo
    public func readings(at now: Date) -> PhoneReadings
}
public enum OffRoadDemo {                                                                    // changed
    static func gravity(at t: TimeInterval, orientation: MountOrientation = .portrait) -> Vector3
    static func location(at: Date, start: Date) -> PhoneLocation; static func compass(at: Date, start: Date) -> PhoneCompass
}
```
**Axes.** Input is `CMDeviceMotion.gravity` (G, device axes; upright portrait = (0,-1,0), flat face up = (0,0,-1)). Screen axes (right, up, toward the viewer), viewer = driver looking forward:
- portrait `(x, y, z)`; interface landscapeRight (top of phone to the left) `(-y, x, z)`; interface landscapeLeft `(y, -x, z)`.

**Angles.** `u = -level` (unit); `r = normalise(X - (X·u)u)` with X = (1,0,0); `b = r × u`. Return nil if `|X - (X·u)u| < 0.3`. Then for current gravity g:
- `roll = atan2(g·r, -g·u)`: **positive = right side low**. `pitch = asin(clamp(g·b))`: **positive = nose up**.
- `defaultLevel` (nothing stored): flat `(0,0,-1)` when `g.z < -0.9`, kept until `g.z > -0.7`, else upright `(0,-1,0)`. The same maths covers portrait, both landscapes, leaned back and flat.
- Limit: the phone must face straight back. A mount turned toward the driver mixes roll and pitch. State this in the footnote; do not hide it.

**Rules**
- Filter: `alpha = 1 - exp(-dt/0.5)` on the vector, then normalise. Restart from the raw value after a gap over 1 s or an orientation change. No gravity for 1 s: attitude nil.
- Level: average 1 s, at least 20 samples, all within 2° of the mean, else `.notSteady`. `.moving` if vehicle speed (or GPS speed) is over 3 km/h; unknown speed is allowed; no motion data = `.notSteady`. Stored per orientation. Set or reset clears max. Filtered gravity over 60° from the stored level: `.phoneMoved`, attitude nil, no max or warning.
- Max is taken from filtered values, session only, not while capturing.
- Warning on at `abs(angle) >= limit`, off below `limit - 2`. Off by default; never a vehicle limit.
- Heading: GPS course when speed enters 8 km/h, kept until below 5, with course >= 0, courseAccuracy 0...20° and fix age <= 3 s. Else compass with trueHeading >= 0 and accuracy >= 0; `isInaccurate` when accuracy > 20°. Else nil. Never show magnetic heading as true.
- GPS speed: speed >= 0, speedAccuracy >= 0, age <= 3 s. Altitude: verticalAccuracy 0<...50 m, age <= 10 s; always labelled approximate.

### 11.4 Phone sensor service and screen (C)
```swift
@MainActor @Observable final class PhoneSensors: NSObject {
    enum Consumer: Hashable { case offRoad, widgets }
    struct Needs: OptionSet { motion, location, compass }
    private(set) var readings: PhoneReadings
    private(set) var isMotionAvailable: Bool; private(set) var isLocationDenied: Bool
    var isDemo: Bool                                          // set by AppModel
    func start(_ c: Consumer, needs: Needs); func stop(_ c: Consumer)
    func setOrientation(_ o: UIInterfaceOrientation)
    func setLevel(vehicleSpeedKmh: Double?) async -> LevelResult
    func resetLevel(); func resetMax() -> TiltMax; func restoreMax(_: TiltMax)
    var warning: TiltWarning { get set }
}
```
- Hardware runs only for the union of needs of current consumers, and stops when there are none or the app is in the background; it resumes in the foreground. Consumers start in `onAppear`, stop in `onDisappear`; both calls are idempotent.
- CoreMotion `deviceMotion` at 30 Hz, read as gravity only. `readings` is published at most 15 Hz. Own `CLLocationManager` (`BestForNavigation`, `distanceFilter` none), pattern of `AccelerationGPS`; set `headingOrientation` with the screen (interface landscapeRight = device `.landscapeLeft`).
- Config is stored as JSON in `UserDefaults` key `offRoad.config`, not in `AppSettings`. Undecodable = defaults.
- Demo: when `isDemo`, feed `OffRoadDemo` through the same engine, start no hardware, `isSimulated = true`, tag "DEMO". No car and not demo: real sensors. No motion hardware: `--`.
- `changed`: when the last consumer stops, the live values and warnings in `readings` are cleared to nil, so a stopped sensor never looks fresh. Level and max stay.
- Vehicle speed row comes from `snapshot.reading(.standard(.speed))`, only when fresh.
- Info.plist: add `NSMotionUsageDescription` ("Used to show how far the vehicle is tilted on the off-road screen."). Extend the location text with "and to show speed, heading and altitude off-road".

### 11.5 Page and widget model (B)
```swift
public enum WidgetSource: Hashable, Sendable, Codable {        // coded as one string `id`
    case metric(MetricKey)                                     // "std.coolant", "custom.<uuid>" (Consult extras and HP, fuel economy, used, range keep their keys)
    case fuelRate                                              // "car.fuelRate", L/h
    case trip(TripValue)                                       // "trip.distance|duration|fuelUsed|average"
    case phone(PhoneValue)                                     // "phone.speed|altitude|heading|roll|pitch"
    case unknown(String)                                       // kept as is, shown as unavailable
    public var id: String { get }; public init(id: String)
}
public enum WidgetStyle: String { case number, bar, gauge, graph }     // unknown -> number
public enum WidgetSize: String { case half, full }                     // unknown -> half
public enum GraphSpan: Int { case one = 1, five = 5, fifteen = 15 }    // unknown -> five
public struct DashboardWidget: Identifiable { public let id: UUID; public var source; style; size; span }
public struct DashboardPage: Identifiable { public let id: UUID; public var widgets: [DashboardWidget]; static let maxWidgets = 12 }
// AppSettings: public var extraPages: [DashboardPage] = []    static let maxExtraPages = 1
```
All are `Codable, Sendable, Equatable`. **Storage**: page 1 stays in `layout` / `protocolLayouts`. `extraPages` is a new optional key: missing or unreadable = `[]`, and one bad widget is skipped without losing the others. It is an array, so more pages need no migration. It is shared by all vehicle profiles; `reconcilingLayout` never touches it, so Patrol widgets survive a switch to the E63 and back.

```swift
public enum WidgetGroup: CaseIterable { case driving, engine, fuel, air, temperatures, electrical, phone, custom }
public enum SourceAvailability: Sendable { case available, unknown, unavailable }     // unknown = not connected yet
public struct CatalogueEntry: Sendable, Equatable { public var source: WidgetSource; name, label, unit: String }
public enum WidgetCatalogue {
    static func sources(profile: VehicleProtocol, customPIDs: [UUID]) -> [WidgetSource]
    static func group(of: WidgetSource) -> WidgetGroup
    static func availability(_: WidgetSource, profile: VehicleProtocol, isConnected: Bool, supported: Set<MetricKey>, refused: Set<MetricKey>, customPIDs: [UUID]) -> SourceAvailability
    static func suggestion(for: WidgetSource) -> (style: WidgetStyle, size: WidgetSize, span: GraphSpan)
    static func allowedStyles(for: WidgetSource, hasRange: Bool) -> Set<WidgetStyle>
    static func search(_: [CatalogueEntry], _ text: String) -> [CatalogueEntry]
    static func starterSet(isAvailable: (WidgetSource) -> Bool) -> [DashboardWidget]
}
```
- `sources`: every value the profile decodes. Consult = `ConsultIIMetrics.selectable` + derived; unconfirmed ones keep "(unconfirmed)" in the name. OBD/E63 = all `MetricID` except `baro`, enabled custom PIDs, derived where fuel runs. Trip and phone values on every profile.
- `refused`: Consult ids rejected, or unanswered 3 times and never answered, in this session. Cleared on reconnect.
- Suggestions: DESIGN 14.5 table. Additions: fuel rate = graph, full, 5 min; trip fuel used, distance, average, duration = number, half. Bar and gauge need a range; heading and duration allow number only.
- Trip distance and duration belong to Driving; trip fuel used and average to Fuel. Names, units and ranges for display come from D's `WidgetSourceInfo` (wraps `MetricInfo`).
- Starter set: DESIGN 14.2, without unavailable sources.

### 11.6 History (B)
```swift
public struct HistoryPoint: Sendable, Equatable { public let date: Date; value: Double; segment: Int }
public struct HistoryBuffer: Sendable {                     // one source: 15 min, at most 2 400 points
    public mutating func add(_ value: Double, at: Date, maxGap: TimeInterval); markGap()
    public func points(since: Date) -> [HistoryPoint]
}
public struct HistoryStore: Sendable {
    public mutating func track(_: Set<WidgetSource>); prune(keeping: Set<WidgetSource>); markGapAll()
    public mutating func add(_: WidgetSource, _ value: Double, at: Date); func points(_: WidgetSource, since: Date) -> [HistoryPoint]
}
```
- Only graph sources on page 2 are recorded. `prune` runs when edit mode ends, so Undo keeps its history.
- Values under 0.4 s after the last kept point are dropped. Non-finite or older dates are ignored. New segment after `maxGap` (vehicle values 30 s, derived, trip and phone 5 s), or after `markGap`: disconnect, session stop, value nil.
- Feeds: `handle(.sample)` with the sample's own date; derived, trip and phone values from the 500 ms `tick()`. Held or stale values are never added again.
- **Fuel economy**: add only when `fuel.display()` returns `.litersPer100`; in `.litersPerHour` call `markGap`. The two units never mix in one line.
- Phone graphs need a running session (car or demo), because only `tick()` feeds them.
- Phone graphs record only while page 2 or the off-road screen is visible (sensors are off otherwise): a gap, not a guess. DESIGN 14 says history is kept while page 2 is hidden; that holds for vehicle, derived and trip values only.
- Drawing: map points to `HUDChartPoint` with the buffer's `segment`, then the existing `HUDChartPoint.decimated(_:limit: 300)`. Do not call `.segmented`: its median rule makes false gaps when background and live rates mix.

### 11.7 Poll plan (B)
**OBD, E63, demo**: `OBDSession` already polls every supported PID, so page 2 adds **0 requests** and `setPollFocus` is unchanged. Only change: the E63 check in `advanceFuel` also looks at page 2 sources.

`changed`: the demo simulator also answers MAP (0x0B, source of boost), barometer (0x33) and oil temperature (0x5C), so every widget source has demo data. Boost shows vacuum, as on an engine without a turbo.

**Consult II (Patrol)**
```swift
public enum PollContext: Sendable, Equatable { case main, extra, acceleration
    static func resolve(testRunning: Bool, page2Selected: Bool, dashboardOnScreen: Bool, foreground: Bool) -> PollContext }
public struct ConsultPollPlan: Sendable, Equatable { public var fast, slow, timed, background: [UInt16]
    public var requestsPerCycle: Int                       // fast.count + (slow.isEmpty ? 0 : 1)
    public var backgroundPerSecond: Double                 // count / interval, 0 when empty
    public func roundSeconds(requestsPerSecond: Double?) -> Double? }   // max(slow.count, 1) * requestsPerCycle / (rate - backgroundPerSecond); nil when rate is nil or not above background
public enum DashboardPollPlanner {
    static func consult(_: PollContext, layoutKeys: [MetricKey], alertKeys: [MetricKey], widgets: [DashboardWidget], refused: Set<UInt16>) -> ConsultPollPlan
}
// ConsultIISession (B)
public func setPollIDs(fast:slow:once:timed:background: [UInt16] = [])
public static func backgroundInterval(count: Int) -> TimeInterval                 // max(10, 2 * count) s
public static func backgroundDue(ids: [UInt16], lastRead: [UInt16: Date], lastAny: Date?, now: Date) -> UInt16?
public func refusedIDs() -> Set<UInt16>; public func requestRate() -> Double?      // completed requests/s over the last 10 s
```
| Context | fast | slow | background |
|---|---|---|---|
| `main` (page 1, other tabs, app in background, no page 2) | today's `ConsultIIMetrics.pollPlan`, unchanged | unchanged | ids behind page 2 **graphs** not already in fast or slow |
| `extra` (page 2 on screen) | RPM, speed (+ 0x1206 for fuel) | page 2 ids + today's alert, fuel and trip ids | none |
| `acceleration` | `[0x1102]` | none | none (`timed [0x1101]` as today) |

- `extra` = `ConsultIIMetrics.pollPlan(layoutKeys: page 2 keys, alertKeys: today's list)`; `fuelRate` and trip fuel map to the fuel keys. `refused` ids are removed from page 2 additions only, never from page 1 or alerts.
- Background: at most **one** id after a cycle, at least `interval / count` after the previous one, so never more than **0.5 requests/s** in total however many graphs. `lastRead` is not reset by `setPollIDs`, so swiping does not raise the rate.
- `applyPollPlan()` stays the only sender. It resolves the context first, so the acceleration test always wins; when the test ends the same call restores the plan and coolant limit for the page then visible.
- Triggers: page settled for 0.5 s, dashboard appears or disappears, foreground change, page 2 widgets changed, refused set changed.
- "Slow refresh" note uses `roundSeconds(requestRate())`; nil = no note. OBD: no note, because widgets do not change its rate.

### 11.8 AppModel surface for C and D (B, `AppModel+DashboardPages.swift`)
```swift
let phone: PhoneSensors                                       // isDemo follows the demo session
var extraPage: DashboardPage? { get }
func addExtraPage(); func removeExtraPage()                   // remove also prunes history
func editExtraPage(_ change: (inout DashboardPage) -> Void)   // saves at once, enforces 12 widgets
func dashboardVisible(page: DashboardPageID, onScreen: Bool)  // enum DashboardPageID { case main, extra }
func widgetReading(_: WidgetSource) -> WidgetReading          // { reading: Reading, unit: String? }; unit set only for L/100 km <-> L/h
func availability(_: WidgetSource) -> SourceAvailability
func history(_: WidgetSource, span: GraphSpan) -> [HistoryPoint]
var widgetRoundSeconds: Double? { get }
```
Phone values: `.missing` when nil, otherwise `.fresh`. Trip values: `.missing` with no trip; average as `fuel.tripAverage` (nil until its minimum distance).

### 11.9 Paging (D)
- No page 2: `DashboardView` renders today's content directly, with no pager in the tree.
- With page 2: `DashboardPager` = horizontal `ScrollView` + `HStack(spacing: 0)`, each page `containerRelativeFrame(.horizontal)`, `.scrollTargetBehavior(.viewAligned(limitBehavior: .always))` (`changed`, was `.paging`), `.scrollPosition(id:)`, `.scrollDisabled(isEditing)`. Not `TabView(.page)`: it changes safe areas and clips, which would move page 1. Each page has its own vertical `ScrollView`; `HeroCollapse` and `CompactHeroHeader` stay inside page 1.
- After rotation re-apply the selected page id. Last page is kept in `@AppStorage("dashboard.lastPage")`; if page 2 is gone, use page 1.
- The hidden page must not read `model.snapshot` or run `TimelineView`: pass `isActive` and hold its last content. `changed`: on page 1 this is the environment value `heldSnapshot` read by `RPMArcGauge`, `SideGauge` and `CompactHeroHeader`; nil (the default) means live data as before.
- `WidgetPageView` calls `phone.start(.widgets, needs:)` only when active, on screen, and with phone widgets.
- Keep-awake and speed-limit logic (`visible`) are the same on both pages.

### 11.10 Tests (all PatrolCore, run locally)
| File | Must assert |
|---|---|
| `OffRoadTests` | signs in portrait, both landscapes and flat (right low = +, nose up = +); level leaned 20° reads 0; roll 30 with a leaned mount reads 30 ± 0.1; vertical X returns nil; digit hold 0.6; flat/upright switch 0.9/0.7; filter: a 10° spike of 0.1 s moves under 2°, a 10° step passes 9° within 1.2 s, gap restarts; level saved / moving / not steady / per orientation / phone moved; max, reset, undo; warning off by default and 2° hysteresis; heading 8/5 km/h switch, bad course, inaccurate, none, wrap at 359-0, cardinals; stale speed and altitude = nil |
| `DashboardPageTests` | old settings JSON loads with the same `layout` and `extraPages == []`; round trip; unknown source, style, size and one bad widget; profile switch Patrol -> E63 -> Patrol keeps page 2 and gives unavailable, then available; not connected = unknown; suggestion table; allowed styles; search; starter set drops unavailable |
| `HistoryBufferTests` | 15 min and 2 400 limits; gap by time, by `markGap`, not between 24 s background reads; 0.4 s spacing; old and NaN values ignored; `track` / `prune` |
| `DashboardPollPlannerTests` | **no page 2, or no graphs: plan equals `ConsultIIMetrics.pollPlan` with empty background**; graphs with page 1 visible: fast, slow and `requestsPerCycle` identical, background has no duplicates; `extra` has page 2 + alert + fuel ids and no page-1-only id; acceleration wins over both pages and the plan after it equals the plan before; refused ids; `roundSeconds` arithmetic |
| `ConsultBackgroundPollTests` | 60 s with a manual clock: 1 id = 6 reads, 3 ids = 18, 12 ids = 30 (each ± 1), so <= 0.5/s; one id per cycle at most; repeated `setPollIDs` does not add reads; `pollIDs(cycle:)` output unchanged; refused after rejection or 3 silent tries |

### 11.11 Risks and open checks
- Real phone in the car: left/right and up/down words in all three orientations, compass direction when the phone stands upright, bump filtering.
- Paging: vertical scroll, parallax, hero collapse and the 0.6 s hold with the pager present, plus rotation on page 2. Not verifiable on Windows.
- `App/AppModel.swift` has one owner (B); C and D request changes instead of editing it.
- Swiping back to page 1 on the Patrol shows held side-gauge values until the first round completes.

## 12. Sideways dashboard and screen direction (2026-12-22) `built`
Built and reviewed by reading; PatrolCore tests pass. Not yet compiled for iOS or tried on a phone, so the 12.7 phone checks are open.

Visuals, wording, formulas and compact variants: DESIGN section 16. This section owns logic, files and tests. Scope is the Dashboard tab only (DESIGN 16.7).

Upright must look and behave exactly as now, apart from the rotate button. Default is Automatic, which follows the phone as today; only the sideways layout is new.

### 12.1 Owners (no file has two owners)
| Dev | New files | Edits |
|---|---|---|
| **1** core | `PatrolCore/Sources/VehicleState/DashboardOrientation.swift`, `LandscapeFit.swift`; `Tests/VehicleStateTests/{DashboardOrientationTests,LandscapeFitTests}.swift` | `AppSettings.swift`, `Tests/VehicleStateTests/SettingsTests.swift` |
| **2** app orientation and page 2 | `App/Services/OrientationController.swift`, `App/UI/AppTab.swift` | `AppDelegate.swift`, `UI/RootView.swift`, `UI/Settings/SettingsView.swift`; in `UI/Dashboard/Pages/`: `WidgetPageView`, `WidgetEditBar`, `WidgetGrid`, `WidgetCard`, `WidgetStyles`, `GraphWidget` |
| **3** page 1 and corners | `App/UI/Dashboard/Landscape/{LandscapeCorners,LandscapeMainPage,LandscapeMessageSlot,RotateButton}.swift` | `DashboardView`, `SideGauge`, `RPMArcGauge`, `ConnectionBanner` (all in `UI/Dashboard/`) |

No change: `PatrolHUD-Info.plist` (already lists portrait and both landscapes), `project.yml` (sources are globbed), `AppModel.swift` (a direction change only saves; it does not touch the session or poll plan), `App/CarPlay`, `OffRoadView`, `PhoneSensors`, `HUDTheme`, `SecondaryStrip`, `DashboardPager`, `DashboardPageDots` (the last two are only used differently by `DashboardView`).

**Order**: step 0, each dev lands the public signatures below as compiling stubs: Dev 1 12.2 and 12.4, Dev 2 12.3 and the `WidgetPageView` parameters (12.5), Dev 3 the `DashboardView(openTab:)` initialiser. Then all work in parallel.

### 12.2 Setting and rules (1; pure, no UIKit)
```swift
public enum ScreenSide: String, Codable, Sendable { case left, right; public var opposite: ScreenSide { get } }
public enum ScreenOrientation: Hashable, Sendable { case portrait, landscape(ScreenSide) }   // = UIInterfaceOrientation

public struct DashboardOrientation: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable, CaseIterable { case automatic, upright, sideways }
    public var mode: Mode            // .automatic
    public var side: ScreenSide      // .right; the side asked for first
    public var sideFixed: Bool       // false = both landscapes allowed
    public init(mode: Mode = .automatic, side: ScreenSide = .right, sideFixed: Bool = false)
    public func choosing(_ mode: Mode) -> Self                          // keeps side, clears sideFixed
    public func turnedRound(from actual: ScreenOrientation?) -> Self    // sideways, fixed, opposite of actual if landscape, else of `side`
}

public struct OrientationPlan: Equatable, Sendable {
    public var allowed: Set<ScreenOrientation>
    public var request: Set<ScreenOrientation>?   // nil = ask iOS for nothing
    public static func make(_ setting: DashboardOrientation, dashboardActive: Bool, actual: ScreenOrientation,
                            deviceIsSideways: Bool, releasing: Bool) -> OrientationPlan
}
```
`AppSettings.dashboardOrientation` (last `init` parameter, defaulted): missing or unreadable = default, and each field inside falls back on its own.

`releasing` = a narrower mask was applied and the screen has not yet been handed back to the phone (12.3). `deviceIsSideways` = `UIDevice.current.orientation.isLandscape`.

| Case | allowed | request |
|---|---|---|
| Dashboard not active, or Automatic | all three | `portrait` if releasing, actual is landscape and the device is not sideways. Both landscapes if releasing, actual is portrait and the device is sideways. Else nil |
| Upright | portrait | `portrait` if actual is landscape |
| Sideways, side not fixed | both landscapes | if actual is portrait: both when the device is sideways (iOS picks the right one), else `side` |
| Sideways, side fixed | that side | that side if actual differs |

### 12.3 Orientation controller (2)
```swift
@MainActor @Observable final class OrientationController {
    static let shared: OrientationController
    enum Notice { case offerTurnRound, refused }
    private(set) var notice: Notice?
    var setting: DashboardOrientation { get }                 // AppModel.shared.settings.dashboardOrientation
    var mask: UIInterfaceOrientationMask { get }              // read by AppDelegate
    func choose(_ mode: DashboardOrientation.Mode)
    func turnRound()
    func setDashboardActive(_ active: Bool)                   // starts true: the app opens on Dashboard
    func sceneDidActivate()
    func dismissNotice()
}
enum AppTab: Hashable { case dashboard, trips, faults, diagnostics, settings }
```
- **Delegate**: `application(_:supportedInterfaceOrientationsFor:)` returns `.allButUpsideDown` when the window's scene role is known and is not `.windowApplication` (CarPlay); otherwise `mask`.
- **Apply**, in this order: build the plan, store the mask, call `setNeedsUpdateOfSupportedInterfaceOrientations()` on the root view controller and each presented one, then `requestGeometryUpdate(.iOS(interfaceOrientations:), errorHandler:)` if there is a request. Only on the `.windowApplication` scene and only when it is `foregroundActive`; otherwise the next `sceneDidActivate()` applies it.
- **Actual orientation**: `scene.effectiveGeometry.interfaceOrientation`; `.unknown` counts as portrait. Call `beginGeneratingDeviceOrientationNotifications()` once.
- **Refused**: the error handler hops to the main actor. There is no success callback, so also check 1 s after a request that the actual orientation is one of those requested or, for a narrow mask, allowed. A newer apply cancels the older check.
  - After `choose` or `turnRound` on the Dashboard: put back the last setting that worked, apply it without a request, show `.refused` for 4 s.
  - After launch, tab switch or foreground: keep the setting, show nothing, try again at the next activation. No retry loop.
- **Releasing**: set when a narrow mask is applied; cleared only when an all-three plan has no request or its request passed that check. So a refused return to upright is tried again at the next activation or tab switch, and no tab stays stuck.
- **Deferred apply**: if the scene is not active, neither the stored mask nor `releasing` changes.
- **Notice**: `.offerTurnRound` for 6 s after `choose(.sideways)` succeeds on the Dashboard; with VoiceOver on it stays until dismissed. `turnRound()` and leaving the Dashboard clear it.
- **Settings tab**: `choose` and `turnRound` only save, because the Dashboard is not active. They take effect when it opens. The Picker binds to `choose`, never to the setting directly.

| Event | Behaviour |
|---|---|
| Launch | mask comes from the saved setting before the first frame; `sceneDidActivate()` then requests if needed |
| Bluetooth relaunch, no scene | nothing is requested |
| Tab switch | `RootView` holds `@State tab: AppTab` with `TabView(selection:)`; `onChange` calls `setDashboardActive(tab == .dashboard)`. Never use `onDisappear`, which covers can also trigger |
| Sheet from the Dashboard | tab unchanged, so the direction stays |
| Off-road opened from page 2 | same: the mask stays and it shows the actual orientation. Opened from Trips: follows the phone |
| Background / foreground | no change in background; `RootView` calls `sceneDidActivate()` when `scenePhase` becomes active |

`RootView` creates `DashboardView(openTab: { tab = $0 })`. Dev 3 lands that initialiser in step 0.

### 12.4 Sizes (1; pure)
```swift
public struct LandscapeFit: Equatable, Sendable {
    public struct Column: Equatable, Sendable {
        public let tileCount: Int
        public let tileHeight: Double                                // 0 without tiles
        public let tileArea: Double                                  // visible height below the gauge, no message
        public func scrolls() -> Bool       // false = plain stack, no scroll view; a message never counts
    }
    public struct TrailingCorner: Equatable, Sendable { public let stopHasText, showsCustomise: Bool }

    public init(safeWidth: Double, safeHeight: Double, leadingInset: Double, trailingInset: Double,
                bottomInset: Double, tileCount: Int, largeText: Bool = false)   // largeText = accessibility1 and up
    public let leadingMargin, trailingMargin, topMargin, bottomMargin: Double   // 4 or 8 | 4 or 8 | 4 | 0 or 4
    public let usableWidth, usableHeight: Double                     // W, H
    public let hero, column, corner: Double                          // D, C, K
    public let gaugeArc: Double                                      // S, same on both sides
    public let leadingGaugeHeight, trailingGaugeHeight: Double       // both G, except with one tile
    public let leading, trailing: Column
    public let speedSize, speedUnitSize, rpmSize, numeralSize: Double
    public let sideValueSize, sideUnitSize, sideLabelSize: Double
    public let tileValueSize, tileUnitSize, tileLabelSize: Double
    public let tileIsOneRow: Bool                                    // C >= 160 and not largeText
    public let pageTwoColumns: Int
    public let pageTwoCardWidth, pageTwoCardHeight, pageTwoValueSize: Double   // width of one column
    public func trailingCorner(pages: Int) -> TrailingCorner
    public static func arc(width: Double, height: Double) -> Double    // the S formula; also page 2 round gauges
    public func tiles<T>(_ all: [T]) -> (leading: [T], trailing: [T])  // alternates: 1st leading, 2nd trailing
    public static let cornerHeight = 44.0, gap = 6.0, heroGap = 8.0, pageTwoTop = 50.0, pageTwoGap = 8.0
}
```
Formulas: DESIGN 16.2 and 16.8. Rules the table leaves open:
- **Insets**: `safeWidth`/`safeHeight` exclude the insets. The insets only choose the margins, each side by itself. Swapping leading and trailing must not change any size.
- **Rounding**: round down D, C, K, G, S, t and type sizes **as each is computed**; S and t use the rounded G. Nothing is ever negative.
- **Uneven counts**: leading gets ceil(n/2), trailing floor(n/2). `t` and the tile type come from the longer column. A column with fewer tiles, up to 3, stretches them: `(A - G - 6(k-1))/k`, never under `t`. From the fourth tile a column keeps `t` and scrolls.
- **One tile**: the trailing column has none, so its gauge card is `H - 50` high; the arc stays S.
- **Large text**: G as normal, tile height `max(80, value above)`, label above value, `pageTwoColumns` 1.
- **Page 2 columns**: 2 or 3 as DESIGN 16.8. No iPhone reaches 4 at a readable card width.
- **Trailing corner** in K, items 44, Start/Stop 88 with text, gaps 6. Full set: 238 with two pages, 188 with one. First drop the Start/Stop text (194 / 144), then move Customise to the Menu (144 / 94).

### 12.5 Dashboard layout (3; page 2: 2)
- `landscape = width > height`, measured with `.ignoresSafeArea(.keyboard)` so a keyboard cannot flip it. `wideLandscape` and the old `landscapeBody` go. `LandscapeFit` is built once in `DashboardView` from the measured `safeAreaInsets.leading`, `.trailing` and `.bottom`, never the larger side for both.
- **State stays in `DashboardView`**, above the upright/sideways branch: `page`, `isEditingPage`, `detail`, `mutedUntil`, `speedDriver`, `heldMain`. Sheets are attached outside the branch. Rotation never calls start, stop or a poll change.
- **Corners**: `LandscapeCorners`, one overlay outside the pager, so both pages share it. Leading: Menu, connection capsule. Trailing: page, Customise, rotate, Start/Stop, per `fit.trailingCorner(pages:)`. Each at most `fit.corner` wide, 44 high. No bar, no full-width row. The page button sets `page`. The Menu uses `openTab` and is always visible: it is the way back.
- **Page 1**: `LandscapeMainPage` = leading column, 8, hero, 8, trailing column. The hero is centred vertically in H; the corners start at the top margin. Each column leaves 50 free for its corner, then side gauge, then its tiles: a plain stack when they fit, a `ScrollView` with a 16 pt fade cue only when `scrolls()`. It uses every tile in the strip, not the first six. `LandscapeMessageSlot` is 44 high, sits under the leading gauge and takes its height from that gauge (`leadingGauge(hasMessage:)`), never from the tiles. With no page 2 it is used directly, with no pager in the tree (11.9).
- **Hero**: type sizes come from `fit` through an optional parameter of `RPMArcGauge` (nil = upright sizes), used by the live digits and by the static dial renderer's spec, so its cache follows the size. Collapse and `CompactHeroHeader` are off sideways. The sign and red digits stay inside `RPMArcGauge`, so they show whenever the hero does.
- **Side gauge and tile**: new `SideGauge` styles for the compact card and tile. `.card` and `.tile` stay untouched. `ConnectionBanner` exposes its state text and symbol for the capsule and message slot. Fuel economy and range are compact tiles sideways.
- **Pager**: same `DashboardPager` in both directions; it already re-applies the page when the width changes.
- **Page 2** (2): `WidgetPageView` gets one new optional parameter, nil = upright exactly as now:
  ```swift
  struct WidgetPageLandscape { var fit: LandscapeFit; var speedDriver: SpeedReadoutDriver; var message: AnyView? }
  ```
  - Top 50 pt: live speed centred between the corners. While editing, Done, Add widget and the ellipsis menu take its place and the leading corner's; `DashboardView` hides the leading corner when `isEditingPage`. The trailing corner stays.
  - Below: message at full width, then the grid with `fit.pageTwoColumns` and gap 8. Every card is `fit.pageTwoCardHeight` high, padding 10, so two full rows show. Round gauges use `LandscapeFit.arc` with the card's own width and height, and the side gauge type ratios of that arc. No bottom edit bar; the undo bar stays at the bottom.
  - Card height and value size reach `WidgetGrid`, `WidgetCard`, `WidgetContent` and `GraphWidget` as optional values, default nil. Upright and the editor previews, which share `WidgetContent`, must not change. The graph plot takes the height left in the card.
- **Tab bar**: `.toolbarVisibility(landscape ? .hidden : .automatic, for: .tabBar)` on the Dashboard content only. Home indicator: `persistentSystemOverlays(.hidden)` sideways, inset kept.
- **Rotate button**: `RotateButton` in the upright status row and in the trailing corner. Tap = `choose(landscape ? .upright : .sideways)`; hold = the three choices.
- VoiceOver order and large text: DESIGN 16.9.

### 12.6 Tests (PatrolCore, run locally)
| File | Must assert |
|---|---|
| `SettingsTests` | migration: JSON without the key decodes to the default and leaves every other field equal; unknown mode, unknown side and wrong type fall back; round trip |
| `DashboardOrientationTests` | every row of the 12.2 table, both sides, device sideways or not; not active always allows all three; Automatic without `releasing` never requests; `request` is always a subset of `allowed`; releasing back to upright and back to sideways; `choosing` clears `sideFixed`; `turnedRound` twice returns to the first side |
| `LandscapeFitTests` | the tables and rules below |

Exact values, six tiles, no message. Screen sizes are full screen; the test subtracts the insets first (844 x 390 gives safe 763 x 369). Insets are typical, not measured.

| Screen | Lead / trail / bottom | W | H | D | C | K | G | S | t | Speed / side / tile digits | Page 2: columns, card, value |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 568 x 320 | 0 / 0 / 0 | 552 | 312 | 296 | 120 | 162 | 94 | 89 | 50 | 79 / 26 / 26 | 2, 127, 40 |
| 667 x 375 | 0 / 0 / 0 | 651 | 367 | 367 | 134 | 198 | 120 | 117 | 59 | 99 / 35 / 32 | 2, 154, 49 |
| 693 x 320 | 47 / 34 / 21 | 604 | 295 | 295 | 146 | 188 | 94 | 89 | 50, **scrolls** | 79 / 26 / 26 | 2, 118, 37 |
| **844 x 390** | 47 / 34 / 21 | 755 | 365 | **365** | 187 | 250 | 142 | **141** | **51** | **98 / 42 / 30** | 3, 153, 48 |
| 844 x 390 | 47 / 47 / 21 | 742 | 365 | 365 | 180 | 243 | 142 | 141 | 51 | 98 / 42 / 30 | 3, 153, 48 |
| 852 x 393 | 59 / 59 / 21 | 726 | 368 | 368 | 171 | 235 | 143 | 142 | 52 | 99 / 42 / 31 | 3, 155, 49 |
| 956 x 440 | 62 / 62 / 21 | 824 | 415 | 415 | 196 | 275 | 165 | 166 | 60 | 112 / 49 / 36 | 3, 178, 56 |

- **Six visible**: no column scrolls in any row except 693 x 320, where both do (17 pt over). There, four tiles fit without scrolling (t 51).
- **Notch side**: 844 and 693 with 34 / 47 / 21 give the same sizes as 47 / 34 / 21; only the two insets differ.
- **Every row**: 2C + D + 16 <= W and at most 1 pt less; D <= H; G >= 94; t >= 50; 50 + G + 6 + tiles <= H when not scrolling.
- **Counts at 844 x 390 (47 / 34)**: 0 tiles G 315, S 171; 1 tile leading gauge 169, trailing gauge 315, t 140; 2 tiles G 169, t 140; 3 tiles leading 67, trailing 140; 5 tiles leading 51, trailing 80; 7 tiles only leading scrolls; 9 tiles both scroll.
- **Message** with six tiles at 844: leading gauge 142 to 92 (tile style), no column scrolls, tiles unchanged.
- **Trailing corner**, two pages: full at 844 and 956; no Stop text at 667 and 852; also no Customise at 568 and 693. One page: full at 844, 667 and 693; no Stop text at 568.
- **Large text** at 844: t 80, both columns scroll, page 2 has 1 column.
- Zero size gives all sizes >= 0 and does not crash.

### 12.7 Risks and open checks
iOS code cannot be compiled or run on Windows, and the iOS 26 behaviour below is from knowledge, not tested. Check on a real phone with rotation lock **on** and **off**:
- Upright, Sideways, Turn round, then each tab: never left sideways with the lock on. This relies on `UIDevice.orientation` not reporting landscape while locked. If it does, always request portrait when leaving a Sideways Dashboard.
- Launch with Sideways saved, and return from background with a sheet or off-road open.
- Hiding the tab bar does not reset the Dashboard's state or cause a visible jump.
- Both notch sides: the corners stay clear of the notch and never touch the dial's curve.
- While swiping between pages sideways, the dial passes under the pinned corners.
- Text sizes at 568 and 693 wide: `Start` and `Stop` labels, tile labels on two lines.
