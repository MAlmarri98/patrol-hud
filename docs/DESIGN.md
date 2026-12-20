# PATROL HUD - UI/UX Design Spec

Platform: SwiftUI, iOS 26+. Style: cockpit HUD. Near-black, ONE cyan accent, amber = warning, red = critical ONLY. Thin segmented arcs, fine ticks, restrained glow, large monospaced digits.

## 1. Color tokens (Asset catalog, names as given)
| Token | Hex | Use |
|---|---|---|
| bg | #05080A | app background (true near-black) |
| surface | #0C1216 | cards, sheets |
| surfaceHi | #141C22 | pressed/selected rows |
| hairline | #1F2A31 | dividers, inactive ticks |
| segOff | #16222A | unlit arc segments |
| accent (cyan) | #00E5FF | lit segments, active controls, speed digits |
| accentDim | #0A7C8C | secondary cyan, peak marker trail |
| textPrimary | #E8F7FA | values (contrast on bg > 15:1) |
| textSecondary | #8FA7AE | labels, units (>= 7:1) |
| warn | #FFB000 | warning state only |
| crit | #FF2D3C | critical state and redline zone only |
| stale | #5B6A70 | stale/missing dim (value shows "--") |
- Glow: shadow(color: accent @ 0.45, radius 6) on lit segments only. Remove glow in Reduce Transparency/Increase Contrast and in Night mode.
- State recolor: normal = cyan; warning = warn arc + digits; critical = crit arc + digits + 1 Hz pulse (static outline with Reduce Motion). Never use amber/red decoratively. The redline zone uses crit segments (dim #5A141A when unlit, full crit when RPM is within).
- Never rely on color alone: add icon (triangle / octagon) + text label on alerts.

## 2. Typography
Numerals: SF Mono (.monospaced design), weight .medium, `.monospacedDigit()`, fixed-width so digits do not jitter. Labels: SF Pro, caps, tracking +1.2.
| Role | Size / weight | Dynamic Type |
|---|---|---|
| Speed (hero) | 88 pt (portrait) / 104 pt (landscape), mono medium | fixed (HUD), scales with ScaledMetric up to xxLarge max |
| Speed unit | 17 pt caps, textSecondary | fixed |
| RPM numeric (below arc) | 28 pt mono | fixed |
| Mini gauge value | 34 pt mono | ScaledMetric, cap at .accessibility1 |
| Strip gauge value | 24 pt mono (min 20 on any size class) | ScaledMetric, capped |
| Label | 12 pt semibold caps (min 12) | scales to xxxLarge in lists/settings; fixed on HUD |
| Body (settings, lists) | .body | full Dynamic Type incl. accessibility sizes |
| Console | 13 pt mono | scales |
- HUD gauges use fixed-ish sizes (arc geometry cannot reflow); all non-HUD screens fully support Dynamic Type.

## 3. Spacing and shape
- Grid 4 pt. Screen margin 16 (portrait) / 24 + safe area (landscape). Gap between gauges 12. Card radius 16, continuous. Min touch target 44x44.
- Stroke widths: main arc 10 pt segments; mini arc 6 pt; strip arc 4 pt; ticks minor 1 pt, major 2 pt; peak marker 3 pt x 16 pt.
- Segment gap: 1.5 deg angular gap between segments, butt caps.

## 4. Gauge component specs (`ArcGauge`)
| Gauge | Sweep | Segments | Ticks | Notes |
|---|---|---|---|---|
| RPM main | 270 deg, start 135 deg (bottom-left) to 45 deg (bottom-right), clockwise | 54 (5 deg each, incl. gap) | major every 1000 rpm w/ numerals (0-8 or range from engine profile), minor every 250 | redline zone last 12% of scale in crit; scale max per engine setting |
| Coolant mini | 240 deg, start 150 deg | 32 | majors at 4 points | range 40-130 C; warn/crit bands from thresholds as tick-colored segments |
| Voltage mini | 240 deg | 32 | majors 10/12/14/16 | range 9-16 V |
| Strip gauge | 240 deg | 24 | 5 | load, IAT, throttle, MAF, timing, trims |
- Fuel trims: bipolar arc, zero at top center, fills left/right; range -25..+25 %. Timing: bipolar -10..+50 degrees (zero offset marked).
- Lit segment count = round(value fraction x segments); partial last segment uses opacity fraction for smoothness.
- Rendering: single SwiftUI `Canvas` per gauge inside `TimelineView(.animation)`; one drawingGroup per screen; no per-segment views. Target 60 fps (ProMotion 120 ok via `.animation` schedule).

## 5. Main screen
### Portrait (VStack)
1. Status bar row (height 32): connection chip (dot + "OBD LINK" / "DEMO" / "OFFLINE"), alert badge, gear icon -> Settings. Top.
2. RPM hero (square, width = screen - 32): arc; inside: speed 88 pt, "km/h" under; RPM numeric 28 pt below arc center-bottom gap; peak marker on arc.
3. Flank row: coolant mini (left) + voltage mini (right), each ~ 44% width, under hero (hero arc opening at bottom hosts them overlapping slightly if height < 700 pt).
4. Secondary strip: 2 rows x 3 grid of strip gauges (load, IAT, throttle / MAF, timing, trims S/L as one card with two bars if needed). Fills remaining height.
5. Tab/bottom bar: Dash, Trips, Faults, Adapter, Settings (system TabView; auto-hides? no, keep visible).
### Landscape (HStack, 3 columns)
- Left (22%): coolant mini above voltage mini.
- Center (56%): RPM hero, speed 104 pt inside.
- Right (22%): 2x3 strip gauges stacked as 3 rows x 2 cols compact (value 22 pt).
- Tab bar becomes a slim left/top edge menu button; HUD uses full screen, status chip top-center. Respect safe areas, minimum 24 pt inset from notch/Dynamic Island.
### Behaviors
- Startup sweep: on launch (and on connect), RPM needle/lit segments sweep 0 -> max over 0.9 s ease-out, hold 0.1 s, return to 0 over 0.7 s; coolant/voltage sweep staggered 0.15 s; ticks fade in 0.3 s. Reduce Motion: 0.3 s cross-fade of gauge frames, no sweep. Plays once per launch.
- Interpolation: gauge display value = critically damped spring toward latest real sample (response ~0.25 s RPM, 0.6 s others), no extrapolation beyond last sample. If sample age > staleness limit (RPM/speed 2 s; temp/volt 10 s; others 15 s), freeze, recolor to stale, show "--" and hide lit segments (arc shows segOff only). Never show a default or last value as live. Optional small "age" caption "12s" under stale gauge.
- Peak hold: thin cyan marker (accentDim -> accent) at max RPM; holds 5 s then decays down at 400 rpm/s to live value; reset by long-press on RPM arc or on trip start. Reduce Motion: marker jumps, no decay animation (resets after 5 s).
- Screen awake: `isIdleTimerDisabled = true` while Dash visible and connected/demo; restored otherwise.
- Sun readability: min value contrast 15:1, no thin text under 12 pt, segment lit/unlit luminance contrast >= 4:1, "High Contrast HUD" setting boosts segOff to #22333D and removes glow, bumps arc stroke +2.
- Night dimming: Settings: Off / Auto (follows system Dark + ambient low light via `UIScreen.brightness` threshold < 0.25) / Always. Night mode: multiply accent to #00B8CC, text to #B8CCD1, remove glow, bg #000000, warn/crit unchanged (safety). Optional in-app brightness slider 20-100%, applies black overlay at 0-80%.
- Alert state: banner (full width, 48 pt, warn or crit background at 18% fill + 2 pt border + icon + text, e.g. "COOLANT 108 C - WARNING") slides from top; haptic + sound per settings; tap to acknowledge/mute 60 s.
- Tapping a gauge opens detail sheet (live value, min/max this trip, mini chart). Long-press enters Layout editor.

## 6. Customisable layout screen
- Entry: Dash long-press or Settings > Layout. Title "Layout", Done button.
- Sections: "Hero" (fixed RPM + speed, option: swap to speed-hero), "Flanks" (2 slots, any gauge), "Strip" (up to 6 slots).
- Gallery list of available gauges (only PIDs the car supports shown enabled; unsupported are greyed with "Not supported by this vehicle"). Custom PIDs appear here too.
- Interaction: List with `.onMove` drag handles (always visible in edit mode), swipe/+ to add, toggle per gauge. Live preview at top (50% scale). Reset to default button with confirm.
- VoiceOver: Move Up/Down custom actions on rows.

## 7. Trips screen
- List: card per trip (date, duration, distance, max coolant, avg speed), swipe delete. Header: totals.
- Detail: Swift Charts stack: speed (cyan line), RPM (cyan area 30% fill), coolant (cyan line + warn/crit `RuleMark` dashed in amber/red), voltage. Shared x-axis time; `chartScrollableAxes` + chart selection (RuleMark + value callout). Gaps in data = line breaks (never interpolate across missing; use `defined:`).
- Chart style: no gridlines except hairline horizontal; axis labels 12 pt textSecondary. Alt text via `accessibilityChartDescriptor`.
- Export: toolbar share button -> CSV via `ShareLink`/fileExporter. CSV columns: timestamp_iso, rpm, speed_kmh, coolant_c, voltage_v, load_pct, iat_c, throttle_pct, maf_gs, timing_deg, stft_pct, ltft_pct (blank cell = missing). Empty state: icon + "No trips yet. Start driving or run Demo."

## 8. Fault codes screen
- Header: "Stored (03)", "Pending (07)" segmented control. Rows: code (mono 20 pt, e.g. P0301), description if known (else "Description not available"), status chip.
- Actions: Read (pull to refresh + button), Clear Codes (destructive-styled, bottom, disabled unless connected).
- Clear flow: (1) precheck: if RPM > 0 / engine running detected -> inline message "Turn the engine off (ignition on) to clear codes." button disabled. (2) Confirm dialog (`confirmationDialog`/alert): title "Clear fault codes?", message "This erases stored codes and freeze-frame data. Readiness monitors reset. This cannot be undone.", buttons: "Clear Codes" (destructive), "Cancel". Optional checkbox-style toggle "Engine is off" required. (3) Result toast.
- Empty: green-free state: cyan check + "No codes stored". Error: amber banner "Could not read codes".

## 9. Adapter diagnostics
- Sections (List, grouped):
  1. Connection: status, adapter name, RSSI, "Scan" button -> scan list sheet (name, RSSI bars, "Remembered" badge, tap to connect, swipe forget).
  2. Protocol: active protocol, ATDPN result (mono), init log (expandable).
  3. Performance: true sample rate (Hz, big mono 34 pt, updated every 1 s) + per-PID rate table (PID, Hz, last age ms, error count), timeouts, reconnect count.
  4. Supported PIDs: bitmap grid chips 01-20, 21-40, 41-60 (lit = supported).
  5. Raw console (push): scrolling log mono 13 pt; TX in cyan, RX in textPrimary, errors in amber; input field + Send; Clear, Copy, Share. Banner "Read-only: write/actuator commands blocked" (commands outside modes 01/02/03/07/09 and AT are rejected with message).
  6. Custom PIDs (push): list + editor form: name, mode+PID hex, header optional, formula (A,B,C,D expression), unit, min, max, decimals, poll interval; "Test" button shows raw + decoded; Save. Footer: "Nissan-specific values are not standard PIDs. Enter only values from a source you trust."

## 10. Settings
- Alerts (section footer: "Defaults are generic, not Nissan specifications. Adjust for your vehicle."): Coolant warn 105 C, critical 112 C; Voltage low 13.0 V (engine running), high 15.0 V; consecutive samples required (default 3, stepper 2-10); sound toggle + picker; notifications toggle. Steppers + numeric entry. "Reset to generic defaults".
- Units: speed km/h|mph, temp C|F, MAF g/s, pressure.
- Display: Night dimming mode, brightness slider, High Contrast HUD, RPM max scale / redline start (default per engine profile), keep awake toggle, Reduce Motion note ("Follows system setting").
- Vehicle: engine profile.
- Data: delete trips, export all.
- About: version, read-only statement.

## 11. Demo mode picker
- Accessible from Adapter tab or launch empty state: "Demo Mode" toggle + scenario list (radio rows with icon + 1 line description): Cold start, Idle, Driving, Overheating, Low voltage, Disconnection. "Loop" toggle, playback speed 1x/2x. Dash shows persistent "DEMO" chip (cyan outline) so simulated data is never mistaken for real.

## 12. Live Activity (ActivityKit)
Content state: coolantC?, voltageV?, engineStatus (Off/Idle/Running/Offline), alertLevel (none/warn/crit), updatedAt. Missing values display "--".
### `.small` supplemental family (CarPlay Dashboard)
- Tiny canvas (~ 2:1 landscape, treat as 160x72 pt budget; verify at runtime, design flexible). bg black (#05080A), no glow.
- Layout HStack: left coolant mini arc (28 pt diameter, 4 pt stroke, 16 segments, 240 deg) with value 17 pt mono center-below; right voltage mini arc same; center-top status text 11 pt min: "RUN"/"IDLE"/"OFF" and alert glyph (triangle amber / octagon red, hidden when none). Arc color follows threshold state. Min text 11 pt, high contrast.
- Updates: only on meaningful change (state change, alert change, or value change >= 2 C / 0.2 V); no animation beyond system.
### Lock screen / banner
- 160 pt height max. Row 1: "PATROL HUD" label + engine status chip + alert. Row 2: coolant and voltage mini arcs (44 pt) with 28 pt mono values; trailing small timestamp "Updated 12:41". Alert state tints the border (amber/red) and shows text.
### Dynamic Island
- Compact leading: coolant arc glyph (16 pt) + value 13 pt; trailing: voltage value ("13.8V"). Minimal: single ring arc colored by worst state.
- Expanded: leading coolant arc+value, trailing voltage arc+value, center top status, bottom alert line or "All normal" / "Last update HH:MM".

## 13. systemSmall widget
- 158x158 pt-class. Black bg, content padding 12. Title "PATROL" 11 pt caps top-left, engine status dot top-right. Two rows: COOLANT value 28 pt mono + unit; VOLTAGE 28 pt mono. Optional third small row RPM idle/off. Footer: "As of 12:41" 11 pt textSecondary (relative `Text(date, style: .relative)` avoided; absolute time to avoid implying live). Values older than 10 min dim to stale color with "Stale" tag; none known -> "--" and "Open app to connect". Tap deep-links to Dash. Warn/crit tint on the value only. Accent: widgetAccentable for the label in tinted mode.

## 14. CarPlay Phase B (behind build flag)
- IMPORTANT: Max image size and template limits must be confirmed against Apple's current CarPlay Developer Guide / `CPListItem.maximumImageSize` and `CPGridButton` limits at build time. Do not hardcode; query `CPListItem.maximumImageSize` (and the grid button image requirement in the guide) and render gauge images to the returned size at screen scale. This spec could not be verified offline (no web access); treat any sizes as unknown.
- Style: images rendered with `UIGraphicsImageRenderer`, transparent or #05080A background, cyan arc with thin segmented stroke, supply light and dark `UIImage.asset` variants (CarPlay switches appearance); minimum legibility: value text >= 40% of image height, strokes scaled with image.
- `CPTabBarTemplate` tabs: (1) "Engine" (CPGridTemplate), (2) "Status" (CPListTemplate), (3) "Faults" (CPListTemplate).
- Engine grid (max button count per guide, plan 4): Coolant (arc image + value), Voltage (arc), RPM band (image with three-segment band, label "Idle / Cruise / High" - no live numeric), Speed optional omitted (driver has dashboard).
- Status list: rows "Connection" (OBD linked/offline), "Coolant", "Battery", "Last updated HH:MM:SS", "Alert" row with amber/red image.
- Faults list: codes count + top few codes, read-only (no clear in CarPlay).
- Refresh: template updates are strictly at most once every 10 s (`RefreshGate`). Every update is gated, including alert state changes; there is no bypass. No animations, no real-time tach, no custom canvas. Missing values "--" with stale-colored image. Text short (<= 2 lines).
- RPM band thresholds (configurable): Idle < 1100, Cruise 1100-3000, High > 3000 (generic defaults).

## 15. Accessibility
- VoiceOver: each gauge is one accessibility element: label "Coolant temperature", value "92 degrees Celsius, normal" or "No data" for "--"; alert state included in the value ("warning"). Hero: "Engine speed 2,300 rpm, speed 80 kilometres per hour". Use `.accessibilityAdjustableAction` not needed. Announce alerts with `AccessibilityNotification.Announcement` (debounced). Peak marker: "Peak 4,200 rpm". Custom actions on layout rows.
- Throttle VoiceOver updates (value changes announced no more than every 5 s; use `.updatesFrequently` trait).
- Dynamic Type: full on non-HUD screens; HUD with capped scaling.
- Reduce Motion: no sweep, no pulse, no decaying peak, springs replaced by direct set with 0.15 s linear. Reduce Transparency/Increase Contrast: no glow, stronger strokes.
- Color: state always has icon + text. Alerts also haptic. Minimum contrast 7:1 text, 4:1 graphics.
- Voice control: buttons have visible labels; tab/controls minimum 44 pt.

## 16. Key states checklist
Disconnected (all "--", chip OFFLINE, "Connect" CTA) | Connecting/init (progress text "Initialising protocol 3...") | Connected live | Stale per-PID | Unsupported PID (gauge hidden from strip, listed as unsupported in layout) | Warning | Critical | Demo | Reconnecting (amber chip with backoff countdown) | Empty trips | Permission denied (Bluetooth/Notifications explainer screen with Settings button).
