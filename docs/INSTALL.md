Last updated: 2026-12-20

# INSTALL

Status: nothing has been compiled, signed or run yet. The first CI build is pending. See `TESTING_LIMITS.md`.

Two routes. Route 1 needs a Mac. Route 2 needs only Windows plus a GitHub account.

## Apple account limits

| Item | Free Apple ID | Paid Apple Developer Program ($99/yr) |
|---|---|---|
| Install on own iPhone | yes, via Xcode or Sideloadly/AltStore | yes, via Xcode or Sideloadly/AltStore |
| Profile/app expiry | 7 days, then re-sign | 1 year per profile |
| Apps per device (sideloaded) | 3 active | no fixed app cap for own devices |
| App Groups | may not work with free profiles | yes |
| Widget extension | may not work (needs App Group) | yes |
| Live Activity / Dynamic Island | may not work (depends on App Group + entitlements) | yes |
| Bluetooth background (`bluetooth-central`) | works when app is installed | works |
| CarPlay Driving Task entitlement | not available | requires Apple approval (Phase B only) |

Notes:
- The app's widget and Live Activity need the App Group `group.<BUNDLE_ID_PREFIX>.patrolhud`. Free profiles may not grant it, so expect the widget and Live Activity to be missing on a free account.
- Sideloaded apps on free accounts expire after 7 days and must be re-signed (AltStore refreshes over Wi-Fi when its host is reachable).
- Phase A CarPlay (Live Activity for the Dashboard) needs no CarPlay entitlement. Phase B is off by default (`PATROL_CARPLAY = NO`).

## Secrets rule

Never commit signing material. The repo ignores `*.p12`, `*.cer`, `*.mobileprovision`, `*.provisionprofile`, `Config/Signing.local.xcconfig`, `App/Info.plist`, `Widget/Info.plist` and `*.xcodeproj`. Team IDs and bundle prefixes live only in your local `Config/Signing.local.xcconfig` or in GitHub encrypted secrets.

## Route 1: Mac with Xcode

1. Install Xcode 26 or newer from the Mac App Store. Open it once and accept the license.
2. Install XcodeGen: `brew install xcodegen`.
3. Clone the repo. In Terminal, from the repo root: `xcodegen generate`. This creates `PatrolHUD.xcodeproj` (gitignored).
4. Create `Config/Signing.local.xcconfig` (gitignored) with:
   ```
   DEVELOPMENT_TEAM = <your 10-char team ID>
   BUNDLE_ID_PREFIX = <your reverse-DNS prefix, e.g. com.yourname>
   ```
   Xcode/XcodeGen reads it through `#include?` in `Config/Signing.xcconfig`. `BUNDLE_ID_PREFIX` must be unique.
5. Xcode > Settings > Accounts: add your Apple ID. Select a team.
6. Open `PatrolHUD.xcodeproj`. Select scheme `PatrolHUD`. Select target `PatrolHUD` > Signing & Capabilities. Confirm the team is set for the app and the `PatrolHUDWidget` target.
7. Run unit tests first: Product > Test (on an iPhone simulator). Also run `swift test --package-path PatrolCore` in Terminal.
8. Phone: Settings > Privacy & Security > Developer Mode > On (iOS 16+; the phone restarts). Connect by cable, trust the Mac.
9. Select the phone as destination, press Run. On the phone: Settings > General > VPN & Device Management > trust your developer profile.
10. Keep the cable only for the first install. Free profiles expire after 7 days: rebuild and Run again.

For CarPlay Phase B: set `PATROL_CARPLAY = YES` in `Config/Features.xcconfig` only after Apple approves the driving-task entitlement. Phase B is not built by default.

## Route 2: No Mac, cloud build with GitHub Actions, install from Windows

### A. One-time setup

1. Create a GitHub account. Fork or push the repo to a private GitHub repo.
2. GitHub repo > Actions: enable workflows.
3. Install iTunes (from Apple, not Microsoft Store) or the iCloud for Windows app, so the Apple USB driver is present.
4. Install Sideloadly (sideloadly.io) or AltStore (altstore.io, needs iTunes and iCloud, and a Wi-Fi sync).
5. Phone: enable Developer Mode (see Route 1 step 8).

### B. Build an unsigned IPA (no Apple account needed for the build)

1. GitHub repo > Actions > `release` workflow > Run workflow. Leave `carplay` unchecked.
2. Wait for the `unsigned-ipa` job. It runs on macOS with `CODE_SIGNING_ALLOWED=NO` and produces the artifact `PatrolHUD-unsigned.ipa`.
3. Download the artifact from the run page. Unzip the outer zip. You get `PatrolHUD-unsigned.ipa`.

The unsigned IPA cannot be installed on its own. A signer step (Sideloadly/AltStore) is needed.

### C. Sign and install from Windows

1. Connect the iPhone with a cable. Unlock it and tap Trust.
2. Open Sideloadly. Select the iPhone. Drag `PatrolHUD-unsigned.ipa` in.
3. Enter your Apple ID. Enter the Apple ID password, then the 2FA code if asked. Use an app-specific password only if Sideloadly asks for one.
4. Start. On the phone: Settings > General > VPN & Device Management > trust your Apple ID profile.
5. Free accounts: the install expires in 7 days. Re-run Sideloadly to re-sign before then. Keep AltStore running on Windows with iTunes to auto-refresh over Wi-Fi.

### D. Optional signed CI build (paid account only)

The `signed-ipa` job in `release.yml` runs only when the repo has the secrets below and environment `signing` is set up. It builds a signed IPA with a debugging export method.

GitHub repo > Settings > Secrets and variables > Actions (encrypted; never commit values):

| Secret | Holds |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | base64 of your Apple Development `.p12` |
| `P12_PASSWORD` | password of that `.p12` |
| `APP_PROFILE_BASE64` | base64 of the app `.mobileprovision` |
| `WIDGET_PROFILE_BASE64` | base64 of the widget `.mobileprovision` |
| `KEYCHAIN_PASSWORD` | any random string, used for the temporary CI keychain |
| `TEAM_ID` | 10-char team ID |
| `BUNDLE_ID_PREFIX` | your reverse-DNS prefix |

The signed job needs paid-account profiles. A free account cannot produce these profiles reliably. The keychain and profile files are removed in an `if: always()` step. Do not paste any of these values into code, docs, issues or logs.

## See it running (demo mode, no iPhone needed)

The CI workflow has a `demo-preview` job that builds the app for the iOS simulator and runs it in demo mode on a Mac in the cloud.

1. GitHub repo > Actions > open the latest `CI` run (green check). Scroll to Artifacts at the bottom of the run page.
2. Download `demo-preview`: a ~40 s screen recording of the driving scenario plus screenshots for driving, overheating and low voltage. Unzip and open the `.mov` and `.png` files.
3. Download `simulator-app`: it contains `PatrolHUD-simulator.zip` (a simulator build of the app, not installable on a real iPhone).
4. To click through it yourself, upload that zip to a browser-based iOS simulator service such as Appetize.io, choose an iPhone device, and launch. In the app, pick a demo scenario (or use launch args `-demoScenario driving -skipOnboarding` if the service supports them).

Notes:
- You must create the Appetize.io (or similar) account yourself. Free tiers have limits (for example session minutes) and may change; check the service's current terms.
- The simulator build has no real Bluetooth, so only demo mode works. Real BLE and CarPlay cannot be seen this way; they need a real iPhone and adapter.
- Artifacts expire after the GitHub retention period (90 days by default).

## Swift on Windows (only to run `scripts/test-core.ps1`)

Swift is NOT installed by any script. The scripts only check for it.

1. Install Visual Studio Build Tools (C++ workload) or the full Visual Studio, which provides the Windows SDK and linker.
2. Download the Swift 6.2 Windows toolchain from https://www.swift.org/install/windows/ and run its installer, or use the `winget`/`swiftly` route described there.
3. Open a new PowerShell. Run `swift --version`. It must report 6.2 or newer.
4. From the repo root: `powershell -ExecutionPolicy Bypass -File scripts\test-core.ps1`. This runs `swift test --package-path PatrolCore`.
5. If `swift` is missing, the script prints the install URL and exits with code 127.

PatrolCore is pure Swift with no Apple-only imports, so these tests run on Windows. The iOS app, widget and Live Activity do not build on Windows.

## Troubleshooting pointers

- `xcodegen: command not found` on Mac: install with Homebrew.
- Widget or Live Activity missing on free account: expected (see limits table).
- Build fails with "No profiles for bundle ID": `BUNDLE_ID_PREFIX` is not unique or not set in `Signing.local.xcconfig`.
- App expired after 7 days: re-sign or re-install. Data is not kept across a reinstall unless the device is backed up.
