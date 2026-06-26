/// Wake dark theme — the only ThemeData used by the app.
///
/// Sources all values from [tokens.dart]. Elevation shadows are suppressed:
/// hierarchy is expressed by surface steps (bgNight → surface), not shadow
/// depth. The hero "live device" drop shadow is applied inline, not via the
/// theme system.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// Returns the single dark [ThemeData] for Wake.
///
/// Call once in [MaterialApp.theme]; do not instantiate widgets directly from
/// this function.
ThemeData buildWakeTheme() {
  // Base color scheme — dark, grayscale at rest.
  const colorScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: tok.accent,
    onPrimary: tok.bgNight,
    secondary: tok.label,
    onSecondary: tok.bgNight,
    surface: tok.surface,
    onSurface: tok.text,
    error: tok.dormant,
    onError: tok.bgNight,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: tok.bgNight,
    canvasColor: tok.bgNight,

    // ── Typography ────────────────────────────────────────────────────────
    // Map the Material text theme to General Sans where possible.
    // Clash Display is applied per-widget for display numerals.
    fontFamily: 'GeneralSans',

    textTheme: TextTheme(
      // Display roles → Clash Display 700 sizes
      displayLarge: tok.displayXl(),
      displayMedium: tok.displayM(),
      displaySmall: tok.heading(),

      // Headline / title roles → General Sans 600
      headlineLarge: tok.titleStyle(size: 17),
      headlineMedium: tok.titleStyle(size: 16),
      headlineSmall: tok.titleStyle(size: 15),
      titleLarge: tok.titleStyle(size: 16),
      titleMedium: tok.titleStyle(size: 15),
      titleSmall: tok.titleStyle(size: 14),

      // Body roles → General Sans 400
      bodyLarge: tok.bodyStyle(size: 15),
      bodyMedium: tok.bodyStyle(size: 14),
      bodySmall: tok.bodyStyle(size: 13),

      // Label roles → General Sans 600 (buttons / eyebrows)
      labelLarge: tok.buttonStyle(size: 13),
      labelMedium: tok.sectionHeader(size: 11),
      labelSmall: tok.captionStyle(),
    ),

    // ── Elevation shadows — suppressed ────────────────────────────────────
    // Hierarchy is surface step, not shadow. Transparent shadows everywhere.
    shadowColor: Colors.transparent,
    cardTheme: const CardThemeData(
      color: tok.surface,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(tok.radius12)),
        side: BorderSide(color: tok.border08, width: 1),
      ),
      margin: EdgeInsets.zero,
    ),

    // ── AppBar ────────────────────────────────────────────────────────────
    appBarTheme: AppBarTheme(
      backgroundColor: tok.bgNight,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      shadowColor: Colors.transparent,
      titleTextStyle: tok.titleStyle(size: 16),
      iconTheme: const IconThemeData(color: tok.text),
    ),

    // ── Divider ───────────────────────────────────────────────────────────
    dividerTheme: const DividerThemeData(
      color: tok.border08,
      thickness: 1,
      space: 0,
    ),

    // ── Bottom sheet ──────────────────────────────────────────────────────
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: tok.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(tok.radius16),
        ),
      ),
    ),

    // ── Dialog ────────────────────────────────────────────────────────────
    dialogTheme: const DialogThemeData(
      backgroundColor: tok.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(tok.radius14)),
      ),
    ),

    // ── Snackbar ──────────────────────────────────────────────────────────
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: tok.surface,
      contentTextStyle: TextStyle(
        fontFamily: 'GeneralSans',
        fontSize: 14,
        color: tok.text,
      ),
      elevation: 0,
    ),

    // ── Popup / tooltip ───────────────────────────────────────────────────
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: tok.surface,
        borderRadius: BorderRadius.all(Radius.circular(tok.radius8)),
      ),
      textStyle: TextStyle(
        fontFamily: 'GeneralSans',
        fontSize: 12,
        color: tok.text,
      ),
    ),

    // ── List tiles ────────────────────────────────────────────────────────
    listTileTheme: const ListTileThemeData(
      tileColor: Colors.transparent,
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 0,
    ),

    // ── Icons ─────────────────────────────────────────────────────────────
    iconTheme: const IconThemeData(color: tok.dormant, size: 20),

    // ── Page transitions ─────────────────────────────────────────────────
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
