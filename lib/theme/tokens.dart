/// Design tokens for Wake — the single source of truth for all visual constants.
///
/// Do not hardcode hex or px values in widgets. All values reference tokens here.
/// Tokens transcribed from DESIGN_BRIEF.md.
library;

import 'package:flutter/material.dart';

// ─── Color ramp ───────────────────────────────────────────────────────────────

/// App/screen background; knob on a white toggle; selected radio inner dot.
const Color bgNight = Color(0xFF0B0A0A);

/// Raised surfaces: cards, status chips, bottom sheet, snooze chip.
const Color surface = Color(0xFF161514);

/// Muted text, captions, far/queued alarms, icons, placeholders, "OFF".
const Color dormant = Color(0xFF6B6B6E);

/// Secondary text, section values, second-in-chain, back chevrons.
const Color label = Color(0xFF9A9A9C);

/// Primary text, headings, active labels, "ARMED".
const Color text = Color(0xFFE9E8E6);

/// The single accent: next/imminent time, armed toggle fill, selected radio, day chips.
const Color accent = Color(0xFFFFFFFF);

// ─── Dawn / sunrise (ringing + challenge screens ONLY) ────────────────────────

/// Warm-white for on-dawn text — applied at graded opacity in widgets.
const Color onDawnWarm = Color(0xFFFFF6EF);

/// Dark foreground for dawn buttons (STOP button text on the warm gradient).
const Color onDawnDark = Color(0xFF160C09);

// ── On-dawn graded-opacity palette ──────────────────────────────────────────
//
// All derived from onDawnWarm (#FFF6EF) at the listed alpha.
// Use these everywhere in dawn/ringing/challenge widgets — never inline a
// Color.fromARGB with these RGB values. (tokens.dart:3: no hardcoded color.)
//
//   opacity  → alpha (round(opacity × 255))
//   .82 → 209 = 0xD1   .72 → 184 = 0xB8   .60 → 153 = 0x99
//   .50 → 128 = 0x80   .20 → 51  = 0x33   .16 → 41  = 0x29
//   .08 → 20  = 0x14

/// Group-name eyebrow, "Solve to stop", status clock — onDawnWarm .82.
const Color onDawnEyebrow = Color.fromARGB(209, 255, 246, 239);

/// Body copy, "Shake — keep going", "Enable camera ›" — onDawnWarm .72.
const Color onDawnBody = Color.fromARGB(184, 255, 246, 239);

/// Secondary caption (behavioral sub-text, e.g. "silences this alarm only")
/// — onDawnWarm .60.
const Color onDawnSubCaption = Color.fromARGB(153, 255, 246, 239);

/// Hint / tertiary affordance (e.g. "tap to simulate") — onDawnWarm .50.
const Color onDawnHint = Color.fromARGB(128, 255, 246, 239);

/// Math keypad key background — onDawnWarm .08.
const Color onDawnKeyBg = Color.fromARGB(20, 255, 246, 239);

/// Math keypad key border — onDawnWarm .20.
const Color onDawnKeyBorder = Color.fromARGB(51, 255, 246, 239);

/// Shake progress track — onDawnWarm .16.
const Color onDawnShakeTrack = Color.fromARGB(41, 255, 246, 239);

/// Scanline glow (BoxShadow color) — onDawnWarm .498 (α 127).
///
/// Intentionally α 127 rather than 128 to preserve the existing pixel output
/// from [scan_challenge_area.dart]'s prior `Color.fromARGB(127, ...)` literal.
const Color onDawnScanlineGlow = Color.fromARGB(127, 255, 246, 239);

/// The dawn radial gradient (ringing + challenge screens ONLY).
///
/// Adapted from CSS `radial-gradient(135% 105% at 50% 124%, ...)`, with the
/// bright sun pulled closer to the bottom edge and a wider glow so warm amber
/// reaches the lower third (the "money-shot" dawn) while the top stays near-black.
const RadialGradient dawnGradient = RadialGradient(
  center: Alignment(0.0, 1.28),
  radius: 1.65,
  colors: [
    Color(0xFFFFC178), // 0% — brightest amber rising sun
    Color(0xFFF2884A), // 13%
    Color(0xFFCE5C2E), // 27%
    Color(0xFF8A3A20), // 45%
    Color(0xFF3C1D12), // 70%
    Color(0xFF150C09), // 100% — near-black top
  ],
  stops: [0.0, 0.13, 0.27, 0.45, 0.70, 1.0],
);

// ─── Border / divider ladder (white-on-dark) ─────────────────────────────────
//
// Alpha channel values derived from DESIGN_BRIEF §1:
//   α  decimal → alpha byte (round(α × 255))
//   .06 → 0x0F  .08 → 0x14  .10 → 0x1A  .12 → 0x1F  .14 → 0x24
//   .16 → 0x29  .18 → 0x2E  .20 → 0x33  .22 → 0x38  .50 → 0x80

/// Weekday / weekend separator dot in the day-picker.
///
/// `#3a3a3c` — explicitly called out in DESIGN_BRIEF §6 day-picker spec.
const Color weekendSep = Color(0xFF3A3A3C);

/// Row dividers (in-section).
const Color border06 = Color(0x0FFFFFFF);

/// Default hairline / card border / section dividers.
const Color border08 = Color(0x14FFFFFF);

/// Phone bezel / sheet top.
const Color border10 = Color(0x1AFFFFFF);

/// Input fields / slider track.
const Color border12 = Color(0x1FFFFFFF);

/// Day-circle off border.
const Color border14 = Color(0x24FFFFFF);

/// Toggle-off track border (1.5 px) / segmented buttons / outline buttons.
const Color border16 = Color(0x29FFFFFF);

/// "Generate sequence" outline button border.
const Color border18 = Color(0x2EFFFFFF);

/// Sheet grabber.
const Color border20 = Color(0x33FFFFFF);

/// Radio-off border (1.5 px).
const Color border22 = Color(0x38FFFFFF);

/// "Allow" CTA border.
const Color border50 = Color(0x80FFFFFF);

// ─── Scrims ───────────────────────────────────────────────────────────────────

/// Bottom-sheet backdrop scrim — `rgba(11,10,10,.5)`.
const Color scrimSheet = Color(0x800B0A0A);

/// QR scan viewfinder background — `rgba(0,0,0,.3)`.
const Color scrimScan = Color(0x4D000000);

/// Scan "verified" overlay — `rgba(0,0,0,.42)`.
const Color scrimVerified = Color(0x6B000000);

// ─── Radius scale (px) ────────────────────────────────────────────────────────

/// Slider track / scanline / bottom-sheet grabber.
const double radius2 = 2;

/// Snooze chip / scan corner brackets.
const double radius6 = 6;

/// Segmented controls / shake progress track.
const double radius7 = 7;

/// Input fields / chips / Allow button / empty-state card.
const double radius8 = 8;

/// Math challenge keypad keys.
const double radius9 = 9;

/// Ringing action buttons.
const double radius11 = 11;

/// Cards.
const double radius12 = 12;

/// States card / QR viewfinder.
const double radius14 = 14;

/// Cover card / toggle track / bottom sheet top corners.
const double radius16 = 16;

/// Artboard frame (device mockup outer).
const double radius30 = 30;

/// Inner screen (device mockup inner).
const double radius36 = 36;

/// Phone bezel (device mockup).
const double radius46 = 46;

// ─── Key component dimensions ─────────────────────────────────────────────────

/// Toggle track width.
const double toggleWidth = 52;

/// Toggle track height.
const double toggleHeight = 30;

/// Toggle knob diameter.
const double toggleKnobSize = 22;

/// Day-picker circle diameter.
const double dayCircleSize = 38;

// ─── Spacing rhythm ───────────────────────────────────────────────────────────

/// Home screen horizontal padding.
const double homePaddingH = 22;

/// Home screen top padding (below status bar).
const double homePaddingTop = 18;

/// Home screen bottom padding.
const double homePaddingBottom = 24;

/// Standard screen horizontal padding range (18–24).
const double screenPaddingH = 22;

// ─── Motion durations ────────────────────────────────────────────────────────

/// Breathing animation for the imminent alarm time on the home screen.
const Duration breatheDuration = Duration(milliseconds: 3200);

/// Breathing animation on the ringing screen (slightly slower).
const Duration breatheDurationRing = Duration(milliseconds: 3600);

/// Dawn gradient rise on the ringing / challenge screens.
const Duration sunriseDuration = Duration(milliseconds: 1200);

/// QR scanline sweep (repeat).
const Duration scanlineDuration = Duration(milliseconds: 2200);

/// Equalizer bar scale animation per bar.
const Duration eqDuration = Duration(milliseconds: 600);

// ─── Letter-spacing ladder (as em fractions) ──────────────────────────────────

/// Field micro-labels.
const double lsFieldMicro = 0.04;

/// DONE / SAVE / SNOOZE buttons (mid of .06–.08 range).
const double lsButton = 0.07;

/// ARMED / OFF / STOP labels.
const double lsArmedOff = 0.10;

/// "NEXT IN" eyebrow.
const double lsNextIn = 0.12;

/// Section headers (GENERATE / SEQUENCE / REPEAT / WHEN IT RINGS).
const double lsSectionHeader = 0.14;

/// Wordmark + state eyebrows.
const double lsWordmark = 0.16;

/// "FIRST NAG" eyebrow on ringing screen.
const double lsFirstNag = 0.18;

/// Ring-screen "WEEKDAY WAKE" eyebrow.
const double lsWeekdayWake = 0.20;

// ─── Font features ────────────────────────────────────────────────────────────

/// Tabular figures — apply to every time string so the Cadence Ladder aligns.
const List<FontFeature> tabularFigures = [FontFeature('tnum')];

// ─── Type scale: TextStyle builders ──────────────────────────────────────────
//
// Functions (not const) because they accept a mutable Color parameter.
// All callers source colors from the ramp above — never hardcode hex here.

/// Clash Display 700, 90 px — ringing time / anchor first nag.
TextStyle displayXl({Color color = text}) => TextStyle(
      fontFamily: 'ClashDisplay',
      fontFamilyFallback: const ['GeneralSans', 'sans-serif'],
      fontWeight: FontWeight.w700,
      fontSize: 90,
      color: color,
      fontFeatures: tabularFigures,
      height: 1.0,
    );

/// Clash Display 700, 76 px — Home next-alarm hero.
TextStyle displayL({Color color = accent}) => TextStyle(
      fontFamily: 'ClashDisplay',
      fontFamilyFallback: const ['GeneralSans', 'sans-serif'],
      fontWeight: FontWeight.w700,
      fontSize: 76,
      color: color,
      fontFeatures: tabularFigures,
      height: 1.0,
    );

/// Clash Display 700, 62 px — challenge time / rail cadence first.
TextStyle displayM({Color color = text}) => TextStyle(
      fontFamily: 'ClashDisplay',
      fontFamilyFallback: const ['GeneralSans', 'sans-serif'],
      fontWeight: FontWeight.w700,
      fontSize: 62,
      color: color,
      fontFeatures: tabularFigures,
      height: 1.0,
    );

/// Clash Display 600, 32 px — headings, "You're up.", queued alarm context.
TextStyle heading({Color color = text}) => TextStyle(
      fontFamily: 'ClashDisplay',
      fontFamilyFallback: const ['GeneralSans', 'sans-serif'],
      fontWeight: FontWeight.w600,
      fontSize: 32,
      color: color,
      height: 1.1,
    );

/// Clash Display 600, variable size — cadence ladder queued steps.
///
/// [size] ranges from 23 (far/queued) to 30 (second in chain).
/// [color] encodes hierarchy position — caller picks from the ramp.
TextStyle ladderStep(double size, {Color color = label}) => TextStyle(
      fontFamily: 'ClashDisplay',
      fontFamilyFallback: const ['GeneralSans', 'sans-serif'],
      fontWeight: FontWeight.w600,
      fontSize: size,
      color: color,
      fontFeatures: tabularFigures,
      height: 1.1,
    );

/// Clash Display 700, 20 px, .16 em tracking — the WAKE wordmark.
const TextStyle wordmark = TextStyle(
  fontFamily: 'ClashDisplay',
  fontWeight: FontWeight.w700,
  fontSize: 20,
  color: accent,
  // 20 × 0.16 = 3.2 px
  letterSpacing: 3.2,
  height: 1.0,
);

/// General Sans 600, 16 px — group-row title, sound name, screen title.
TextStyle titleStyle({double size = 16, Color color = text}) => TextStyle(
      fontFamily: 'GeneralSans',
      fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
      fontWeight: FontWeight.w600,
      fontSize: size,
      color: color,
      height: 1.3,
    );

/// General Sans 400, 14 px — list rows, descriptions.
TextStyle bodyStyle({double size = 14, Color color = label}) => TextStyle(
      fontFamily: 'GeneralSans',
      fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
      fontWeight: FontWeight.w400,
      fontSize: size,
      color: color,
      height: 1.4,
    );

/// General Sans 600, 13 px — button labels (STOP / SNOOZE / SAVE / DONE).
TextStyle buttonStyle({double size = 13, Color color = text}) => TextStyle(
      fontFamily: 'GeneralSans',
      fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
      fontWeight: FontWeight.w600,
      fontSize: size,
      color: color,
      // Use mid of .06–.08 range.
      letterSpacing: size * lsButton,
      height: 1.2,
    );

/// General Sans 600, 11 px, .12 em tracking — "NEXT IN" eyebrow.
TextStyle nextInLabel({Color color = dormant}) => TextStyle(
      fontFamily: 'GeneralSans',
      fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
      fontWeight: FontWeight.w600,
      fontSize: 11,
      color: color,
      letterSpacing: 11 * lsNextIn,
      height: 1.2,
    );

/// General Sans 600, 11 px, .14 em tracking — section headers (uppercase).
TextStyle sectionHeader({double size = 11, Color color = dormant}) => TextStyle(
      fontFamily: 'GeneralSans',
      fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
      fontWeight: FontWeight.w600,
      fontSize: size,
      color: color,
      letterSpacing: size * lsSectionHeader,
      height: 1.2,
    );

/// General Sans 400, 11 px — footnotes, frame captions.
TextStyle captionStyle({Color color = dormant}) => TextStyle(
      fontFamily: 'GeneralSans',
      fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
      fontWeight: FontWeight.w400,
      fontSize: 11,
      color: color,
      height: 1.4,
    );
