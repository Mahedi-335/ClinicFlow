import 'package:flutter/material.dart';

/// ClinicFlow premium medical identity: deep navy + teal, calm slate
/// surfaces, status always labelled with icon + text, never colour alone.
abstract final class ClinicColors {
  static const navy = Color(0xFF0B1F3A);
  static const navySoft = Color(0xFF14304F);
  static const navyDeep = Color(0xFF07162B);
  static const teal = Color(0xFF0E9594);
  static const tealDark = Color(0xFF0B7473);
  static const tealSoft = Color(0xFFE3F4F3);
  static const amber = Color(0xFFB45309);
  static const amberSoft = Color(0xFFFEF3E2);
  static const red = Color(0xFFB42318);
  static const redSoft = Color(0xFFFDECEA);
  static const green = Color(0xFF067647);
  static const greenSoft = Color(0xFFE6F4EA);
  static const blue = Color(0xFF175CD3);
  static const blueSoft = Color(0xFFEAF1FE);
  static const violet = Color(0xFF6941C6);
  static const violetSoft = Color(0xFFF1EBFC);
  static const ink = Color(0xFF12263F);
  static const slate = Color(0xFF5B6B7F);
  static const surface = Color(0xFFF4F7FA);
  static const cardBorder = Color(0xFFDFE8F1);
}

/// Spacing scale used everywhere; no magic gaps per screen.
abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 28.0;
  static const page = 20.0;
}

abstract final class Radii {
  static const card = 22.0;
  static const inner = 16.0;
  static const pill = 999.0;
}

const clinicGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [ClinicColors.navyDeep, ClinicColors.navy, ClinicColors.tealDark],
);

List<BoxShadow> softShadow([double opacity = 0.07]) => [
  BoxShadow(
    color: ClinicColors.navy.withValues(alpha: opacity),
    blurRadius: 22,
    offset: const Offset(0, 8),
  ),
];

ThemeData clinicFlowTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: ClinicColors.teal,
    primary: ClinicColors.navy,
    secondary: ClinicColors.teal,
    surface: ClinicColors.surface,
    error: ClinicColors.red,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  return base.copyWith(
    scaffoldBackgroundColor: ClinicColors.surface,
    textTheme: base.textTheme.copyWith(
      headlineSmall: const TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        color: ClinicColors.ink,
        letterSpacing: -0.4,
      ),
      titleLarge: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: ClinicColors.ink,
        letterSpacing: -0.3,
      ),
      titleMedium: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: ClinicColors.ink,
      ),
      bodyMedium: const TextStyle(
        fontSize: 14,
        height: 1.4,
        color: ClinicColors.ink,
      ),
      bodySmall: const TextStyle(
        fontSize: 12.5,
        height: 1.35,
        color: ClinicColors.slate,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.card),
        side: const BorderSide(color: ClinicColors.cardBorder),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.inner),
        borderSide: const BorderSide(color: ClinicColors.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.inner),
        borderSide: const BorderSide(color: ClinicColors.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.inner),
        borderSide: const BorderSide(color: ClinicColors.teal, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.inner),
        borderSide: const BorderSide(color: ClinicColors.red),
      ),
      labelStyle: const TextStyle(color: ClinicColors.slate),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ClinicColors.navy,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.inner),
        ),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ClinicColors.navy,
        minimumSize: const Size(48, 52),
        side: const BorderSide(color: ClinicColors.cardBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.inner),
        ),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      elevation: 0,
      indicatorColor: ClinicColors.tealSoft,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? ClinicColors.navy
              : ClinicColors.slate,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      side: const BorderSide(color: ClinicColors.cardBorder),
    ),
    dividerTheme: const DividerThemeData(
      color: ClinicColors.cardBorder,
      thickness: 1,
      space: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ClinicColors.navy,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.inner),
      ),
    ),
  );
}
