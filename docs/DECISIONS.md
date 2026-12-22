# Decisions log

Newest first. Format: date, change, reason, found by.

## 2026-12-22: Conformance review of the Ridge redesign (architect)
- **Changed:** the phone UI follows the "Ridge" DESIGN.md: a solid tapered RPM arc instead of a segmented one, plus shared components in `Shared/HUDKit` and `App/UI/Components`. PLAN 4.3 has been updated.
  - Found by: ui-ux-designer (design), developer (build).
- **Changed (accepted):** charts are built as `HUDTimeChart` and `HUDChartRule`, not the `.hudChart()` and `HUDReferenceRule` named in DESIGN section 11.
  - Why: the names differ only, and every caller uses the built names.
  - Found by: architect.
- **Status:** reviewed by reading only. The first CI run must confirm it compiles.

## 2026-12-20: Conformance review after stages 1-5 (architect)
- **Changed (accepted):** the CarPlay tabs are Engine (grid), Status (list with image row) and Faults (read-only DTC list), replacing PLAN's status grid, gauges list and alerts list. PLAN 4.5 has been updated.
  - Why: it follows DESIGN.md section 14, stays within Tab/Grid/List templates and the 8-button/12-item/depth-2 limits, and has no clearing in CarPlay. An App Review risk is logged in PLAN section 10.
  - Found by: developer (WP8), following ui-ux-designer's DESIGN.md.
- **Changed (accepted):** the RPM peak-hold marker is 5 s with a 400 rpm/s decay, drawn by WP5 `PeakTracker`; the core `PeakHold` (3 s) is no longer used by the dashboard. The widget footer uses only the absolute "As of HH:mm" time. This closes the PLAN section 10 open item.
  - Why: DESIGN.md owns visual timing, and the marker is decorative, never a displayed value.
  - Found by: developer (WP5/WP7).
- **Kept:** the CarPlay refresh is strictly 10 s with no immediate bypass for alerts. DESIGN section 14 says "immediately", but the code and PLAN follow Apple's rule, so DESIGN must be reworded.
  - Found by: architect.
- **Status:** WP0-WP9 are marked `built`. Nothing has been compiled or tested on macOS yet; the first CI run must confirm it.

## 2026-12-19: WP0 skeleton built (developer)
- **Changed:** the Features.xcconfig flag now exports `PATROL_SWIFT_CONDITIONS` and `PATROL_APP_ENTITLEMENTS`, and project.yml applies them per target.
  - Why: target-level application avoids shadowing by XcodeGen presets and keeps the app entitlements off the widget and tests.
- **Changed:** small contract additions (public inits, Equatable/Hashable conformances, FormulaError, optional PollScheduler.next, nonisolated event streams, test helpers). Full list in PLAN.md 3.5.
  - Why: they were needed for cross-module use, Swift 6 strict concurrency and testability.
- **Note:** there is no Swift toolchain on the host, so the skeleton was reviewed by hand only. The first CI or Mac build must confirm it compiles.

## 2026-12-19: Initial plan (architect, design mode, 2 review rounds)
- **Decided:** all protocol, decoding, state, alert, trip and simulator logic goes in the pure SwiftPM package `PatrolCore` (Foundation only).
  - Why: the host is Windows with no Mac, so this logic must be testable on Linux CI and on Windows when a toolchain is available.
- **Decided:** the shared value types (`MetricKey`, `Sample`, `Reading`, `EngineStatus`, `Scenario`, `TimeSource`, `LogEntry`) live in `PIDDecoding/CoreTypes.swift` and are owned by WP0.
  - Why: the review found a dependency cycle between ELM327 and VehicleState.
- **Decided:** the CarPlay flag is set through an xcconfig variable (`PATROL_CARPLAY`) that drives both `SWIFT_ACTIVE_COMPILATION_CONDITIONS` and `CODE_SIGN_ENTITLEMENTS`. The CarPlay scene is declared dynamically in the AppDelegate.
  - Why: this gives one Info.plist and no hand-edited project files. The entitlement stays out of the default build.
- **Decided:** reconnect backoff applies only to failures. Waiting for an absent adapter uses the CoreBluetooth pending connect.
  - Why: a pending connect works in the background with no timers.
- **Decided:** the raw console uses an allowlist (`RawCommandPolicy`), and mode 04 is reachable only through `ClearDTCGuard`.
  - Why: the client requires the app to be read-only.
- **Decided:** CarPlay Phase B uses only Tab bar, Grid and List templates, at depth 2 or less, with refreshes no faster than every 10 s through `RefreshGate`. It has no settings, console or DTC clearing.
  - Found by: architect, from the Apple CarPlay Developer Guide (October 2026 edition): the 10 s refresh rule, depth 2 on iOS 26.3 and earlier, no maintenance features in CarPlay.
- **Decided:** all app and App Group files use `.completeUntilFirstUserAuthentication`.
  - Found by: architect, from the guide: the phone is usually locked during CarPlay, so class A/B data is unreadable.
- **Decided:** the widget uses `.supportedFamilies([.systemSmall])` without `disfavoredLocations`, and the Live Activity uses `.supplementalActivityFamilies([.small])`. Phase A needs no entitlement.
  - Found by: architect, from the guide.
