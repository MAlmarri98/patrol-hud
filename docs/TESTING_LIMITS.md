Last updated: 2026-12-20

# TESTING LIMITS

Plain statement: NOTHING in this repo has been compiled, run or tested. The host is Windows with no Swift toolchain and no Xcode. CI has not run yet. "Built" in `PLAN.md` means code written, not verified.

## What was NOT tested

| Area | Why not tested | What is needed |
|---|---|---|
| PatrolCore Swift code (all WPs) | No Swift toolchain on host | `scripts/test-core.ps1` on Windows with Swift 6.2, or CI `core-linux` job |
| iOS app, widget, Live Activity compile | No Xcode/Mac on host | CI `ios` job (macos-26), or a Mac |
| Simulator UI and demo mode | No Mac | CI `xcodebuild test` on simulator, or a Mac |
| Real ELM327 response timing | No car, no adapter | Real adapter in a car |
| K-line init timing (protocols 3/4/5 slow init, 10+ s) | No K-line car | Real 2009 Patrol, or a K-line simulator with real timing |
| CAN protocols 6-9 detection | No car | Real car |
| Supported-PID bitmaps (0100/0120/0140) | No car | Real car |
| Nissan-specific values | Not standard PIDs; deliberately not guessed | Custom PID/raw console against real ECU |
| Fault code read (03/07) and clear (04) | No car; clear is guarded and not exercised | Real car with engine off, confirmation flow |
| BLE scan, pairing, auto-reconnect backoff | No BLE adapter | Real adapter |
| BLE state restoration (`bluetooth-central`) | Requires real device and background system behaviour | Real iPhone, real adapter, app killed by system |
| Background polling cadence while locked | System-controlled | Real iPhone in car |
| Live Activity on lock screen and CarPlay Dashboard | No CarPlay screen | Real iPhone connected to a CarPlay head unit |
| Live Activity `.supplementalActivityFamilies([.small])` appearance | No CarPlay screen | CarPlay head unit |
| Shortcuts "CarPlay connects" automation | No CarPlay; automation runs on device | Real iPhone + CarPlay |
| Sound and local notification alert behaviour | Needs device audio and notification permission | Real iPhone |
| Direct-sun readability, night dimming, Reduce Motion | Needs device and light | Real iPhone outdoors and at night |
| 60 fps startup sweep and peak-hold timing | Needs device profiling | Real iPhone with Instruments |
| Screen stays awake while driving | Needs device | Real iPhone |
| Widget (`systemSmall`) with App Group | Free Apple account may not grant App Group | Paid account, or accept it is absent |
| Live Activity and widget on free Apple account | Entitlements may be unavailable | Paid account |
| CarPlay Phase B (driving-task app) | Entitlement needs Apple approval; flag is NO | Apple approval, then `PATROL_CARPLAY=YES` on a real CarPlay head unit |
| CarPlay App Review (Faults tab risk) | Not submitted | App Review outcome |
| Signed IPA (`signed-ipa` CI job) | Needs paid account secrets | Paid account and GitHub secrets |
| Sideloadly/AltStore install and 7-day re-sign | Not performed | Windows PC, iPhone, Apple ID |
| XcodeGen nested xcconfig variable expansion | Not generated yet | Run `xcodegen generate` on a Mac or CI |
| `OBDProtocol.defaultHeader` values | Unverified against real ECU | Check against the car's responses |
| `PatrolHUDTests` importing `PatrolCore` | Not compiled | CI ios job |
| `UNUserNotificationCenterDelegate` isolation under Swift 6 strict concurrency | Not compiled | CI ios job |

## What has been verified

Nothing has been executed. Only static reading of the code and plan documents was done.

## Known risks to watch

- Swift 6 strict concurrency may flag isolation errors only at compile time.
- `ATDPN` and protocol fallback behaviour depends on the specific adapter firmware.
- Free Apple accounts may silently drop App Group entitlements, which removes the widget and Live Activity.
- CarPlay Phase B may be rejected by Apple; Phase B must not be enabled for shipping builds until approved.

## How to close gaps

1. Run `scripts/test-core.ps1` (Windows, needs Swift 6.2) or the CI `core-linux` job.
2. Run the CI `ios` job. It builds, runs tests on a simulator, and compile-checks the CarPlay path with `PATROL_CARPLAY=YES`.
3. Complete `FIRST_DRIVE.md` in a parked car. Record results in `queue.md`.
