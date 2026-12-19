// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Foundational Material 3 tokens; the palette can be customized later.
abstract final class DesignTokens {
  static const Color _seedColor = Color(0xFF3D6473);

  static final ColorScheme lightColorScheme = ColorScheme.fromSeed(
    seedColor: _seedColor,
    brightness: Brightness.light,
    surface: const Color(0xFFF8FAFA),
    contrastLevel: 0.2,
  );

  static final ColorScheme darkColorScheme = ColorScheme.fromSeed(
    seedColor: _seedColor,
    brightness: Brightness.dark,
    surface: const Color(0xFF10191D),
    contrastLevel: 0.2,
  );

  static const TextTheme textTheme = TextTheme(
    displayMedium: const TextStyle(
      fontSize: 45,
      height: 1.15,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
    ),
    headlineLarge: const TextStyle(
      fontSize: 32,
      height: 1.25,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
    ),
    headlineMedium: const TextStyle(
      fontSize: 28,
      height: 1.29,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
    ),
    titleLarge: const TextStyle(
      fontSize: 22,
      height: 1.27,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
    ),
    titleMedium: const TextStyle(
      fontSize: 16,
      height: 1.5,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.15,
    ),
    bodyLarge: const TextStyle(
      fontSize: 16,
      height: 1.5,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.15,
    ),
    bodyMedium: const TextStyle(
      fontSize: 14,
      height: 1.43,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.25,
    ),
    bodySmall: const TextStyle(
      fontSize: 12,
      height: 1.33,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.4,
    ),
    labelLarge: const TextStyle(
      fontSize: 14,
      height: 1.43,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    ),
  );

  static const double spacingXs = 4;
  static const double spacingSm = 8;
  static const double spacingMd = 12;
  static const double spacingLg = 16;
  static const double spacingXl = 24;
  static const double spacing2Xl = 32;
  static const double spacing3Xl = 48;
  static const double spacing4Xl = 64;
}
