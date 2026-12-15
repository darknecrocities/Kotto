import 'package:flutter/material.dart';

/// Strict two-tone Cool Alabaster White & Deep Aizome Cobalt design tokens (60-30-10).
abstract final class KottoColors {
  static const Color canvas = Color(0xFFF7F9FC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceTinted = Color(0xFFEEF3FC);
  static const Color border = Color(0xFFE2E8F4);
  static const Color borderStrong = Color(0xFFC9D6F0);

  static const Color cobalt = Color(0xFF1E4FD6);
  static const Color cobaltDeep = Color(0xFF143699);
  static const Color cobaltSoft = Color(0xFFDCE6FB);

  static const Color inkPrimary = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF475569);
  static const Color inkMuted = Color(0xFF64748B);
  static const Color errorInk = Color(0xFFB91C1C);
  static const Color errorSurface = Color(0xFFFEF2F2);
}

abstract final class KottoMotion {
  static const Duration tactile = Duration(milliseconds: 170);
  static const Duration transition = Duration(milliseconds: 280);
  static const Curve spring = Cubic(0.175, 0.885, 0.32, 1.15);
  static const Curve panel = Cubic(0.16, 1.0, 0.3, 1.0);
}

abstract final class KottoTheme {
  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: KottoColors.cobalt,
      onPrimary: KottoColors.canvas,
      primaryContainer: KottoColors.surfaceTinted,
      onPrimaryContainer: KottoColors.cobaltDeep,
      secondary: KottoColors.cobaltDeep,
      onSecondary: KottoColors.canvas,
      surface: KottoColors.surface,
      onSurface: KottoColors.inkPrimary,
      surfaceContainerLowest: KottoColors.surface,
      surfaceContainerLow: KottoColors.canvas,
      surfaceContainer: KottoColors.surfaceTinted,
      outline: KottoColors.borderStrong,
      outlineVariant: KottoColors.border,
      error: KottoColors.errorInk,
      onError: KottoColors.surface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: KottoColors.canvas,
      splashFactory: InkSparkle.splashFactory,
      dividerTheme: const DividerThemeData(
        color: KottoColors.border,
        thickness: 1,
        space: 1,
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.65,
          height: 1.32,
          color: KottoColors.inkPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.35,
          height: 1.38,
          color: KottoColors.inkPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.15,
          height: 1.4,
          color: KottoColors.inkPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          letterSpacing: -0.08,
          height: 1.5,
          color: KottoColors.inkPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 1.48,
          color: KottoColors.inkSecondary,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.72,
          height: 1.2,
          color: KottoColors.inkMuted,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: KottoColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: const TextStyle(
          color: KottoColors.inkMuted,
          fontSize: 15,
          fontWeight: FontWeight.w400,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: KottoColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: KottoColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: KottoColors.cobalt, width: 1.5),
        ),
      ),
    );
  }
}
