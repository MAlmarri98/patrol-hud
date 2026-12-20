Last updated: 2026-12-20

# queue

## Status

- PATROL HUD build: code complete for WP0 to WP9 per `PLAN.md` status. Status is "built", not verified.
- Next step: first CI build (`.github/workflows/ci.yml`: `core-linux` and `ios` jobs). Then `scripts/test-core.ps1` if Swift is installed on Windows.
- Nothing compiled, signed or run on device. See `TESTING_LIMITS.md`.

## Open questions (need user input)

1. Engine model: 4.8 petrol, 4.5 petrol or 3.0 diesel. Still a placeholder in the brief. Affects default PIDs and expected protocol/timing.
2. Adapter model: still a placeholder in the brief. Affects BLE service/characteristic discovery notes and ELM327 clone quirks.

## Next actions

- [ ] Run first CI build; fix compile errors (expect Swift 6 strict concurrency issues in the app layer first).
- [ ] Run `PatrolCore` tests on CI `core-linux`.
- [ ] Answer open questions 1 and 2.
- [ ] Verify `OBDProtocol.defaultHeader` values (see `PLAN.md` section 10).
- [ ] Decide on the free-account App Group risk (widget and Live Activity).
- [ ] Run `FIRST_DRIVE.md` in a parked car. Record protocol (ATDPN), supported PIDs, ATRV vs PID voltage.
- [ ] Phase B: wait for Apple driving-task approval before enabling `PATROL_CARPLAY=YES`.
- [ ] Review DESIGN section 14 status list drift against DECISIONS 2026-12-20 (ui-ux-designer).
