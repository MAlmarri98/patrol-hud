# PATROL HUD for Android: parity checklist

Compares the Android app with the iPhone app at `539759f`. Plan: `docs/ANDROID_PLAN.md`. Filled in by qa-reviewer.

Android column: `not checked` | `same` | `different` (say how) | `missing`. "M" = planned milestone. A row is `same` only if its settings, texts, limits and error messages match too.

## 1. Shell and look

| Feature | M | Android | Notes |
|---|---|---|---|
| Five tabs: Dashboard, Trips, Fault codes, Diagnostics, Settings | 1 | same | Same tabs, order and names (the tab reads "Faults" on both). Back at a tab's first page sends the app to the background and keeps the session (iPhone has no back button). Not tried on a phone |
| Ridge theme: standard, night, high contrast, dimming | 1 | different | Colours, fonts and layout as in Swift. Reduce transparency is always off: Android has no such setting |
| Font and icons | 1 | different | Planned: Inter, Roboto Flex, Cupertino Icons instead of SF Pro and SF Symbols |
| Glass bars and capsules | 1 | different | Planned: solid surface |
| Reduce motion, large text, screen-reader labels | 1 | same | Read from the Android animation setting; sweep, pulse and sliding are skipped |
| App icon | 1 | same | From the same picture, by build settings; look not checked on a phone |

## 2. Dashboard, upright

| Feature | M | Android | Notes |
|---|---|---|---|
| Hero dial: rpm arc, bands, ridge, needle, speed digits | 1 | same | Red zone, numerals, peak mark, wake and sign size use the same numbers as Swift |
| Smooth fused speed (car + GPS when available) | 1 | same | Same constants; Dart adds its own prediction of the rpm rate limit |
| Start-up sweep | 1 | same |  |
| Side gauges left and right, peak hold | 1 | same |  |
| Tiles (up to 6) | 1 | different | Android hides a tile the car reports as not supported on standard OBD-II; Swift keeps it with an unsupported state |
| Fuel economy card, "Estimated" label | 1 | same |  |
| Connection banner, Start/Stop | 1 | same | One addition: the last error is shown under the state when not connected |
| Alert banner, acknowledge/mute | 1 | different | Mute hides only that alert for 60 s; in Swift it hides the whole banner, new alerts included |
| Header collapses while scrolling | 2 | same |  |
| Fuel range card, refuel sheet | 2 | same |  |
| Gauge detail sheet with graph and peak reset | 2 | same | Close button is a back or clear button |
| Long press: change gauge (picker) | 2 | different | Own menu in place of the native iOS menu; same entries |
| Horsepower estimate, boost | 1 | same |  |
| Speed-limit sign, red digits when over | 2 | same |  |

## 3. Dashboard, sideways

| Feature | M | Android | Notes |
|---|---|---|---|
| Six tiles visible without scrolling, three per side | 2 | same | Same fitting numbers; hidden unsupported tiles do not count |
| Side gauges, large dial, corners | 2 | same |  |
| Rotate button | 2 | different | Same modes and lock mark; no large text label on long press |
| "Turn the other way round" offer, refused message | 2 | same |  |
| Alert and connection message slot | 2 | same |  |
| Notch or camera on either side | 2 | same | Uses the Android safe areas; not seen on a phone |

## 4. Page 2 (My page)

| Feature | M | Android | Notes |
|---|---|---|---|
| Swipe between pages, dots, last page remembered | 2 | same |  |
| Add, move (drag), resize, remove widgets (max 12) | 2 | same | Largest page 12 widgets, as Swift |
| Data picker: car, trip, phone values, custom PIDs | 2 | same |  |
| All widget styles and the style editor | 2 | same |  |
| Graph widget with time span | 2 | same |  |
| Unavailable data explained | 2 | same |  |
| Remove page (confirm), sideways layout | 2 | same |  |

## 5. Trips and acceleration

| Feature | M | Android | Notes |
|---|---|---|---|
| Automatic trip recording | 1 | same |  |
| Trip list: distance, fuel, average; delete | 2 | different | Own Edit and Remove row in place of the iOS swipe; same texts and figures |
| Trip detail: charts, events | 2 | same |  |
| CSV export | 2 | same | Android share sheet |
| Acceleration: 0-100, 100-200, 0-200, quarter mile, trap speed | 2 | same |  |
| Acceleration: car or GPS source, history, delete | 2 | different | Same from Android 8. Android 7 gives no speed accuracy, so the GPS source takes every speed there. If location is refused, start again after allowing it |

## 6. Off-road

| Feature | M | Android | Notes |
|---|---|---|---|
| Roll and pitch instrument with vehicle shapes | 2 | same | Same signs and drawing. Uses the gravity sensor, like iPhone. A phone without that sensor uses the raw accelerometer, where braking and cornering tilt the reading. Check on a real phone |
| Heading, altitude, speed, compass note | 2 | different | Same from Android 8. Android 7 gives no accuracy, so GPS speed and course are used there without the quality check |
| Set level, reset level (confirm) | 2 | same |  |
| Maximum tilt, reset and undo | 2 | same | Same logic. Only a phone without a gravity sensor can still have the maximum raised by braking and cornering |
| Warning angle sheet (off by default) | 2 | different | Same choices (off, 5-45), but braking and cornering can set off the warning (raw accelerometer) |
| Location denied: Open Settings | 2 | same |  |

## 7. Fault codes

| Feature | M | Android | Notes |
|---|---|---|---|
| Read stored and pending codes | 2 | same |  |
| Descriptions, "not available" text | 2 | same | Read errors use plain sentences; iPhone prints the raw error |
| Clear codes: "Engine is off" switch, confirm, guard | 2 | same | `04` is sent only after a fresh rpm check. Old result text is cleared when the sheet opens; iPhone keeps it |
| "Not available in Consult II mode yet" | 2 | same |  |

## 8. Diagnostics

| Feature | M | Android | Notes |
|---|---|---|---|
| Start/Stop, adapter, ELM version, protocol, method | 1 | same |  |
| Readings per second, timeouts, NO DATA, last error | 1 | same |  |
| Supported PIDs | 1 | same |  |
| Fuel learning (km learned, calibrated and raw) | 1 | same |  |
| Session log and share | 1 | same |  |
| Speed-limit status and Copy status | 2 | same |  |
| Raw console: send, clear, copy, share, blocked commands | 2 | same |  |
| Consult II live: table, copy, share | 2 | same |  |
| Consult II probe: run, cancel, copy, share | 2 | same |  |

## 9. Settings

| Feature | M | Android | Notes |
|---|---|---|---|
| Data source: demo (6 scenarios) or Bluetooth adapter | 1 | same |  |
| Adapter picker: scan, remembered, forget | 1 | different | Planned: also lists paired Bluetooth Classic adapters |
| Vehicle protocol: Standard OBD-II, Nissan Consult II, Mercedes E63 W213 | 1 | different | Same three choices. Android also tries the other Nissan/standard protocol by itself and remembers the one that answered; iPhone runs only the chosen one |
| Thresholds: per rule, warn/critical, engine running only, reset | 2 | same | Label without "(CarPlay)" |
| Consecutive samples | 1 | same |  |
| Screen direction: Automatic, Upright, Sideways; Turn the other way round | 2 | same | Help text names the Android quick setting |
| Night mode Auto/On/Off, High contrast, Dimming | 1 | different | Auto acts as Off (no screen-brightness reading), and Settings says so; iPhone turns night on at low brightness. On and Off are the same |
| Keep screen awake while driving | 1 | same |  |
| Speed limit warning, tolerance 5 to 25 km/h | 2 | same |  |
| Fuel economy calibration (litres, km), reset learning | 1 | same |  |
| Fuel range and fill-ups | 2 | same |  |
| Engine profile: presets, scale, rpm bands | 2 | same |  |
| Gauge layout editor, reset | 2 | same | Buttons for the order |
| Custom PIDs: list, edit, test, slow poll | 2 | same |  |
| About, font licences, OpenStreetMap credit | 1 | different | Version comes from the build (`pubspec.yaml`). Android has an extra Licences page |

## 10. Behind the screens

| Feature | M | Android | Notes |
|---|---|---|---|
| Read-only rules: RawCommandPolicy, ClearDTCGuard, Consult and probe allow-lists, with tests | 1 | same | Allow-lists compared line by line. Code reading only |
| Bluetooth LE adapters | 1 | different | Same adapters, services, remembered adapter. Android asks per version: 12+ Bluetooth, 7-11 location (scan only). On 7-11 the scan finds nothing if the phone's Location switch is off; the app shows a hint about that |
| Bluetooth Classic adapters | 1 | different | Android only |
| Reconnects by itself | 1 | same | Same waits (1, 2, 4 ... 30 s) and restart when Bluetooth comes back on. Not tested on a phone |
| Standard OBD-II polling, all metrics | 1 | same |  |
| Consult II polling, background values | 1 | different | Same requests and read-only list; started by automatic protocol choice too |
| Speed limits: UAE data, tile cache, online lookup, main-road matching | 2 | same |  |
| Speed limits: location asked only when switched on | 2 | same | Location switch off is tried again every 5 s |
| Alert notifications and sound | 2 | different | Same texts, same tones, same repeat rule. Android also vibrates |
| Keeps running in the background | 2 | different | Permanent notification while connected, only after the Bluetooth permission is given. Stops on Stop and when the app is swiped away. Not tried on a phone |
| Settings survive restart; demo data never saved | 1 | same |  |

## 11. iPhone only (not planned)
CarPlay, Live Activity and Dynamic Island, home-screen widget, Siri Shortcuts, Bluetooth state restoration.

## 12. Tests ported

| Group | Swift | Dart |
|---|---|---|
| PIDDecoding | 54 | 54 |
| ELM327 | 128 | 128 |
| OBDSimulator | 23 | 23 |
| Integration | 13 | 13 |
| VehicleState | 335 | 339 (all 335, 4 more) |
| **PatrolCore total** | **553** | **557** |
| App tests that apply | 21 | 21 (102 more written for Android) |
| App tests, iPhone only | 29 | not applicable |
