import 'package:flutter/material.dart';

/// Claude-inspired warm paper light theme and high-contrast dark theme.
abstract final class AppTheme {
  static const Color _claudeTerracotta = Color(0xFFD97757);
  static const Color _warmPaperBg = Color(0xFFFAF9F5);
  static const Color _warmPaperSurface = Color(0xFFF3F1EA);
  static const Color _darkBg = Color(0xFF1A1917);
  static const Color _darkSurface = Color(0xFF242320);

  static ThemeData get light => ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _claudeTerracotta,
          brightness: Brightness.light,
          surface: _warmPaperBg,
          surfaceContainerHighest: _warmPaperSurface,
        ),
        scaffoldBackgroundColor: _warmPaperBg,
      );

  static ThemeData get dark => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _claudeTerracotta,
          brightness: Brightness.dark,
          surface: _darkBg,
          surfaceContainerHighest: _darkSurface,
        ),
        scaffoldBackgroundColor: _darkBg,
      );
}
