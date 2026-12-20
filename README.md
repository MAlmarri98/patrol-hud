Last updated: 2026-12-20

# PATROL HUD

Personal iPhone HUD for a 2009 Nissan Patrol. Reads live data from an ELM327-compatible Bluetooth LE OBD-II adapter. Swift, SwiftUI, CoreBluetooth, ActivityKit, WidgetKit. iOS 26+. No backend, accounts, analytics or third-party dependencies.

Status: code written (WP0 to WP9). Not yet compiled, signed or run on a device or car. See `docs/TESTING_LIMITS.md`.

Read-only by design: no ECU writes, coding or actuator tests. Clearing fault codes requires engine off and confirmation.

## Quick start

- Demo mode (no car): run the `PatrolHUD` scheme in the Simulator on a Mac, or use the Demo transport in the app.
- Core logic tests (Windows, needs Swift 6.2): `powershell -ExecutionPolicy Bypass -File scripts\test-core.ps1`
- Full build: `xcodegen generate` then open `PatrolHUD.xcodeproj` (Mac), or use CI.

## Install

See `docs/INSTALL.md`. Two routes: Mac with Xcode, or no Mac using GitHub Actions and Sideloadly/AltStore from Windows. Free Apple IDs expire installs after 7 days and may drop the widget and Live Activity.

## Docs

Start at `docs/INDEX.md`.

- `docs/INSTALL.md`: install routes and Apple account limits
- `docs/FIRST_DRIVE.md`: parked first-drive checklist
- `docs/TESTING_LIMITS.md`: what is untested
- `docs/queue.md`: status and open questions
- `docs/PLAN.md`, `docs/DECISIONS.md`, `docs/DESIGN.md`: architecture, decisions, visual spec

## Safety and defaults

Alert thresholds are generic defaults, not Nissan specifications: coolant warning 105 °C, critical 112 °C; voltage (engine running) below 13.0 V or above 15.0 V. All are user-editable.

## Secrets

Personal use. No signing secrets are in the repo. Local signing values go in the gitignored `Config/Signing.local.xcconfig`; CI secrets live in GitHub encrypted secrets.
