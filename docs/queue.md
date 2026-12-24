Last updated: 2026-12-24

# queue

## Status

- PATROL HUD build: code complete for WP0 to WP9 per `PLAN.md` status. Status is "built", not verified.
- Android Flutter (`android_flutter/`, branch `android-flutter`, plan `ANDROID_PLAN.md`):
  - [x] Milestone 1: early APK (connection, dashboard, demo, log sharing).
  - [x] Milestone 2: built and passing in CI (first green: commit `ff406cc`, run 51500795137, 688 tests). Not full parity: `ANDROID.md` has 64 rows same, 20 different, 0 missing, from reading code and tests only.
  - [x] QA defects D1 to D8 fixed in code, not tried on a phone: Back keeps the session, permission requests queue, gravity sensor for off-road angles, GPS speed and course on Android 7, Location hint for scans on Android 7 to 11, background service only after the Bluetooth permission, version text from the build.
  - D7 (night mode Auto) is only explained in Settings: Auto still acts as Off, because there is no brightness reading.
  - [x] D9: the Android choices are recorded in `DECISIONS.md` (2026-12-24).
  - Open: nothing has been run on a phone or in a car yet. Unverified there: Bluetooth connection and reconnect, background running, sensors and their signs, GPS, alerts and sound, screen rotation.
- Next step: first CI build (`.github/workflows/ci.yml`: `core-linux` and `ios` jobs). Then `scripts/test-core.ps1` if Swift is installed on Windows.
- Nothing compiled, signed or run on device. See `TESTING_LIMITS.md`.

## Open questions (need user input)

1. Engine model: 4.8 petrol, 4.5 petrol or 3.0 diesel. Still a placeholder in the brief. Affects default PIDs and expected protocol/timing.
2. Adapter model: still a placeholder in the brief. Affects BLE service/characteristic discovery notes and ELM327 clone quirks.

## Next actions

- [ ] Android: install the newest `PatrolHUD-android-test.apk` on a phone, then confirm or correct the `ANDROID.md` rows.
- [ ] Run first CI build; fix compile errors (expect Swift 6 strict concurrency issues in the app layer first).
- [ ] Run `PatrolCore` tests on CI `core-linux`.
- [ ] Answer open questions 1 and 2.
- [ ] Verify `OBDProtocol.defaultHeader` values (see `PLAN.md` section 10).
- [ ] Decide on the free-account App Group risk (widget and Live Activity).
- [ ] Run `FIRST_DRIVE.md` in a parked car. Record protocol (ATDPN), supported PIDs, ATRV vs PID voltage.
- [ ] Phase B: wait for Apple driving-task approval before enabling `PATROL_CARPLAY=YES`.
- [ ] Review DESIGN section 14 status list drift against DECISIONS 2026-12-20 (ui-ux-designer).
