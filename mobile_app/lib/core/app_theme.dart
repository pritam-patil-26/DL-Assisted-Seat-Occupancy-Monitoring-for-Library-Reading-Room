import 'package:flutter/material.dart';

/// Material Design 3 theme and semantic occupancy colors for the Library app.
class AppTheme {
  AppTheme._();

  // Brand palette (academic deep indigo + clean slate surfaces)
  static const Color primary = Color(0xFF1E3A8A);
  static const Color secondary = Color(0xFF0F766E);
  static const Color surfaceBg = Color(0xFFF4F6FB);
  static const Color cardSurface = Colors.white;

  // Semantic occupancy status colors
  static const Color statusAvailable = Color(0xFF15803D);
  static const Color statusFilling = Color(0xFFD97706);
  static const Color statusFull = Color(0xFFDC2626);

  static Color occupancyColor(double percentage, {bool overCapacity = false}) {
    if (overCapacity || percentage >= 85) return statusFull;
    if (percentage >= 60) return statusFilling;
    return statusAvailable;
  }

  static ThemeData lightTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      secondary: secondary,
      surface: cardSurface,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: surfaceBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: cardSurface,
        foregroundColor: Color(0xFF0F172A),
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primary, width: 1.8),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardSurface,
        indicatorColor: primary.withValues(alpha: 0.12),
        elevation: 3,
      ),
    );
  }
}
