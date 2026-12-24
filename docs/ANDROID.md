# PATROL HUD for Android: parity checklist

Compares the Android app with the iPhone app at `539759f`. Plan: `docs/ANDROID_PLAN.md`. Filled in by qa-reviewer.

Android column: `not checked` | `same` | `different` (say how) | `missing`. "M" = planned milestone. A row is `same` only if its settings, texts, limits and error messages match too.

## 1. Shell and look

| Feature | M | Android | Notes |
|---|---|---|---|
| Five tabs: Dashboard, Trips, Fault codes, Diagnostics, Settings | 1 | not checked | |
| Ridge theme: standard, night, high contrast, dimming | 1 | not checked | |
| Font and icons | 1 | different | Planned: Inter, Roboto Flex, Cupertino Icons instead of SF Pro and SF Symbols |
| Glass bars and capsules | 1 | different | Planned: solid surface |
| Reduce motion, large text, screen-reader labels | 1 | not checked | |
| App icon | 1 | not checked | |

## 2. Dashboard, upright

| Feature | M | Android | Notes |
|---|---|---|---|
| Hero dial: rpm arc, bands, ridge, needle, speed digits | 1 | not checked | |
| Smooth fused speed (car + GPS when available) | 1 | not checked | GPS part M2 |
| Start-up sweep | 1 | not checked | |
| Side gauges left and right, peak hold | 1 | not checked | |
| Tiles (up to 6) | 1 | not checked | |
| Fuel economy card, "Estimated" label | 1 | not checked | |
| Connection banner, Start/Stop | 1 | not checked | |
| Alert banner, acknowledge/mute | 1 | not checked | |
| Header collapses while scrolling | 2 | not checked | |
| Fuel range card, refuel sheet | 2 | not checked | |
| Gauge detail sheet with graph and peak reset | 2 | not checked | |
| Long press: change gauge (picker) | 2 | not checked | |
| Horsepower estimate, boost | 1 | not checked | |
| Speed-limit sign, red digits when over | 2 | not checked | |

## 3. Dashboard, sideways

| Feature | M | Android | Notes |
|---|---|---|---|
| Six tiles visible without scrolling, three per side | 2 | not checked | Check 640 x 360, 780 x 360, 915 x 412 |
| Side gauges, large dial, corners | 2 | not checked | |
| Rotate button | 2 | not checked | |
| "Turn the other way round" offer, refused message | 2 | not checked | |
| Alert and connection message slot | 2 | not checked | |
| Notch or camera on either side | 2 | not checked | |

## 4. Page 2 (My page)

| Feature | M | Android | Notes |
|---|---|---|---|
| Swipe between pages, dots, last page remembered | 2 | not checked | |
| Add, move (drag), resize, remove widgets (max 12) | 2 | not checked | |
| Data picker: car, trip, phone values, custom PIDs | 2 | not checked | |
| All widget styles and the style editor | 2 | not checked | |
| Graph widget with time span | 2 | not checked | |
| Unavailable data explained | 2 | not checked | |
| Remove page (confirm), sideways layout | 2 | not checked | |

## 5. Trips and acceleration

| Feature | M | Android | Notes |
|---|---|---|---|
| Automatic trip recording | 1 | not checked | List shown in M2 |
| Trip list: distance, fuel, average; delete | 2 | not checked | |
| Trip detail: charts, events | 2 | not checked | |
| CSV export | 2 | not checked | |
| Acceleration: 0-100, 100-200, 0-200, quarter mile, trap speed | 2 | not checked | |
| Acceleration: car or GPS source, history, delete | 2 | not checked | |

## 6. Off-road

| Feature | M | Android | Notes |
|---|---|---|---|
| Roll and pitch instrument with vehicle shapes | 2 | not checked | Check signs on a real phone, upright and sideways |
| Heading, altitude, speed, compass note | 2 | not checked | |
| Set level, reset level (confirm) | 2 | not checked | |
| Maximum tilt, reset and undo | 2 | not checked | |
| Warning angle sheet (off by default) | 2 | not checked | |
| Location denied: Open Settings | 2 | not checked | |

## 7. Fault codes

| Feature | M | Android | Notes |
|---|---|---|---|
| Read stored and pending codes | 2 | not checked | |
| Descriptions, "not available" text | 2 | not checked | |
| Clear codes: "Engine is off" switch, confirm, guard | 2 | not checked | |
| "Not available in Consult II mode yet" | 2 | not checked | |

## 8. Diagnostics

| Feature | M | Android | Notes |
|---|---|---|---|
| Start/Stop, adapter, ELM version, protocol, method | 1 | not checked | |
| Readings per second, timeouts, NO DATA, last error | 1 | not checked | |
| Supported PIDs | 1 | not checked | |
| Fuel learning (km learned, calibrated and raw) | 1 | not checked | |
| Session log and share | 1 | not checked | |
| Speed-limit status and Copy status | 2 | not checked | |
| Raw console: send, clear, copy, share, blocked commands | 2 | not checked | |
| Consult II live: table, copy, share | 2 | not checked | |
| Consult II probe: run, cancel, copy, share | 2 | not checked | |

## 9. Settings

| Feature | M | Android | Notes |
|---|---|---|---|
| Data source: demo (6 scenarios) or Bluetooth adapter | 1 | not checked | |
| Adapter picker: scan, remembered, forget | 1 | different | Planned: also lists paired Bluetooth Classic adapters |
| Vehicle protocol: Standard OBD-II, Nissan Consult II, Mercedes E63 W213 | 1 | not checked | |
| Thresholds: per rule, warn/critical, engine running only, reset | 2 | not checked | |
| Consecutive samples | 1 | not checked | |
| Screen direction: Automatic, Upright, Sideways; Turn the other way round | 2 | not checked | |
| Night mode Auto/On/Off, High contrast, Dimming | 1 | not checked | |
| Keep screen awake while driving | 1 | not checked | |
| Speed limit warning, tolerance 5 to 25 km/h | 2 | not checked | |
| Fuel economy calibration (litres, km), reset learning | 1 | not checked | |
| Fuel range and fill-ups | 2 | not checked | |
| Engine profile: presets, scale, rpm bands | 2 | not checked | |
| Gauge layout editor, reset | 2 | not checked | |
| Custom PIDs: list, edit, test, slow poll | 2 | not checked | |
| About, font licences, OpenStreetMap credit | 1 | not checked | |

## 10. Behind the screens

| Feature | M | Android | Notes |
|---|---|---|---|
| Read-only rules: RawCommandPolicy, ClearDTCGuard, Consult and probe allow-lists, with tests | 1 | not checked | Probe and clear codes M2 |
| Bluetooth LE adapters | 1 | not checked | |
| Bluetooth Classic adapters | 1 | different | Android only |
| Reconnects by itself | 1 | not checked | |
| Standard OBD-II polling, all metrics | 1 | not checked | |
| Consult II polling, background values | 1 | not checked | |
| Speed limits: UAE data, tile cache, online lookup, main-road matching | 2 | not checked | |
| Speed limits: location asked only when switched on | 2 | not checked | |
| Alert notifications and sound | 2 | not checked | |
| Keeps running in the background | 2 | different | Planned: permanent notification while connected |
| Settings survive restart; demo data never saved | 1 | not checked | |

## 11. iPhone only (not planned)
CarPlay, Live Activity and Dynamic Island, home-screen widget, Siri Shortcuts, Bluetooth state restoration.

## 12. Tests ported

| Group | Swift | Dart |
|---|---|---|
| PIDDecoding | 54 | |
| ELM327 | 128 | |
| OBDSimulator | 23 | |
| Integration | 13 | |
| VehicleState | 335 | |
| **PatrolCore total** | **553** | |
| App tests that apply | 21 | |
| App tests, iPhone only | 29 | not applicable |
