import 'package:flutter/material.dart';

/// Calm, clinical-but-friendly palette — this app needs to feel
/// trustworthy and readable at a glance (including by a stressed
/// caregiver), not flashy.
class AppTheme {
  static const Color primary = Color(0xFF1565C0); // calm medical blue
  static const Color accent = Color(
    0xFF00897B,
  ); // teal for positive/logging actions
  static const Color danger = Color(
    0xFFD32F2F,
  ); // reserved for real alerts only

  static ThemeData get light {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        secondary: accent,
        error: danger,
      ),
    );

    return base.copyWith(
      scaffoldBackgroundColor: const Color(0xFFF7F9FC),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      cardTheme: const CardThemeData(
        elevation: 0,
        margin: EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}
