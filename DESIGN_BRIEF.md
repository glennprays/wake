# Wake — Design Brief

> **Derived** from the imported Claude Design canvas `Wake.dc.html`. This is the visual
> source of truth referenced by `build-spec.md`. Hex/px values are transcribed from the
> design. Review and adjust before treating as locked. Implemented as `lib/theme/tokens.dart`.

## The one idea
**Grayscale at rest. Light is the only accent. Color appears exactly once: sunrise, when
an alarm fires.** Everything is the neutral ramp except the ringing/challenge screens,
which bloom a warm dawn gradient. Hierarchy is expressed by **brightness, size, and
opacity** — not by color and not by numbering.

---

## 1. Color tokens (dark theme)

### Neutral ramp (the whole app, at rest)
| Token | Hex | Role |
|---|---|---|
| `bgNight` | `#0B0A0A` | App/screen background; knob on a white toggle; selected radio inner dot |
| `surface` | `#161514` | Raised surfaces: cards, status chips, bottom sheet, snooze chip |
| `dormant` | `#6B6B6E` | Muted text, captions, far/queued alarms, icons, placeholders, "OFF" |
| `label` | `#9A9A9C` | Secondary text, section values, second-in-chain, back chevrons |
| `text` | `#E9E8E6` | Primary text, headings, active labels, "ARMED" |
| `accent` | `#FFFFFF` | The single accent: next/imminent time, armed toggle fill, selected radio, day chips |

### Dawn / sunrise (ringing + challenge screens ONLY)
- **Ring gradient (radial):** `radial-gradient(135% 105% at 50% 124%, #FFC178 0%, #F2884A 13%, #CE5C2E 27%, #8A3A20 45%, #3C1D12 70%, #150C09 100%)`
- Stops: `#FFC178` (brightest amber, rising sun) → `#F2884A` → `#CE5C2E` → `#8A3A20` → `#3C1D12` → `#150C09` (near-black, top).
- **On-dawn text:** warm-white `#FFF6EF` at graded opacity (eyebrows .82, body .72, sub-captions .6, hints .5). Dark-on-warm (STOP button text): `#160C09`.

### Border / divider ladder (white-on-dark `rgba(255,255,255,α)`)
`.06` row dividers · `.08` **default hairline / card border** · `.10` phone bezel / sheet
top · `.12` input fields / slider track · `.14` day-circle off · `.16` toggle-off (1.5px) /
segmented buttons / outline buttons · `.18` "Generate sequence" border · `.20` sheet
grabber · `.22` radio-off (1.5px) · `.50` "Allow" CTA border.

### Scrims
Behind bottom sheet `rgba(11,10,10,0.5)` · scan viewfinder bg `rgba(0,0,0,0.3)` · scan
"verified" overlay `rgba(0,0,0,0.42)`.

---

## 2. Typography

Two Fontshare families (bundle in `assets/fonts/`; ITF free license):
- **Clash Display** — weights **600, 700** — display & all numerals (times, the WAKE wordmark, big headlines).
- **General Sans** — weights **400, 500, 600** — all UI/body text.
- Fallback: `'General Sans', -apple-system, system-ui, sans-serif`.
- **`tabular-nums`** (FontFeature.tabularFigures) on every time string — the Cadence Ladder depends on it.

### Type scale (representative)
| Role | Family / weight | Size(s) | Use |
|---|---|---|---|
| Display XL | Clash 700 | 90–104 | Ring time; anchor "first nag" |
| Display L | Clash 700 | 72–78 | Home next-alarm hero |
| Display M | Clash 700 | 62–64 | Challenge time; rail cadence first |
| Heading | Clash 600 | 28–38 | "You're up.", queued alarms, permissions headline |
| Ladder steps | Clash 600 | 23–34 | Descending queued times |
| Wordmark | Clash 700 | 20 (in-app) / 46 (cover) | `WAKE`, letter-spacing `.16em` |
| Title | General 600 | 16–17 | Group-row title, sound name, screen-header title |
| Body | General 400 | 14–15 | List rows, descriptions |
| Button | General 600 | 13–14 | STOP/SNOOZE/SAVE/DONE |
| Label / eyebrow | General 600 | 10–12 | Section headers, "NEXT IN", uppercase + tracking |
| Caption | General 400 | 11–12.5 | Footnotes, frame captions (`#6B6B6E`) |

### Letter-spacing ladder (semantic)
`.04em` field micro-labels · `.06–.08em` DONE/SAVE/SNOOZE · `.1em` ARMED/OFF/STOP ·
`.12em` "NEXT IN" · `.14em` section headers (GENERATE/SEQUENCE/REPEAT/WHEN IT RINGS) ·
`.16em` wordmark + state eyebrows · `.18em` "FIRST NAG" · `.2em` ring "WEEKDAY WAKE".

No monospace face — tabular-nums does the numeric alignment.

---

## 3. Spacing, radius, elevation

- **Radius scale (px):** 2 (slider/scanline/grabber) · 6 (snooze chip, scan brackets) ·
  7 (segments, shake track) · 8 (fields, chips, Allow/empty) · 9 (math keys) · 11 (ring
  buttons) · 12 (cards) · 14 (states card, viewfinder) · 16 (cover card, toggle track,
  sheet top `16 16 0 0`) · 30 (artboard frame) · 36 (inner screen) · 46 (phone bezel) · 50% (knobs/day circles/radios/dots).
- **Key dimensions:** toggle `52×30` (knob `22×22`); day circle `38×38`; ring buttons h`56`;
  generate field / math key h`50`; "Generate sequence" h`48`; wake-proof segment h`44`;
  home indicator `120×4` r3; scan viewfinder `184` (live) / `200` (artboard).
- **Padding rhythm:** screens pad 18–24 horizontal; home `18 22 24`; editor `18 20 30`;
  ring `20–24`. List rows 13–16 vertical; "when it rings" rows `15 0`. Sections divided by
  full-bleed 1px `rgba(255,255,255,.08)`; in-section rows use `.06`.
- **Elevation = surface step, not shadow.** `#0B0A0A` → `#161514`. Suppress Material
  shadows. Only the hero "live device" uses `0 24px 70px rgba(0,0,0,.5)`; standard cards
  use `0 1px 3px rgba(0,0,0,.2)`.

---

## 4. Motion (with reduced-motion fallbacks)

| Name | Definition | Applied to | Timing | Reduced-motion |
|---|---|---|---|---|
| `breathe` | opacity 1 → .7 → 1 | **imminent/next time + its dot only** | 3.2s home / 3.6s ring, ease-in-out ∞ | off (static) |
| `sunrise` | translateY 9% → 0 | dawn gradient rising | 1.2–1.4s ease-out | **stays visible, static** (color is content) |
| `scanline` | translateY 0 → 150 → 0 | QR scan line | 2.2s ease-in-out ∞ | off |
| `eq` | scaleY .28 → 1 → .28 (origin bottom) | 3 sound-row bars, staggered 0/.2/.4s | .6s ∞ | freeze at scaleY .7 |

Motion is reserved and meaningful — never decorative. Honor `MediaQuery.disableAnimations`
(+ an in-app reduced-motion setting).

---

## 5. Screens

1. **Home / "The Cadence" (Ladder)** — status bar → `WAKE` wordmark + `+` → **next-alarm
   indicator** (`NEXT IN 6H 24M` / `NEXT SAT 08:00` / `NO SEQUENCE ARMED` / `YOU'RE UP`) →
   **Cadence Ladder** (breathing white hero time + 9px dot → dimmer/smaller queued times →
   `⋯ +N more`) → group list rows (title · "Mon–Fri · 10 alarms" · ARMED/OFF + toggle) →
   home indicator. State branches: armed-weekday, armed-weekend, none, stopped-one (chip
   "06:00 stopped — chain still armed" + strikethrough + "STOPPED · CHAIN CONTINUES"),
   stopped-all ("You're up." + re-arm hint).
2. **Group Editor** — header `‹ / name / SAVE`. Sections (each with `.14em` uppercase label):
   **GENERATE** (START / EVERY / COUNT fields → "Generate sequence" outline button) ·
   **SEQUENCE** (editable time rows with `⋮` drag handle, "+ add alarm") · **REPEAT**
   (day-picker M T W T F · S S) · **WHEN IT RINGS** ("Stop by" Tap | Wake-proof → second
   row Math | Shake | Scan; "Snooze 5 min"; "Each rings 60s"; "Sound …Pulse ›"; "Fade in
   volume" slider).
3. **Ringing / Dawn** — sunrise gradient + centered column: status time, eyebrow
   ("WEEKDAY WAKE" `.2em`), huge breathing time, "alarm 2 of 10 · next **06:13** in 6 min".
   Action stack by dismiss mode (Tap = SNOOZE 5 + STOP; or a challenge swap-in). Always
   below a divider: **"I'm up — stop all N remaining ›"** + "ends the chain for today".
4. **Wake-proof challenges** (replace STOP, never trap — snooze + stop-all stay reachable):
   **Math** (equation + answer field + 3-col keypad 1–9, ⌫, 0) · **Shake** (progress bar
   filling in 25% steps + "keep going") · **Scan** (184px viewfinder, 4 corner brackets,
   animated scanline, ✓ verified → auto-dismiss).
5. **Sound picker (full-screen page)** — header `‹ / Sound / DONE`. Grouped radio lists:
   **WAKE SOUNDS** (Pulse [selected, live eq], Dawn Chorus, Sonar, Ascend, Tremor, Beacon)
   and **FROM YOUR PHONE** (Default alarm, Cesium, Argon, Helium) + "Add from Files… ›".
   Footnote: "Plays at the volume below, fading in over 8s. Each nag rings for 60s."
6. **Permissions (first run)** — "Three permissions, then you'll never oversleep." Three
   numbered rows: **1** Notifications, **2** Exact alarms, **3** Ignore battery optimization
   (route to settings list, not an auto-prompt). Each `Allow` → `Granted ✓`. Footnote:
   "Without these, Android can silently delay your alarm." + an OEM autostart note.
7. **Component states reference** — armed, disarmed, next/breathing, queued/fading, snoozed,
   skipped-tomorrow, **missed · not an error** ("slept through · no alarm tone"),
   **empty · an invitation** ("Build your first wake sequence").

---

## 6. Components (shared grammar)

- **Toggle** `52×30`, knob `22×22`. On = track `#FFFFFF` + knob `#0B0A0A` right + "ARMED".
  Off = transparent + 1.5px `rgba(255,255,255,.16)` + knob `#6B6B6E` left + "OFF".
- **Day-picker** `38×38` circles. Selected = white fill / dark glyph. Unselected = 1.5px
  `.14` border / gray glyph. `7×7` `#3a3a3c` dot separates weekdays from weekend.
- **Cadence Ladder** — order via brightness+size+opacity on identical time strings; hero
  white ~76–78px **breathing** + dot; then `#9A9A9C` ~30; then `#6B6B6E` ~26; then `.6`
  opacity ~23; then `⋯ +N more`.
- **Buttons** — Primary filled (STOP: `#FFF6EF` bg / `#160C09` text, 700, `.1em`).
  Secondary outline (Generate / SNOOZE / Allow: transparent + neutral border).
  Ghost/text (+ add alarm, SAVE/DONE, back ‹, "stop all remaining ›").
- **Radio row (sound)** `18×18`: selected = white fill + dark inner dot; unselected = 1.5px
  `.22` ring. Trailing: idle `▸` / playing 3-bar eq.
- **Slider** `120×4` track `.12`, fill `#E9E8E6`, thumb `16×16` white.
- **Bottom sheet** (used elsewhere) `#161514`, top r16, `36×4` grabber, scrim `.5`.
- **Status chip** `#161514`, `.08` border, r6 (e.g. "snoozed · 5:00").

Reuse ONE switch primitive across toggle / radio / day-picker (same on/off grammar).

---

## 7. Voice

- Name things by what you control: **Arm · Disarm · Stop · Snooze 5 · Stop all remaining.**
- An action keeps its name through the flow (toggle says ARM → state reads ARMED).
- **Sentence case. No exclamation marks. No emoji.** Uppercase is reserved for tracked
  eyebrows/labels, not sentences.
- Errors don't apologize — they point at the fix: "Can't schedule — exact-alarm permission
  is off. Turn it on ›".
- "Missed" is neutral, never an error. Product term for a chain alarm is a **"nag"**.

## 8. Iconography
All glyph/CSS (no icon font): `+` add · `‹` back · `›` disclosure · `⋮` drag · `⋯` overflow
· `▸` preview-play · `⌫` backspace · `✓` granted/verified · `·` separators. Battery glyph,
3-bar equalizer, QR corner brackets + scanline, breathing dot.
