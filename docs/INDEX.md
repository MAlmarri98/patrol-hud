Last updated: 2026-12-24

# docs/ index

Read this first. Agents read the docs before reading any code.

| File | Owner | Purpose | Status |
|---|---|---|---|
| `PLAN.md` | architect | Approved technical blueprint: layout, work packages, PatrolCore API, CarPlay guide findings, build config, CI, open items | written 2026-12-19 (owned by architect; do not edit here) |
| `DECISIONS.md` | architect | Dated log of every plan change: what, why, who found it | written 2026-12-19 (owned by architect; do not edit here) |
| `DESIGN.md` | ui-ux-designer | HUD visual spec: colours, typography, gauge geometry, layouts, night dimming, Reduce Motion, Live Activity / widget / CarPlay image styles | written |
| `INSTALL.md` | documenter | Two install routes (Mac/Xcode; no Mac via GitHub Actions + Sideloadly/AltStore), free vs paid Apple limits, secret names, Swift on Windows | written |
| `FIRST_DRIVE.md` | documenter | Parked first-drive checklist: pairing, ATDPN, PIDs, ATRV, alerts, DTCs, CarPlay Dashboard, Shortcuts | written |
| `TESTING_LIMITS.md` | documenter | What is untested (nothing compiled or run yet) and why; what needs car, adapter, Mac, CarPlay | written |
| `ANDROID_PLAN.md` | architect | Android Flutter technical plan: file map, interfaces, platform choices, milestones 1-2, CI, Dart rules, risks | written 2026-12-24 (owned by architect; do not edit here) |
| `ANDROID.md` | qa-reviewer | Android vs iPhone parity checklist (`not checked` / `same` / `different` / `missing`) | written (filled by qa-reviewer; do not edit here) |
| `queue.md` | documenter | Current status (both platforms), open questions (engine model, adapter model), next actions | written |
| `AGENT_KPI_REPORT.md` | kpi-analyst | Agent KPI report (owned by kpi-analyst; do not edit here) | see file |
| `code/` | documenter | Per-module code docs (`docs/code/<module>.md`) | not yet written |
| `RESOURCES.md` | documenter | Config, env var names, external services, data, assets, scripts | not yet written |

Repo root:
- `README.md`: what the app is, quick start, links into `docs/`.

Code map (details in `PLAN.md` section 2):
- `PatrolCore/`: pure Swift package (no Apple-only imports). Products: PIDDecoding, ELM327, VehicleState, OBDSimulator. Tests in `PatrolCore/Tests/`.
- `App/`: iPhone app (SwiftUI, AppModel, BLE transport, services, CarPlay, Live Activity controller).
- `AppTests/`: app-level unit tests (demo, CarPlay builder, Live Activity mapping, characteristic selector).
- `Shared/`: code shared by the app and the widget (Activity attributes, HUDKit).
- `Widget/`: widget and Live Activity extension.
- `Config/`: xcconfig files. `Features.xcconfig` holds `PATROL_CARPLAY` (default NO). `Signing.xcconfig` includes gitignored `Signing.local.xcconfig`.
- `project.yml`: XcodeGen spec. Generates `PatrolHUD.xcodeproj` (gitignored).
- `.github/workflows/`: `ci.yml` (core-linux, ios), `release.yml` (unsigned-ipa, optional signed-ipa).
- `scripts/`: `test-core.ps1` / `test-core.sh` (run PatrolCore tests; Swift not auto-installed), `pick-simulator.sh` (CI simulator UDID).

Android map (`android_flutter/`, Flutter app; plan `ANDROID_PLAN.md` section 1, parity `ANDROID.md`). Branch `android-flutter`. Module docs go in `docs/code/`.
- `lib/core/elm/`: ELM327/OBD session, negotiation, poll scheduler, RawCommandPolicy, ClearDTCGuard, Consult-II probe and live.
- `lib/core/speedlimit/`: Overpass road lookup, tile cache, speed limit status, bundled data.
- `lib/core/vehicle/`: acceleration run and test, alerts, settings, dashboard pages and poll planner, fuel economy, trips, off-road engine and attitude/heading, landscape fit, speed fusion, CSV export.
- `lib/core/pid/`, `lib/core/sim/`: metric specs, DTC, custom PID formulas; simulated ELM327 and physics.
- `lib/app/services/`: real phone sensors (motion, compass, location, acceleration GPS), screen/orientation channels, background session, permissions, share, alert notifier, file stores.
- `lib/app/transport/`: BLE, classic and adapter scanning, Bluetooth permissions.
- `lib/app/speed_limit/`, `lib/app/app_model*.dart`: speed limit service and the app model.
- `lib/ui/dashboard/` (`landscape/`, `pages/` for the second page and widget cards), `trips/`, `faults/`, `settings/`, `diagnostics/`, `acceleration/`, `offroad/`, `thresholds/`, `custompids/`, `console/`, `consult/`, `engineprofile/`, `layout/`, `kit/` (theme, arc gauges), `components/`.
- `android/app/` (Kotlin: `MainActivity`, `ScreenChannel`, foreground service), `test/`, `tool/`.
