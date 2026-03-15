import 'package:flutter/material.dart';

class AppColors {
  // Primary colors
  static const Color darkBackground = Color(0xFF0F0F1E);
  static const Color darkCardBackground = Color(0xFF1A1A2E);
  static const Color darkSecondary = Color(0xFF16213E);

  // Accent colors
  static const Color primaryGreen = Color(0xFF00D699);
  static const Color primaryCyan = Color(0xFF00BCD4);
  static const Color accentRed = Color(0xFFFF6B6B);
  static const Color accentPurple = Color(0xFF9D4EDD);

  // Text colors
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB0B0B0);
  static const Color textTertiary = Color(0xFF808080);

  // Status colors
  static const Color successGreen = Color(0xFF4ECB71);
  static const Color warningOrange = Color(0xFFFFB74D);
  static const Color errorRed = Color(0xFFEF5350);
  static const Color infoBluePurple = Color(0xFF9D5EEE);

  // Gradient colors
  static const LinearGradient greenGradient = LinearGradient(
    colors: [Color(0xFF00D699), Color(0xFF2DD4BF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient redGradient = LinearGradient(
    colors: [Color(0xFFFF6B6B), Color(0xFFFF8E8E)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
