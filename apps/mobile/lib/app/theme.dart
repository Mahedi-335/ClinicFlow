import 'package:flutter/material.dart';

/// ClinicFlow premium medical identity: deep navy + teal, calm surfaces,
/// status always labelled with text, never colour alone.
abstract final class ClinicColors {
  static const navy = Color(0xFF0B1F3A);
  static const navySoft = Color(0xFF14304F);
  static const teal = Color(0xFF0E9594);
  static const tealSoft = Color(0xFFE3F4F3);
  static const amber = Color(0xFFD97706);
  static const amberSoft = Color(0xFFFEF3E2);
  static const slate = Color(0xFF64748B);
  static const surface = Color(0xFFF6F8FB);
  static const cardBorder = Color(0xFFE2E8F0);
}

ThemeData clinicFlowTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: ClinicColors.teal,
    primary: ClinicColors.navy,
    secondary: ClinicColors.teal,
    surface: ClinicColors.surface,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: ClinicColors.surface,
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: ClinicColors.cardBorder),
      ),
      margin: EdgeInsets.zero,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: ClinicColors.tealSoft,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight:
              states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? ClinicColors.navy
              : ClinicColors.slate,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      side: const BorderSide(color: ClinicColors.cardBorder),
    ),
  );
}
