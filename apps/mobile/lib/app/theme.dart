import 'package:flutter/material.dart';

/// ClinicFlow premium medical identity: deep navy + teal, calm slate
/// surfaces, status always labelled with icon + text, never colour alone.
abstract final class ClinicColors {
  static const navy = Color(0xFF081C34);
  static const navySoft = Color(0xFF10365E);
  static const navyDeep = Color(0xFF04101F);
  static const teal = Color(0xFF079B8A);
  static const tealDark = Color(0xFF056B63);
  static const tealSoft = Color(0xFFD9F2EA);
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
  static const ink = Color(0xFF0A1E33);
  static const slate = Color(0xFF43607C);
  static const surface = Color(0xFFF4F7F5);
  static const cardBorder = Color(0xFFDCE8E1);
  static const mint = Color(0xFF25D0B2);
  static const mintSoft = Color(0xFFD3F5EA);
  static const gold = Color(0xFFD98E0B);
  static const goldSoft = Color(0xFFFDF3DF);
  static const sky = Color(0xFF2FB9E8);
}

/// Spacing scale used everywhere; no magic gaps per screen.
abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 28.0;
  static const page = 18.0;
}

abstract final class Radii {
  static const card = 26.0;
  static const inner = 18.0;
  static const pill = 999.0;
}

const clinicGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  stops: [0, 0.52, 1],
  colors: [ClinicColors.navyDeep, ClinicColors.navy, ClinicColors.tealDark],
);

const heroGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  stops: [0, 0.45, 0.82, 1],
  colors: [
    Color(0xFF051225),
    ClinicColors.navy,
    Color(0xFF0C4A5E),
    ClinicColors.tealDark,
  ],
);

const tealGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [ClinicColors.teal, ClinicColors.mint],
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
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['Noto Sans Bengali', 'sans-serif'],
  );
  return base.copyWith(
    scaffoldBackgroundColor: ClinicColors.surface,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeUpwardsPageTransitionsBuilder(),
      },
    ),
    textTheme: base.textTheme.copyWith(
      headlineSmall: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
        fontSize: 27,
        fontWeight: FontWeight.w800,
        color: ClinicColors.ink,
        letterSpacing: -0.4,
      ),
      titleLarge: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
        fontSize: 21,
        fontWeight: FontWeight.w800,
        color: ClinicColors.ink,
        letterSpacing: -0.3,
      ),
      titleMedium: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
        fontSize: 16.5,
        fontWeight: FontWeight.w700,
        color: ClinicColors.ink,
      ),
      bodyMedium: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
        fontSize: 14.5,
        height: 1.4,
        color: ClinicColors.ink,
      ),
      bodySmall: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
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
      fillColor: const Color(0xFFFBFDFE),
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
      labelStyle: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
        color: ClinicColors.slate,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ClinicColors.navy,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 56),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.inner),
        ),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ClinicColors.navy,
        minimumSize: const Size(48, 56),
        side: const BorderSide(color: ClinicColors.cardBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.inner),
        ),
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      elevation: 0,
      height: 68,
      shadowColor: ClinicColors.navy.withValues(alpha: 0.12),
      surfaceTintColor: Colors.transparent,
      indicatorColor: ClinicColors.tealSoft,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? ClinicColors.tealDark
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
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: ClinicColors.ink,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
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
