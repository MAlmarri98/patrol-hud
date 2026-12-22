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
