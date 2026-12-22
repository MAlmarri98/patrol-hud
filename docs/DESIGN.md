# PATROL HUD - UI/UX Design Spec: "Ridge"

SwiftUI, iPhone, iOS 26+. Dark only. This replaces the earlier thin-segmented-arc, monospaced, glowing look.

## 1. Direction
An expedition instrument built from the app's own icon: a graphite dial, one **solid arc that gets thicker as revs rise**, an off-white needle riding the rim, and a **faceted mountain ridge as the dial's horizon**.
- Futuristic comes from precision and light on material, not from glow. No neon halos, purple, grid floors, hexagons or scan lines.
- What the client sees first: tapered solid arc, ridge, wide numerals, cards lit from above.
- Colour has fixed meaning: **cyan** = live measurement; **sand** = reference or memory (peak, target, average, past best, "approx."); **amber** = warning; **red** = over limit, redline or critical only.
- Colour is never the only signal: always add an icon, word, shape or position.
- System fonts, SF Symbols and drawn shapes only.

## 2. Do not regress (visuals only; no logic, data or navigation changes)
1. Hero fully visible and perfectly sharp at the top of the dashboard: scale 1, opacity 1, no blur, overscroll ignored.
2. Compact header is fully shown or fully hidden, at one fixed position. Never half-shown.
3. No value flicker. Stale or missing shows `--`; layout does not move.
4. Speed-limit sign: dashed ring when approximate. Speed digits red when over the limit.
5. OpenStreetMap attribution stays in both current places in Settings.
6. "Closed road or track only." stays on the acceleration test.
7. Overheat/critical banner on dashboard AND test screens.
8. Existing gestures and accessibility labels (tap = detail, 0.6 s hold on hero = reset peak, tap banner = mute).
9. Diagnostics "Read-only" banner; settings footer about generic defaults.
10. CarPlay (`App/CarPlay/**`) untouched: own palette, updates at most every 10 s with no bypass.

## 3. Palette
| Token | Standard | Night | High contrast (sunlight) | Use |
|---|---|---|---|---|
| bg | 070B0E | 000000 | 000000 | screen |
| surface | 10181D | 0A0F12 | 000000 | rows, header |
| surfaceTop / surfaceBottom | 131B20 / 0D1418 | 0A0F12 both | 000000 both | card gradient |
| surfaceHi | 1A252B | 131A1E | 101416 | pressed, tag fill |
| hairline | 2A383F | 1D272C | 5C7078 | borders, rules |
| edgeLight | FFFFFF @ 0.14 | FFFFFF @ 0.06 | = hairline | top of card border |
| dialCentre / dialEdge | 162229 / 0A1013 | 0A0F12 / 000000 | 000000 both | hero face |
| segOff (track) | 1D2A31 | 151E23 | 33454E | unlit arc |
| redlineOff | 5A1A20 | 40141A | 7A2028 | unlit redline zone |
| accent | 1FD6EA | 17A3B2 | 4DEBFF | live value, tint |
| accentHi | 8CF2FB | 3FBFCC | A8F6FF | arc tip |
| accentDim | 0B6F80 | 0A4F5B | 1591A3 | arc start |
| reference (sand) | DCC9A3 | A89A7D | F2E2BF | peak, target, average |
| needle | F6F1E7 | C9C5BC | FFFFFF | needle, tip ticks |
| ridgeHi / ridgeMid / ridgeLo | 2E7F8C / 17505B / 0C2A32 | 17444C / 0E2E34 / 08191D | none (outline only, hairline) | ridge |
| textPrimary | F1F5F4 | B9C6C7 | FFFFFF | text, digits |
| textSecondary | A3B1B6 | 86959A | D5DEE1 | labels, units |
| stale | 74848B | 5F6E74 | A3B1B6 | `--`, large only |
| warn | FFB020 | FFB020 | FFC24D | warning |
| crit | FF3B47 | FF3B47 | FF5560 | critical digits/graphics |
| critFill | B00F1E | B00F1E | B00F1E | banner fill, white text |
| onAccent / onWarn | 04181C / 1A1200 | same | same | text on accent / warn |

- Targets: text 7:1, graphics 4:1 against their surface. Values above are estimated by hand; check with a contrast tool once built. Unlit track is decorative.
- Never white text on accent (about 1.8:1): use `onAccent`.
- `crit` is for large digits (24 pt+) and graphics; small critical text uses textPrimary beside a crit icon.
- High contrast: flat fills, no wake, `strokeBoost` 2. If both night and high contrast are on, high contrast wins on borders and text.
- Existing night trigger and dim overlay stay.

## 4. Type
| Role | Font | Size | Scaling |
|---|---|---|---|
| Hero speed | SF semibold, `.width(.expanded)`, `.monospacedDigit()` | 0.24 x side, max 88 (104 landscape) | geometry; min scale 0.7 |
| Test speed | same | 96 | geometry; min scale 0.6 |
| Detail value | same | 80 | min scale 0.6 |
| Card value | same | 34, floor 24 | min scale |
| Tile value | same | 26, floor 17 | min scale |
| Unit | SF medium | 17, floor 13 | Dynamic Type to accessibility1 |
| Label | SF semibold | 12, floor 11 | Dynamic Type, 2 lines |
| Body, rows | `.body`, `.subheadline` | system | full Dynamic Type |
| Code, console, PIDs | SF Mono | system | full Dynamic Type |

- `.rounded` only on the speed-limit sign. Mono only for codes and console, not values.
- Sentence case labels. No tracking and no forced uppercase: tracking breaks joined Arabic letters.
- Long or localised text (road names, vehicle names, DTC text): natural alignment, 2 lines, then shrink to 0.8, then truncate at the tail with the full text in the accessibility label. Never fixed height without a reserved second line. No road name is shown today; this rule applies if one is added.
- Grid columns 3 -> 2 (accessibility1) -> 1 (accessibility3). At accessibility sizes label/value rows stack vertically.

## 5. Spacing, shape, surface
- Grid 4. Portrait margin 16, landscape 24, card gap 12, card padding 14, section gap 24, touch target 44+.
- Radii: card/tile 20, inner element 12, tag/capsule full. All continuous.
- **Card**: vertical gradient surfaceTop -> surfaceBottom, 1 pt border gradient edgeLight (top) -> hairline (bottom). No shadow.
- Severity on card: 2 pt border in warn/crit plus icon beside the label. No tinted fill behind digits.
- **Glass** (native `.glassEffect`/`.glass`) only for: tab bar, toolbars, status capsule, customise button, Refuel, Stop. **Never behind numbers read at a glance.** Reduce Transparency or high contrast: opaque surfaceHi with hairline.
- Primary action (Start, Save): solid accent, onAccent text, capsule, 50 pt high.

## 6. Hero gauge (signature)
270 degrees from 135 (bottom left) clockwise. R = outer arc radius = side/2 - 6.

**Two layers, for performance**
- *Static Canvas*: face, bezel, track, redline zone, ticks, numerals, ridge. Redraw only on size, palette, profile or connection change. It must not read the animation clock.
- *Dynamic Canvas*: lit arc, wake, needle, peak marker. The only part inside `TimelineView(.animation)`.
- No shadow, blur or `drawLayer` filters in either. Gradients only.

**Static**
1. Face: circle, radial gradient dialCentre -> dialEdge. Bezel 1.5 pt, edgeLight at top fading to hairline.
2. Track: **tapered arc**, constant outer radius, thickness 8 pt at zero growing evenly to 18 pt at max (scale by side/360). Build as one filled path: outer arc plus inner edge sampled at 48 points. Round start cap, square end.
3. Redline zone: same taper in redlineOff, cut by a 2 pt gap every 250 rpm, so its shape marks it without colour.
4. Ticks inside the arc: major every 1000 (10 x 2 pt, textSecondary), minor every 500 (5 x 1 pt, hairline). Numerals 0-N in thousands, 13 pt semibold expanded, textSecondary; redline numerals textPrimary.
5. Ridge: box x 0.20-0.80, y 0.80-0.98 of side, clipped to the face. Normalised outline: (0,1) (0.14,0.62) (0.24,0.74) (0.40,0.22) (0.48,0.42) (0.60,0.05) (0.74,0.55) (0.83,0.44) (1,1). Each segment drops to the baseline as a facet: rising = ridgeHi -> ridgeMid, falling = ridgeLo. Live session: lit. Not live: all facets ridgeLo (the status capsule still says so in words).

**Dynamic**
1. Lit arc: same taper from zero to value. Conic gradient accentDim -> accent -> accentHi, with accentHi in the last 12 degrees. Portion past redline is crit.
2. Wake: one conic sector covering up to 40 degrees behind the needle, from 0.64R to the arc's inner edge, accent 0 -> 0.22. Off in night, high contrast, Reduce Transparency.
3. Needle: tapered blade from 0.64R to the outer edge, 7 pt base to 2.5 pt tip, `needle` fill, 1.5 pt bg outline to separate it. No hub, so it never crosses the digits.
4. Peak: sand tick across the arc, 3 pt, small triangle on the outer edge. Existing hold and decay.
5. Stale: no lit arc, needle, wake or peak.

**Centre stack** (centres as fraction of side): speed 0.42; row of km/h + limit sign 0.60, fixed height; RPM 0.73, 24 pt with "rpm" 13 pt. Digits must stay inside 0.60R. Sign size stays max(side x 0.11, 28).

**Over limit**: digits crit, plus `exclamationmark.triangle.fill` 14 pt in permanently reserved space beside km/h. Nothing moves.

**Size**: portrait min(width-32, height x 0.46) clamped 260-420; landscape height x 0.80, min 220. Below 280 drop minor ticks.

## 7. Other instruments
- **Side gauge**: 240 degree solid arc, constant 8 pt, track segOff, lit accentDim -> accent, needle-coloured 3 pt tip tick. Warn/crit zones are 2 pt bands just outside the arc. Value centred, unit under, label at bottom. No ridge (hero only). Min height 132.
- **Tile**: label top left, severity icon top right, value + unit, then a **horizontal 4 pt linear scale** along the bottom: track, accent fill, 2 x 8 pt needle-coloured tip, 2 pt notches at warn/crit thresholds. Signed values (fuel trim, timing) fill from a zero notch. Min height 112. Values without a range show no scale but reserve its space.
- **States for both**: normal; warn (amber border, digits and triangle icon); crit (red border, digits and octagon icon); stale (`--`, empty track, "No data" in accessibility value); unsupported (picker only).
- One accessibility element each: label, value + unit, severity, hint.

**Fuel economy card**: label + "approx." tag; value 34; "Trip avg" as a sand-dot stat; 120 pt chart: cyan line, sand dashed "Target" rule. Keep current domain and footnotes.
**Fuel range card**: "N km left" 34 with ≈; **level bar** 10 pt high (litres left / tank capacity) with quarter notches and E/F ends; two stats (litres left, km since refuel); Refuel glass button, 44 pt. Bar below 15%: amber plus `fuelpump.fill` and "Low". Not set up yet: empty bar and the existing prompt. Refuel sheet: native Form in list style, primary Save.

**Speed-limit sign**: white disc, red ring 0.14 of size, black heavy rounded digits. Known = solid ring; approximate = dashed ring, 0.75 opacity; none = space kept, nothing drawn. Same sign colours in all palettes.

**Banners**
- Alert: solid fill, radius 12, min 48 pt. Warning = warn fill, onWarn text; critical = critFill, white text. Icon + word + value + "Tap to mute". Wraps to more lines at large type; never clips.
- Connection: glass capsule, status dot shape + SF Symbol + text. Connected accent; connecting textSecondary with progress; failed warn + text. "DEMO" is a sand tag.

## 8. Charts
- Line 2 pt accent, monotone; area accent 0.16 -> 0; hairline horizontal grid only; axis text 11 pt textSecondary.
- References (average, target): sand, 1 pt dashed 4/4, labelled. Warn/crit thresholds: 1 pt solid, labelled in words.
- Gaps in data stay gaps. No smoothing over missing data. Min/Max shown as text beneath. High contrast: line 3 pt, no area.

## 9. Motion
| Event | Motion | Reduce Motion |
|---|---|---|
| Launch sweep | current timing: 0.9 s up, 0.1 hold, 0.7 back; ridge lights left to right during the up phase | 0.3 s fade |
| Live values | existing `GaugeDriver` / `SpeedReadoutDriver`; no added animation or digit transitions | same drivers |
| Hero collapse | scale and fade only, exact identity at top | fade |
| Compact header | 0.2 s fade, fixed position, hysteresis | instant |
| Severity change | 0.2 s colour | instant |
| Critical | border/icon pulse 1 Hz, opacity 1 -> 0.55; digits steady | static |
| Banner | 0.25 s slide + fade | fade |
| Test result lands | tile border flashes accent once, 0.4 s, success haptic if already present | none |

No idle or decorative looping animation.

**Performance gate**: display frame rate on scroll with live data; one per-frame Canvas for the hero, one per visible side gauge; paths for track, ticks and ridge cached; no `.blur`, no `.shadow` on anything that updates.

## 10. Screens
- **Dashboard**: status row (capsule left, customise right), alert banner, hero, side gauges, tiles, fuel cards. Order and layout breakpoints unchanged. Landscape: hero left, cards right.
- **Compact header**: opaque surface, bottom hairline. Speed 36 pt + km/h, sign 30, RPM 20; 6 pt tapered linear RPM bar with redline zone along the bottom. Same over-limit rule. No blur or shadow.
- **Gauge detail sheet**: label, 80 pt value, severity in words, full-width linear scale with labelled thresholds, stats card (min, max, average) from existing data only.
- **Gauge picker / layout editor**: native List in edit mode, HUD rows. Sections "On dashboard", "Available", "Custom PIDs", "Not supported by this vehicle" (stale text, not selectable). Each row: symbol in accent, name, live value if already available, native drag handle. Max 6 tiles message kept.
- **Trips list**: totals card of three stats; rows as list rows: date title, duration and distance below, fuel used and average trailing with "approx." tag. Stacks at accessibility sizes. Empty state: ridge drawing (static), one sentence.
- **Trip detail**: stat grid (2 columns, 1 at accessibility3), then one card per chart.
- **Acceleration test**: alert banner, headline status with icon, 96 pt speed, elapsed 34, 2 x 2 results. Pending `--`; done = check icon + value; past best = sand "Best" tag, only if best is already computed. Start primary, Stop glass with stop icon. "Closed road or track only." amber icon + text, always visible above the button. No ridge or wake here: timing only.
- **Faults**: summary card (count + word: "No faults", "3 faults"); rows: mono code, description 2+ lines, status tag. Destructive clear keeps its confirmation. "No faults" uses accent check, not green.
- **Settings and sub-screens**: native Form, bg behind, surface rows, accent tint, label symbols in one colour (textSecondary). Night and high-contrast toggles apply at once. Both attributions kept.
- **Diagnostics**: Read-only banner (sand icon + text), mono console on surface, status as icon + word. No decoration.
- **Launch / Live Activity / widget**: only new colours and wide numerals. Limits: Live Activity small about 160 x 72 pt, text 11+; lock screen max 160 pt high, values 28, "Updated 12:41"; compact Island coolant/voltage; update rate unchanged. Widget: COOLANT/VOLTAGE 28, "As of 12:41", stale after 10 min.

## 11. Theme API
**Owner: `Shared/HUDKit/HUDTheme.swift`** (tokens, palette, modifiers). It compiles into the app and widget, so nothing app-only goes there. Every existing name stays valid; restyle, do not rename. No hex values outside this file (sign colours and CarPlay excepted).

| Item | File | Contract |
|---|---|---|
| `HUDTheme` / `HUDPalette` new colours | HUDTheme.swift | `surfaceTop surfaceBottom edgeLight dialCentre dialEdge accentHi reference needle ridgeHi ridgeMid ridgeLo critFill onAccent onWarn` |
| `HUDPalette.wake: Bool` | same | true only in standard; `glow` stays for compatibility, always false |
| constants | same | `cardRadius` 20, `innerRadius` 12, `cardPadding` 14, `sectionGap` 24 |
| `HUDTheme.numeral(size:)` | same | now semibold expanded, tabular |
| `.hudCard(padding:severity:)` | same | section 5 card; `severity` defaults to normal so current calls compile |
| `HUDTag(_ text, kind: .reference/.warn/.crit/.neutral)` | `Shared/HUDKit/HUDComponents.swift` (new) | capsule: "approx.", "DEMO", "Best" |
| `HUDValueText(_ text, unit:, size:, severity:, isStale:)` | same | value + baseline unit, shows `--` when stale, min scale |
| `HUDStat(label:value:unit:)` | same | small label over value; stacks |
| `HUDLinearScale(fraction:zero:warnAt:critAt:height:)` | same | tiles, detail, fuel level; all fractions 0-1, nil = none |
| `HUDRidge(isLit:progress:)` | same | static shape; hero and empty states |
| `TaperedArc.path(...)` | `Shared/HUDKit/TaperedArc.swift` (new) | pure geometry, unit-testable |
| `ArcGaugeRenderer`, `ArcGaugeSpec`, `ArcGaugeState`, `ArcGaugeCanvas` | existing files | signatures kept; solid arcs, shadow filter removed |
| `HUDPrimaryButtonStyle`, `.hudGlassControl()` | `App/UI/Components/HUDControls.swift` (new) | opaque fallback built in |
| `.hudList()`, `.hudRow()` | `App/UI/Components/HUDList.swift` (new) | bg, row fill, separators |
| `.hudChart()`, `HUDReferenceRule` | `App/UI/Components/HUDChart.swift` (new) | section 8 |

Components read `@Environment(\.hudPalette)`; views never check night or contrast themselves.

**Order of work**: (1) one developer lands all of section 11 and it compiles; then in parallel (2) hero, compact header, dashboard; (3) side gauges, tiles, fuel cards, banners, detail; (4) trips, acceleration test, charts; (5) faults, settings, layout editor, diagnostics, widget check. Tracks 2-5 do not edit HUDKit; requests go to the theme owner.

## 12. Acceptance
- [ ] Side by side with the old build, the hero differs in shape, not only colour.
- [ ] Every item in section 2 checked.
- [ ] iPhone SE size and Pro Max, portrait and landscape: no clipping.
- [ ] Default, accessibility1, accessibility5 type; a 40-character Arabic string in a label.
- [ ] Standard, night, high contrast, Reduce Motion, Reduce Transparency.
- [ ] Greyscale screenshot: warning, critical, redline, over limit and approximate all still readable.
- [ ] Scroll with live data has no visible dropped frames on a real phone.

## 13. Off-road screen
**Entry**: pushed from the Trips toolbar beside "Acceleration test": `mountain.2.fill` + "Off-road", icon only if both titles do not fit. Second entry in the My page editor (14.4). Not a sixth tab: iPhone would move Settings into "More". Title "Off-road", inline. Keep the screen awake while visible; stop motion and location when it closes.

### 13.1 Layout
**Portrait** (ScrollView, margin 16, gap 12), top to bottom:
1. Alert banner (section 7), only when active. Then the status row: `HUDTag("DEMO", .reference)` in demo, and the level state in words: "Level set 12:41" or "Level not set" with `level` symbol.
2. Two tilt cards side by side, equal width: **Roll** (rear view) and **Pitch** (side view).
3. Info card, 2 x 2 `HUDStat` size 26: Heading, Altitude, GPS speed, Vehicle speed (row omitted if the car does not report it).
4. Max card: four sand `HUDStat` size 20: Left, Right, Up, Down; trailing "Reset" 44 pt.
5. Pinned bottom bar (`.hudPinnedBar()`): "Set level" `HUDPrimaryButtonStyle`. "Reset level" and "Warning angle" are in the toolbar `ellipsis.circle` menu.

**Landscape**: tilt cards left in 62% width, full available height; right column scrolls with info, max, then "Set level" at its foot (no pinned bar). Margin 24.
**Smallest iPhone (320 pt)**: cards are 138 pt wide; drawing 110 pt, value 34 with floor 24. Tilt cards stay side by side at every type size except accessibility3+, where they stack.

### 13.2 Tilt card (`TiltInstrument`)
- Top: `HUDLabel` "Roll" / "Pitch", warning icon slot right (always reserved).
- Drawing, square, side = card width - 28, max 220 (landscape: also limited by height):
  - Fixed: thin ring arc on left and right, ticks every 10 degrees to 40 (6 pt, hairline; 0 is 10 pt, textSecondary), and a dashed hairline **level line** through the centre.
  - Moving: ground line (2 pt accent, full width, facets below in ridgeMid / ridgeLo) with the vehicle standing on it, rotating together around the centre. The angle between ground and level line is the reading. True angle, never exaggerated; drawing stops at 45, digits continue.
  - High contrast: outline only, no fills. Night: palette values.
- **Vehicle**: our own simple drawing, a generic boxy 4x4. No badge, grille pattern, photo or traced artwork. Fill surfaceHi, 2 pt `needle` outline, windows bg, wheels segOff with hairline.
  - Rear (box 1.0 x 0.95): body rounded rect, narrower glasshouse on top, one rear window, two wheels below, spare wheel circle offset to one side.
  - Side, nose to the right (box 1.6 x 0.8): long roof, upright tail, short bonnet, three windows, two wheels, tail-mounted spare.
- Value: `HUDTheme.numeral(size:)` 48 (floor 24), whole degrees with a degree sign, no minus sign. Direction word beneath, 17 pt: roll "Left" / "Right" (**the lower side**), pitch "Up" / "Down" (**the nose**), "Level" when it rounds to 0. Reserve the width of two digits so nothing shifts.
- Whole-degree display holds until the value is 0.6 away from the shown digit, so it does not flicker.

### 13.3 Data rules
| Item | Shown as | Missing or doubtful |
|---|---|---|
| Roll, pitch | live | `--`, vehicle upright in `stale`, "Motion not available" |
| Before first Set level | live, relative to the phone | "Level not set. Park on flat ground and tap Set level." |
| Heading | "245° SW" + tag "GPS" while moving, else "Compass" | no source: `--`, no tag |
| Compass inaccurate | value + amber tag with triangle "Inaccurate" | footnote "Magnets and metal in the car affect the compass." |
| Altitude | whole metres + "approx." tag | `--` |
| GPS speed | km/h | `--` when invalid; never 0 for unknown |
| Location denied | the three GPS items `--` | one note with "Open Settings"; roll and pitch keep working |

Footnote always visible: "Angles are approximate and drift while braking, accelerating or cornering. Not a rollover warning."

### 13.4 Actions and states
- **Set level**: takes a short average (about 1 s, button shows "Hold still"), then "Level set", success haptic. If moving: "Stop the vehicle to set level", nothing saved. Level is stored per orientation; an orientation without one shows "Level not set". Phone moved in its mount: the user sets it again.
- **Reset level**: confirmation "Reset level? Angles will be measured from the phone again."
- **Max Reset**: immediate, with "Undo" for 5 s in the same place. Set level or Reset level also clears max.
- **Warning angle**: sheet, medium detent. Toggle "Warn at an angle", off by default; when on, two steppers, Roll and Pitch, 5-45 in steps of 5, starting at 25. Footer: "You choose this number. It is not your vehicle's safe limit."
- **Warning state** at or above the angle, cleared 2 degrees below: card border warn, triangle in the reserved slot, digits warn, word "Over 25°" under the direction, two sand notches on the ring at the set angle. One warning haptic per crossing. No sound, no red, no pulse.

## 14. Second dashboard page ("My page")
### 14.1 Paging
- With one page, the dashboard looks and behaves exactly as today: no dots, no hint. **Add page** is a row at the end of the existing Gauges sheet: `plus.rectangle.on.rectangle`, "Add a second page".
- With two pages, swipe sideways. The status row and alert banner are shared and stay pinned; only the area below them moves. Page 1 content, sizes and hero collapse are untouched, and each page keeps its own scroll position.
- **Indicator** (`DashboardPageDots`): two 6 pt dots, 8 pt apart, centred in the existing 12 pt gap under the status row, so nothing moves. Current: accent, stretched to a 16 pt capsule; other: `stale`. Not a tap target.
- **Swipe hint**: once, after adding, page 2 opens by itself. No arrows or repeated hints.
- The customise button edits the page on screen: page 1 opens the current sheet, page 2 enters edit mode.
- Non-swipe route: dots are a VoiceOver adjustable element "Dashboard page, 1 of 2"; the page 1 sheet has "Go to My page", the page 2 edit bar has "Go to main page".
- Only the visible page animates or redraws. Page 2 opens on the page last used.
- **Remove page** (edit mode menu, destructive): "Remove My page? Its N widgets will be deleted. Main page stays." Buttons "Remove page", "Cancel".

### 14.2 Empty state
`HUDRidge` 240 pt max; "Choose what to see here"; primary **"Use starter set"**; secondary "Add widget". Starter set: Speed number half, Coolant gauge half, Fuel economy graph full, Voltage bar half, Throttle bar half. Unsupported ones are left out. The result is editable like any other page.

### 14.3 Grid and widget card (`WidgetCard`)
- 2 columns, gap 12, `.hudCard(severity:)`, padding 14. Half = 1 column, Full = 2. Items keep the user's order; a half followed by a full leaves its gap. Cards in a row share the tallest height.
- Landscape under 800 pt: 3 columns; 800+: 4. Full still spans 2. At accessibility1 and above: 1 column, Full = Half.
- Tap = `GaugeDetailSheet` when the item has one. Hold 0.6 s = edit mode.

| Style | Symbol | Design | Half min height | Full min height |
|---|---|---|---|---|
| Number | `number` | label; value 34 half, 48 full; unit | 112 | 112 |
| Bar | `chart.bar.xaxis` | section 7 tile: value 26 (34 full), `HUDLinearScale` 4 pt (8 full) with notches | 112 | 112 |
| Round gauge | `gauge.with.dots.needle.67percent` | `SideGauge` card look; full: arc left, value 48 right | 160 | 160 |
| Graph | `chart.xyaxis.line` | 14.6 | 160 | 212 |

**States** (all styles, same size in every state)
- Warn / crit: section 7 rules, border + icon + digits. Values with no thresholds never colour.
- Stale or no data: `--` in `stale`, empty track, caption "Last 12 s ago" if known. Never the old number.
- **Unavailable on this vehicle**: kept in place, content at 0.5 opacity except the label and the words "Unavailable on this vehicle" with `slash.circle`. Tap offers "Change data" or "Remove". It recovers by itself with another vehicle.
- Before capabilities are known: normal `--`, not "Unavailable".
- Estimated values (fuel economy, HP, altitude) carry the sand "approx." tag.

### 14.4 Edit mode
- Values keep updating. Paging and tap-for-detail are off. Cards do not shake.
- Each card: 1 pt accent border, `minus.circle.fill` top left, drag handle `line.3.horizontal` top right, both 44 pt targets, in a 44 pt strip **above** the content, never over the digits.
- Tap a card = editor sheet (14.5) with data, style and size. Drag to reorder: lifted card at 1.03 scale with accent border, others make room in 0.2 s.
- Delete: immediate, then a bar "Coolant removed" with **Undo**, until the next change or Done. No confirmation per card.
- Pinned bottom bar: "Add widget" primary, "Done" glass. Menu: "Use starter set" (confirm if not empty), "Go to main page", "Off-road", "Remove page".
- Changes save at once; Done only leaves edit mode.
- Maximum 12 widgets: "Add widget" is disabled with "12 of 12. Remove one to add another."
- **Slow refresh note**: `HUDNote` with `clock`, sand, when the estimated time for a full round of the car's values passes 1 s: "Many widgets: values update about every 2 s." Use the real estimate, and do not show a number that is not calculated. Phone sensors do not count.

### 14.5 Add widget flow
One sheet, large detent, NavigationStack, two steps:
1. **Data** (`WidgetDataPicker`): search field, native List. Groups in order: Driving, Engine, Fuel, Air and boost, Temperatures, Electrical, Phone sensors (GPS speed, altitude, heading, roll, pitch), Custom values. Row, 44 pt+: symbol, name, live value or unit. Search matches name, short label and unit. No match: "No data named 'xyz'".
   - Unsupported items: last group "Not available on this vehicle", `stale` text, words in the row, not selectable. Before connecting nothing is marked; footer "Available data is checked after connecting".
   - Items already on the page show "On page" but may be added again in another style.
2. **Style and size** (`WidgetStyleEditor`): large live preview at true size on top; four style cards in a 2 x 2 grid, each a small **live preview of this data** with its name; the best one is preselected and tagged `HUDTag("Suggested", .reference)`. Selected = 2 pt accent border + checkmark. Then segmented Size: Half / Full, and for graphs Span: 1 / 5 / 15 min. Primary "Add" ("Save" when editing).
   - Style that cannot work is disabled with a reason: "Needs a known range".
   - No live value yet: preview shows `--`, or for graphs "Graph fills as you drive". Never invented numbers.

| Data | Suggested | Size |
|---|---|---|
| Fuel economy, instant fuel | Graph, 5 min | Full |
| RPM, coolant, oil temp, boost | Round gauge | Half |
| Throttle, load, voltage, fuel range, trims, timing, intake temp, MAF | Bar | Half |
| Speed, HP, fuel used, altitude, heading, custom without range | Number | Half |
| Roll, pitch | Number with direction word (13.2) | Half |

### 14.6 Graph widget (`GraphWidget`)
- Header: label, tag if any, span "5 min" right. Then the current value 34 (26 half) + unit, and "Avg 12.4" as a sand-dot stat on the same line; it wraps under when narrow.
- Plot 112 pt full, 64 pt half. Section 8 line and area. Time runs left to right with **now at the right edge** and a fixed span, so a new graph fills from the right. Newest point: 6 pt accent dot.
- **Average**: sand dashed 1 pt line over the visible span, labelled "Avg" (full only). Fuel economy also keeps its "Target" rule: sand, **solid**, labelled, so the two differ without colour.
- X labels full only: "-5 min", "Now". Y: 3 labels full, min and max only on half.
- **Auto scale**: visible min and max plus 10%, rounded to clean steps, with a minimum range per value (coolant 20 °C, voltage 2 V, others 10% of the full range) so noise does not look dramatic. Grow at once, shrink only after 5 s. Fuel economy starts at 0 and caps at 40.
- **Gaps stay gaps**: break the line where samples are missing, including fuel economy at standstill, when it is measured in L/h; the header then shows L/h. Average ignores gaps.
- Fewer than 2 points: "Graph fills as you drive". History is kept while the app runs, also when page 2 is not visible.
- Redraw at most 2 times a second, no animation between redraws.

## 15. Off-road and My page: components and checks
| Component | Folder | Key size |
|---|---|---|
| `OffRoadView`, `OffRoadWarningSheet` | App/UI/OffRoad | screen; medium detent |
| `TiltInstrument(axis:degrees:warnAt:isStale:)` | same | side 110-220, value 48 |
| `VehicleRearShape`, `VehicleSideShape` | same | 1.0 x 0.95; 1.6 x 0.8, original paths |
| `DashboardPageDots` | App/UI/Dashboard/Pages | 6 pt dots, 12 pt high |
| `WidgetPageView`, `WidgetGrid`, `WidgetEmptyState` | same | gap 12, margins 16 / 24 |
| `WidgetCard`, `NumberWidget`, `BarWidget`, `GaugeWidget`, `GraphWidget` | same | min heights in 14.3 |
| `WidgetEditBar`, `WidgetUndoBar` | same | buttons 50 / 44; bar 48 |
| `WidgetDataPicker`, `WidgetStyleEditor` | same | rows 44+; style cards min 112 |

Reused unchanged: `HUDLabel`, `HUDTag`, `HUDValueText`, `HUDStat`, `HUDLinearScale`, `HUDRidge`, `HUDNote`, `.hudCard`, `.hudList`, `.hudRow`, `.hudPinnedBar`, button styles, `GaugeDetailSheet`, `HUDChartPoint.segmented`. No new colour tokens.

**VoiceOver**: tilt card = one element, "Roll, 12 degrees, right side low", plus "over your 25 degree warning". Announce a warning once per crossing, not each change. Heading "245 degrees, south west, from GPS". Widget = label, value, unit, severity or "Unavailable on this vehicle"; graphs add average, minimum and maximum. In edit mode every card has actions Edit, Move earlier, Move later, Make full or half, Remove. Style card says "Suggested" and "Selected". Undo bar is announced and does not time out.
**Dynamic Type**: numerals fit their geometry; labels, notes, rows and buttons scale and wrap. Pinned bars stop at accessibility1.
**Reduce Motion**: tilt drawings still follow the real angle (it is data) but step by whole degrees; page change is a fade; reorder is instant; no lift scale.
**Motion otherwise**: tilt eases toward the latest reading, no overshoot. No new looping animation.

**Acceptance**
- [ ] With one page, screenshots of page 1 match the previous build; with two, only the dots are added.
- [ ] Vertical scroll, hero collapse and the 0.6 s hold still work with paging on.
- [ ] 320 pt wide and Pro Max, portrait and landscape, accessibility5, long Arabic labels: no clipping.
- [ ] Greyscale: tilt warning, average against target, suggested, selected and unavailable are all readable.
- [ ] On a real phone in the car: roll and pitch directions match the words in both orientations.

## 16. Sideways dashboard (landscape)
Applies to the Dashboard tab whenever width > height, on every iPhone (the old 640 pt rule goes). Replaces the landscape rules in sections 6 (size), 10 and 14.3 (columns). Upright is unchanged except for the rotate button. No new colour tokens.

### 16.1 Page 1 layout
The dial is centred at full height with a column on each side. There is **no full-width row**: controls sit in the two top corners and use the free space beside the dial's curve.

```
+-[Menu][Live]----  .-""""-.  --[page][edit][rotate][Stop]-+  corners 44
| [ side gauge 1 ] /        \ [ side gauge 2 ]             |  G
| [ tile 1       ]|  HERO D  |[ tile 2       ]             |  tile height t
| [ tile 3       ]|          |[ tile 4       ]             |
| [ tile 5       ] \        / [ tile 6       ]             |
+-----------------  '-....-'  -----------------------------+
```

Tiles fill in the user's order, alternating leading and trailing. If one column has fewer tiles, its tiles stretch to fill the same height: no empty area.

### 16.2 Sizes (pure function in core)
Inputs: safe-area size `w`, `h`; insets `leading`, `trailing`, `bottom`, each measured separately; tile count `n`. Round down to whole points.

| Name | Formula |
|---|---|
| Side margin, each side by itself | inset >= 16 ? 4 : 8 |
| Usable width `W` | w - leading margin - trailing margin |
| Usable height `H` | h - 4 - (bottom >= 16 ? 0 : 4) |
| **Hero `D`** | **min(H, W - 16 - 2 x 120)** (columns never under 120) |
| Column width `C` | (W - 16 - D) / 2, equal on both sides; gap to dial 8 |
| Corner width `K` | C + D/2 - sqrt((D/2)^2 - (D/2 - 44)^2) |
| Tile rows `r` | min(ceil(n / 2), 3); further rows scroll |
| Column space `A` | H - 44 - 6, and - 6 more if r > 0 |
| Largest useful gauge `Gmax` | (C - 16) x 0.92 + 12 |
| Side gauge height `G` | r = 3: min(A x 0.46, Gmax). r = 2: min(A x 0.55, Gmax). r = 1: min(A x 0.70, Gmax). r = 0: A |
| Tile height `t` | (A - G - 6 x (r - 1)) / r |
| If t < 50 | G = max(94, A - 50r - 6 x (r - 1)), recompute t; if still under 50, t = 50 and the tiles scroll |
| Gauge arc side `S` | min((G - 12) / 0.92, C - 16) |

The side gauge minimum is **94** (was 100), reached only on very short screens. Gaps inside a column are 6.

**Type sideways** (replaces the section 4 sizes and caps on this screen)

| Text | Size |
|---|---|
| Hero speed | 0.27 x D, no cap, must stay inside 0.60R |
| km/h; RPM value; dial numerals | 0.065 x D; 0.085 x D; 0.05 x D |
| Side gauge value; unit; label | 0.30 x S; max(0.13 x S, 13); 14 (12 when C < 160) |
| Tile value | C >= 160: min(0.60 x t, 48). C < 160: min(t - 24, 32) |
| Tile unit; label | 15; 14 (12 and 12 when C < 160) |

Check values, six tiles, default type, no message. Insets are typical; always read the real ones. 844 uses 47 / 34 / 21.

| Screen | Insets lead / trail / bottom | H | D | C | K | G | S | Tile | Speed / side / tile digits |
|---|---|---|---|---|---|---|---|---|---|
| 568 x 320 | 0 / 0 / 0 | 312 | 296 | 120 | 162 | 94 | 89 | 120 x 50 | 79 / 26 / 26 |
| 667 x 375 | 0 / 0 / 0 | 367 | 367 | 134 | 198 | 120 | 117 | 134 x 59 | 99 / 35 / 32 |
| 812 x 375 | 50 / 50 / 21 | 350 | 350 | 169 | 228 | 132 | 130 | 169 x 50 | 94 / 39 / 30 |
| **844 x 390** | 47 / 34 / 21 | 365 | **365** | 187 | 250 | 142 | **141** | **187 x 51** | **98 / 42 / 30** |
| 852 x 393 | 59 / 59 / 21 | 368 | 368 | 171 | 235 | 143 | 142 | 171 x 52 | 99 / 42 / 31 |
| 956 x 440 | 62 / 62 / 21 | 415 | 415 | 196 | 275 | 165 | 166 | 196 x 60 | 112 / 49 / 36 |

All of these show six tiles without scrolling. At 693 x 320 (zoomed) the third row is cut off and scrolls, because smaller tiles would not be readable.

Before and after at 844 x 390 ("before" is estimated from the client's photo):

| | Before | After |
|---|---|---|
| Dial | about 247 (63% of screen height) | 365 (94%) |
| Speed digits | about 59 | 98 |
| Side gauge arc | about 95 | 141 |
| Dial numerals | 13 | 18 |
| Secondary tiles visible | 0 | 6, each 187 x 51 |

**Compact variants, sideways only**
- Side gauge: card fills C x G, padding 6. The label sits in the arc's bottom opening, so the arc uses the whole card. Arc stroke 0.07 x S. No caption line. The 132 minimum does not apply.
- Tile, C >= 160: one row, label left (up to 2 lines), value and unit right, standard-width digits. C < 160: label above value, 2 pt top and bottom. 3 pt scale along the bottom edge. Short labels ("Inst. fuel", 10 characters at most, "?" = unconfirmed); one row puts a long unit such as L/100 km under the label. Severity icon beside the label, its space always reserved. Stale is `--`; the age is in the detail sheet.
- Fuel economy and fuel range become normal compact tiles with "≈" before the value. The chart and Refuel card stay in the upright view; Refuel is also in Settings.

### 16.3 Safe areas
- Content runs to the safe area on each side, plus the small margin above. Read leading and trailing insets **separately**; never apply the larger one to both. Works for notch and Dynamic Island, on either side, and for equal insets (844 with 47 / 47: D 365, C 180).
- The dial is centred between the columns, not on the screen. With unequal insets it shifts by half the difference when the phone turns round; sizes do not change.
- Only `bg` runs under the notch, Dynamic Island and home indicator. Use measured insets, never device names. Hide the home indicator on this screen (`persistentSystemOverlays`) but keep its inset.

### 16.4 Corner controls and way back
Each corner is at most `K` wide, 44 high, gaps 6, top aligned with the dial. Always visible; never scrolls or fades. Nothing is drawn above the dial.

| Corner | Item | Design | If it does not fit in K |
|---|---|---|---|
| Leading | **Menu** | glass capsule, `line.3.horizontal` + "Menu", 84 wide, at the outer edge | same: never icon only |
| Leading | Connection state | capsule, 15 pt, one line: "Live", "Demo" (sand), "Not connected" | symbol only; the words go to the message slot |
| Trailing | Page, only with two pages | 44 x 44 glass, "1/2" or "2/2"; tap switches page, swipe still works. Replaces the dots sideways | same |
| Trailing | Customise | 44 x 44, `slider.horizontal.3` | second to give way: moves to the Menu |
| Trailing | Rotate | 44 x 44, see 16.6 | same |
| Trailing | Start / Stop | existing button, 88 wide, at the outer edge | first to give way: `play.fill` / `stop.fill`, 44 x 44 |

- **Tab bar**: hidden only on the Dashboard while sideways, and its space is given to the content. Every other tab keeps it sideways, so Dashboard is one tap away there.
- **Menu** (native menu): Trips, Faults, Diagnostics, Settings | Customise gauges ("Edit My page" on page 2) | Turn upright, Turn the other way round.

### 16.5 Alerts, speed limit, overflow
- **Message slot**: one slot in the leading column between side gauge and tiles, `C` wide, 44 high on page 1, absent when empty. Priority: vehicle alert (section 7, two short lines on page 1, tap to mute), then connection text when the capsule shows only a symbol, then the turn-round strip (16.6). The leading side gauge gives up the height and is drawn like a tile when too low for its arc. Tiles, hero, corners and the trailing gauge never move or resize.
- **Speed-limit sign and over-limit speed**: inside the hero exactly as in section 6: sign beside km/h at max(D x 0.11, 28), digits `crit` plus the reserved triangle.
- **Overflow rule**: tiles that fit are a plain stack, no scroll view. Only when large type, a short screen or more than six tiles make them overflow does that column scroll by itself. Tiles keep their height; a 16 pt fade at the bottom edge is the cue.
- Hero collapse and the compact header are off sideways.
- **Not connected**: same sizes, `--` in every value. No area collapses or stays empty.

### 16.6 Rotate button and turning round
- **Icon** shows the result: `iphone.landscape` when upright, `iphone` when sideways; 18 pt semibold, textSecondary. With Upright or Sideways fixed, a 9 pt `lock.fill` sits at its lower right in accent.
- **Tap** switches between fixed Upright and fixed Sideways and saves it. **Hold** opens Automatic / Upright / Sideways with a checkmark; the same choice is in Settings, so the hold is never the only way.
- **Upright placement**: status row, between customise and Start. Buttons there use 0 spacing when the row is under 350 wide. On a 320 pt screen that leaves about 120 for the capsule and DEMO tag: the capsule drops its second symbol first, then wraps as today.
- **Turning round**: with Sideways fixed, both directions are allowed, so the phone flips by itself if rotation lock is off. The app cannot see rotation lock, so after each tap to Sideways show for 6 s in the message slot: "Upside down?" with a 44 pt **"Turn round"** button. It stays available in the Menu and in Settings.
- Turn round fixes that side until it is used again or the direction setting changes. The last side is remembered for next time.
- If iOS refuses the turn: keep the current layout, restore the old setting, message "Could not turn the screen".

### 16.7 Settings
First row in **Display**. Applies to the **Dashboard tab only** (both pages), and takes effect when it opens. Trips, Faults, Diagnostics and Settings always follow the phone.
- Picker **"Screen direction"**: **Automatic** (default), **Upright**, **Sideways**.
- Button "Turn the other way round", `rotate.right`, only when Sideways is chosen.
- Footer: "Applies to the Dashboard. Automatic follows the phone. Upright and Sideways stay fixed, even with rotation lock on. If Automatic does not turn, switch off rotation lock in Control Center."

### 16.8 Page 2 sideways
- The corner controls stay exactly where they are on page 1. The space between them, where the dial was, shows live speed: 40 pt digits + "km/h" 15, with the section 6 over-limit colour and triangle. So the top strip is never empty. No title, no dots.
- The grid starts 50 from the top, uses the full width `W` and all remaining height, and scrolls. Gap 8, card padding 10. A message goes full width above it.
- Columns = clamp(floor((W + 8) / 236), 2, 3); column width = (W - 8 x (columns - 1)) / columns. Half = 1, Full = 2.
- Card height = (H - 50 - 8) / 2 for every style, so **two full rows fill the screen**. This replaces the minimum heights in 14.3; the graph plot takes what is left under its header.
- Number and bar value = min(0.32 x card height, 56). Round gauge: `S` and type from 16.2, with the card's own size as C x G. Labels 14, units 15.

| Screen | Columns | Card | Value |
|---|---|---|---|
| 568 x 320 | 2 | 272 x 127 | 40 |
| 844 x 390 | 3 | 246 x 153 | 48 |
| 956 x 440 | 3 | 269 x 178 | 56 |

- Edit mode: "Done", "Add widget" and the `ellipsis.circle` menu replace the leading corner and the speed, 44 high; no pinned bottom bar. The undo bar stays at the bottom.
- Turning keeps the page, the edit mode and any open sheet.

### 16.9 Accessibility and motion
- **Dynamic Type**: corner controls and side gauges stop at xxLarge and support the large content viewer. Tiles from accessibility1: label above value, min height 80, two-line labels, and the area scrolls. Page 2 uses 1 column from accessibility1. Messages wrap and never clip.
- **VoiceOver order**: message, Menu, connection, page, customise, rotate, Start/Stop, hero, side gauges, tiles.

| Element | Label | Value / hint |
|---|---|---|
| Menu | "Menu" | "Trips, faults, diagnostics, settings and gauges" |
| Page | "Dashboard page, 1 of 2" | "Switches page" |
| Rotate, upright | "Turn screen sideways" | "Direction: Automatic", or "Upright, fixed" |
| Rotate, sideways | "Turn screen upright" | "Direction: Automatic", or "Sideways, fixed" |
| Turn round | "Turn the other way round" | "Use if the screen is upside down" |
| Start / Stop | "Start" / "Stop" | also when icon only |

- Rotate has custom actions Automatic, Upright, Sideways. After a turn, announce "Sideways view" or "Upright view" and keep focus on the rotate button. With VoiceOver on, the turn-round strip stays until dismissed.
- **Motion**: the system turn only; the layout switches without its own animation and the launch sweep does not replay. The message slot opens in 0.25 s. **Reduce Motion**: the slot fades, the gauge resizes at once, no added movement during a turn.

### 16.10 Checks
- [ ] All six sizes in 16.2, notch or Dynamic Island on either side, equal and unequal insets: hero, corners and side gauges fully visible, nothing under the cutout, six tiles without scrolling.
- [ ] Dial at least 92% of screen height; no full-width row on page 1; no tab bar; no empty area below the side gauges, also when not connected.
- [ ] Corner controls never touch the dial, with one page and with two.
- [ ] Page 2: two full rows visible, speed shown between the corners.
- [ ] Alert, connection lost and over limit at once: hero does not move, Stop and Menu stay reachable.
- [ ] From sideways, every tab is reachable and Dashboard is one tap back.
- [ ] Real phone, rotation lock on: rotate, Turn round and return to upright all work (not verifiable on Windows).
- [ ] 320 pt upright in demo: capsule, DEMO, customise, rotate and Start fit.
- [ ] Accessibility5, night, high contrast, Reduce Transparency, long Arabic labels: no clipping.
