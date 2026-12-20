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

## 17. Dashboard fixes (client feedback)
Source: Appetize run, iPhone portrait, demo. Supersedes sec. 5 where they conflict. Tokens unchanged (near-black bg, single cyan accent, amber warn, red crit only). Files: `App/UI/Dashboard/DashboardView.swift`, `SideGauge.swift`, `SecondaryStrip.swift`, `App/UI/Layout/GaugeLayoutEditor.swift`.

### 17.0 Root causes (from code)
- `portraitBody` is a fixed VStack with no ScrollView; RPM has `layoutPriority(1)`, so the flank and strip rows get the leftover height. The 1:1 arc inside each tile shrinks to a sliver, which is why COOLANT and VOLTS show only icon and label.
- The floating TabView bar overlays the bottom of the content; nothing reserves space for it.
- `.strip` style draws no unit, and `HUDLabel` (12 pt, `minimumScaleFactor 0.7`) is the only name. It is pushed out or clipped when the tile is squeezed.

### 17.1 Size classes (use GeometryReader width/height, not device names)
| Class | Rule | Examples |
|---|---|---|
| Portrait compact | width < 400 | SE, 16e, mini |
| Portrait regular | width >= 400 | Pro, Pro Max |
| Landscape | width > height | all |
Dynamic Type: HUD values use fixed sizes below (HUD is capped, sec. 15). Names and units use `.dynamicTypeSize(...DynamicTypeSize.accessibility1)`. At accessibility sizes, tiles drop one grid column (3 -> 2 -> 1).

### 17.2 Scrolling and bottom clearance (issue 1)
- Portrait: replace the root VStack with `ScrollView(.vertical) { VStack(spacing: 12) {...} }`. Use `.scrollBounceBehavior(.basedOnSize)` and `.scrollIndicators(.hidden)`.
- Bottom clearance: `.contentMargins(.bottom, 16, for: .scrollContent)` on the ScrollView. The system TabView already provides a bottom safe area for its bar; do NOT add `.ignoresSafeArea(.bottom)` to the content. Only the background colour `palette.bg` ignores safe areas. If the bar is a custom floating overlay, add `.safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }` (bar height 56 + 16 gap). Acceptance: the last row's label baseline sits at least 16 pt above the top of the tab bar when scrolled to the end, on every device.
- Hero RPM: no `layoutPriority`. Size it as `side = min(width - 32, height * 0.46)` (portrait), square via `.aspectRatio(1, .fit)`. Min 260 pt, max 420 pt. The page may scroll, so the hero never starves other content.
- Status row (title/chip + Start/Stop + Edit) stays pinned above the scroll area (not inside it), height 44.
- Landscape: also a vertical ScrollView, with the same bottom margin. The hero is `height * 0.80` (min 220), fixed. Left/right columns are not scrollable independently. Use one scroll container. Tab bar clearance per the system.
- Pull-to-refresh is not used. Pull-bounce only when content overflows.

### 17.3 Secondary tile (issues 1, 4)
Replace the `.strip` look with a tile that always shows name, value and unit.
- Card: `hudCard(padding: 10)`, min height 112 pt (compact) / 128 pt (regular), width flexible, radius 16, hairline border.
- Stack (top to bottom):
  1. Mini arc (240 deg, stroke 4 pt, +2 high contrast), square, side = 52 (compact) / 60 (regular). Value is NOT inside the arc, so the arc never squeezes text.
  2. Value: `HUDTheme.numeral` 24 pt (compact) / 28 pt (regular), `lineLimit(1)`, `minimumScaleFactor(0.7)`, floor 17 pt. Colour: textPrimary, warn amber, crit red; stale grey with "--".
  3. Unit directly after the value on the same baseline (HStack, baseline aligned), 13 pt semibold, textSecondary ("%", "°C", "g/s", "°", "%"). Unitless metrics show nothing, never an empty gap.
  4. Name: `HUDLabel` caps, 12 pt semibold min (never below 11 after scaling), tracking 1.2 -> 0.6 allowed, `lineLimit(2)` (was 1), `minimumScaleFactor(0.8)`. Use short names: LOAD, THROTTLE, INTAKE, MAF, TIMING, FUEL TRIM S. Full name remains the accessibility label.
- The tile height is fixed by the content, never by the available space. Never use `.aspectRatio(1)` on the whole tile.
- Grid: `LazyVGrid(.adaptive(minimum: 104, maximum: 180), spacing: 12)`. Compact portrait gives 3 columns (about 104 pt each at 375 pt width). Regular gives 3. Landscape right column gives 2. Accessibility Dynamic Type gives 2, then 1.
- Warning or critical: border switches to 1.5 pt warn/crit, plus the sec. 15 icon (triangle / octagon, 12 pt) top-right in the tile. State is never colour only.
- States: fresh | stale ("--" in stale grey + 11 pt caption "12s") | unsupported (see 17.5) | no data "--" (value font stays the same size to avoid layout jump).

### 17.4 Coolant and Volts compact cards (issue 2)
Rename `.mini` to a card with a guaranteed minimum size, so it can no longer collapse.
- Portrait (compact and regular): an HStack of two equal cards directly under the RPM arc, 12 pt gap, each min height 132 pt, `hudCard(padding: 12)`. Both are at least as large as secondary tiles.
- Card layout:
  - Row 1: name caps 12 pt left ("COOLANT", "VOLTS"), warning icon right if warn/crit.
  - Row 2: value `numeral` 40 pt (compact) / 44 pt (regular), `minimumScaleFactor(0.6)`, floor 24 pt, then unit 17 pt semibold secondary on the baseline. Examples: "92 °C", "14.1 V". No data: "-- °C", "-- V", with the stale colour. Do not drop the unit when "--".
  - Row 3: mini arc as a horizontal 240-deg arc is not required here. Use the sec. 4 mini arc (stroke 6) at 56 pt height to the right of the value, or a 6 pt linear segmented bar (24 segments) under the value on width < 360. Pick the arc where width allows (card inner width >= 150), else the bar.
  - Caption row 11 pt: "Not supported" / "Last 12s ago" / blank (reserve the line height to avoid jumps).
- Colours: normal = textPrimary value + accent arc. Warn = value and lit segments amber `#FFB000`. Crit = value and segments red `#FF2D3C` + slow 1 Hz pulse (static with Reduce Motion). Thresholds come from the existing `settings.alerts.rules`.
- Landscape: the flank cards stay left and right of the RPM arc as 22% columns, so the left column holds the coolant card and the right column holds the voltage card. The secondary tiles move below the arc in the same scroll view (3 columns), or to a 2-column stack on the right when width >= 800. Each flank card has the same min size (min width 150, min height 132) and the same content. The arc is never smaller than 220 pt, and if width < 640 the flank cards go below the arc (portrait rule).
- Tap opens the existing detail sheet. Everything else (value, unit, arc) is visible without opening it.

### 17.5 Gauge picker (issue 3)
Entry points
- Header: add an Edit icon button in `statusRow`, left of Start/Stop: SF Symbol `slider.horizontal.3`, 44x44 hit area, tint textSecondary (accent when the sheet is open). Accessibility label "Customise gauges", hint "Choose which gauges appear on the dashboard".
- Long-press on any gauge or the background (existing 0.6 s) opens the same sheet. Add haptic `.impact(.light)`.
- Settings > Layout opens the same view.

Sheet (extend `GaugeLayoutEditor`, presented `.sheet` with `.presentationDetents([.medium, .large])`, drag indicator visible, title "Gauges", Done at the top right)
- Top: live preview strip, a 2-flank + N-tile mini preview at 50% scale (existing sec. 6 intent), updates instantly.
- Section "On dashboard" (re-orderable List, edit mode active): rows in display order, drag handle left, name, unit caption, trailing Toggle. Rows 1-2 are labelled "Left card" and "Right card" (coolant/voltage by default, any metric may be assigned via a picker as today); rows 3+ are secondary tiles. Max 6 secondary tiles, and when full, the toggle of the remaining "Available" rows is disabled with the footer "Remove a gauge to add another (6 max)".
- Section "Available": all other supported metrics, each with a Toggle. Section "Custom PIDs": the user's enabled custom PIDs (same row, name from the definition, unit from the formula).
- Section "Not supported by this vehicle": rows disabled (stale grey text, toggle off and `.disabled(true)`), caption "Not supported by this vehicle", 44 pt row height. Shown only after PID discovery; before it, or when the set is empty, show everything as enabled and a footer "Vehicle capabilities load after connecting".
- Support source: `model.diagnostics.supported` (supported-PID bitmaps). In demo mode, the sim's supported set via the same property. Row `isSupported` logic already exists, so reuse it. Custom PIDs are always selectable.
- Empty "On dashboard" state: text "No secondary gauges. Turn some on below." Reset to default stays at the bottom with a confirm.
- Persist: write to `model.settings.layout` on every change (already persisted by SettingsStore). The dashboard reads `settings.layout`, so it updates live behind the sheet. No Save button. Done only dismisses.
- VoiceOver: each row = "Coolant temperature, on, switch" with custom actions "Move up" / "Move down". Disabled rows read "Not supported by this vehicle, dimmed".

### 17.6 Min sizes and labels checklist (issue 4)
| Element | Min size | Notes |
|---|---|---|
| Card value (coolant/volts) | 24 pt floor, 40/44 nominal | monospaced digits |
| Tile value | 17 pt floor, 24/28 nominal | monospaced digits |
| Unit | 13 pt (tile), 17 pt (card) | always visible if the metric has a unit |
| Name caps | 12 pt, floor 11 | 2 lines allowed |
| Captions | 11 pt | stale/unsupported |
| Touch target | 44x44 | every button |
Contrast: textPrimary on surface at least 7:1, secondary text at least 4.5:1, stale grey is only used for "--" and captions (accompanied by text).
Accessibility labels: gauge element = name ("Coolant temperature"), value "92 degrees Celsius, warning" / "No data" / "Not supported by this vehicle", hint "Opens details". Edit button as above. Scroll view: `.accessibilityLabel("Dashboard gauges")`.

### 17.7 Acceptance (QA)
1. iPhone SE class (375x667), Pro Max (430x932), portrait and landscape, with the tab bar visible: scroll to the end, every tile shows name, value, unit, and nothing is under the tab bar.
2. Coolant and volts show a number plus unit and arc at all sizes, "--" when no data, amber at warn, red at crit.
3. Picker lists only supported metrics as enabled. Unsupported ones show the disabled caption. The toggle/reorder updates the dashboard live and survives relaunch.
4. Dynamic Type at the largest accessibility size: no truncation of names to fewer than 6 characters, no overlapping, tiles go to 1-2 columns.
5. Reduce Motion, Night and High Contrast keep all of the above legible.
