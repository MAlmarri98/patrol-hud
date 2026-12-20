Last updated: 2026-12-20

# FIRST DRIVE (parked checklist)

Run this in a parked car, engine off unless a step says otherwise. Nothing here has been tested on a real car. Expect surprises. Stop if anything looks wrong.

Generic alert defaults are NOT Nissan specifications: coolant warn 105 °C / critical 112 °C; voltage (engine running) below 13.0 V or above 15.0 V. Change them in Settings if your car or adapter needs it.

## 0. Before leaving home

- [ ] Phone charged. Bluetooth on. Install done (see `INSTALL.md`).
- [ ] Adapter plugged into the OBD-II port (under dash, driver side). Ignition OFF.
- [ ] Run the app in Demo mode once and confirm gauges, alerts and sound work.
- [ ] Note your engine model and adapter model. They are still unknown in the project (see `queue.md`).

## 1. Ignition on, engine off

- [ ] Turn ignition to ON (do not start). Adapter LED should light.
- [ ] Open PATROL HUD. Settings > Transport = Bluetooth. Scan.
- [ ] Select your adapter. It should be remembered; next time auto-reconnect should work.
- [ ] Diagnostics screen: note connection state, RSSI if shown, and the log of init results (ATZ, ATE0, ATL0, ATS0, ATH0, ATSP0, 0100).
- [ ] Confirm ATDPN is logged. Write down the protocol number (e.g. 6 = ISO 15765 CAN, 3/4/5 = K-line). Record it.
- [ ] If init fails: note the exact error (UNABLE TO CONNECT, BUS INIT ERROR, NO DATA). Do not force it. K-line cars can take 10+ s to init; wait.

## 2. Supported PIDs

- [ ] Diagnostics: supported-PID bitmaps (0100, 0120, 0140) were read. Count of supported PIDs is shown.
- [ ] Gauges show only PIDs the car reports. Missing PIDs show "--". Anything showing a number that the car does not support is a bug: report it.
- [ ] Coolant and intake temperatures: with engine off, coolant should read near ambient (may show "--" if the ECU does not answer with the ignition off; that is acceptable).

## 3. ATRV versus PID voltage

- [ ] Compare the voltage shown (PID 0142 or fallback ATRV) with a multimeter across the battery terminals. Ignition on, engine off: expect about 12.0 to 12.8 V. Note the difference.

## 4. Comparison with another reader

- [ ] Plug in a second OBD reader app or known-good scan tool, if you have one. Compare RPM, speed, coolant at idle. Large differences mean a decode or protocol problem.

## 5. Start engine (parked, handbrake on, neutral or P)

- [ ] Start the engine. Watch the cold-start readings: RPM should rise then settle at idle; coolant should climb slowly.
- [ ] Voltage with engine running should sit above 13.0 V and below 15.0 V. If it does not, stop and check the charging system.
- [ ] Peak-hold marker on the RPM arc should reset after about 5 s. Decay is 400 rpm/s.
- [ ] Sample rate in Diagnostics: note it. RPM should update most often. Expect a few readings per second, not 60.
- [ ] Engine off after: confirm the app returns to "--" or stale state rather than holding old values.

## 6. Alert tests (use Demo mode, then compare with the car)

- [ ] Demo > overheating scenario: coolant warning, then critical. Sound plays and a local notification appears only after several consecutive samples.
- [ ] Demo > low voltage scenario: voltage alert fires with engine running.
- [ ] Demo > disconnection scenario: status shows disconnected; no value is invented.
- [ ] Confirm the alert clears when the condition clears.

## 7. Fault codes (read only)

- [ ] Faults screen: read stored codes (mode 03) and pending codes (mode 07). Write them down exactly.
- [ ] Do NOT clear codes in this session. Clear (mode 04) requires engine OFF plus two confirmations. Only do it deliberately, after writing the codes down.

## 8. Raw console (optional, read only)

- [ ] Try `0100` or `010C` in the raw console. Responses should match the decoded values. Writes and actuator commands are blocked by policy.

## 9. Live Activity and widget (phone only, no CarPlay needed)

- [ ] Start a session. Lock screen shows a Live Activity with coolant and voltage arcs.
- [ ] Home screen widget shows last known readings with a timestamp.
- [ ] Free Apple account: widget and Live Activity may be missing (see `INSTALL.md`).

## 10. CarPlay Dashboard (Phase A, no entitlement)

- [ ] Connect the phone to CarPlay. On the CarPlay Dashboard, check the Live Activity appears as a small mini-gauge card.
- [ ] Refresh is at most once every 10 s; it is not real-time. Expect a delay.
- [ ] If it never appears, check the Live Activity is enabled in iOS Settings for PATROL HUD.

## 11. Shortcuts automation: start when CarPlay connects

- [ ] Shortcuts app > Automation > + > CarPlay > "Connects" (choose your car). Run Immediately: On.
- [ ] Add action: "Start Patrol Session" (App Intent from this app).
- [ ] Test by connecting CarPlay. The session should start without opening the app.
- [ ] Add a second automation for "Disconnects" with "Stop Patrol Session" if you want it to end automatically.

## 12. Background behaviour

- [ ] Lock the phone while connected. Bluetooth background mode should keep the link. Expect gaps; the app is not guaranteed to poll while locked.
- [ ] After a Bluetooth drop, the app reconnects with backoff. Confirm it reconnects without you tapping.

## 13. Finish

- [ ] Stop the session. Trip is saved in Trips with CSV export available.
- [ ] Ignition off. Adapter may stay powered on some cars; unplug if you are unsure.
- [ ] Write down anything unexpected: protocol, PIDs, values, errors. These feed `queue.md`.
