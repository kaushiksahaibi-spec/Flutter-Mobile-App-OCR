import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Premium warm-gold palette inspired by the inventory/stock reference design.
abstract final class AppColors {
  /// Primary brand — warm golden amber.
  static const gold = Color(0xFFF5C518);

  /// Slightly deeper gold used for surfaces (header bg, splash bg).
  static const goldDeep = Color(0xFFEDB90A);

  /// Featured metric card — deep navy/indigo.
  static const navy = Color(0xFF3B3A7E);

  /// Secondary metric card — soft lavender.
  static const lavender = Color(0xFFD0CFEF);

  /// Scaffold / body — warm off-white.
  static const scaffold = Color(0xFFFFF9EC);

  /// White card surface.
  static const cardSurface = Colors.white;

  /// Primary CTA button — near-black charcoal.
  static const cta = Color(0xFF1A1A2E);

  /// Body text — charcoal dark.
  static const textDark = Color(0xFF1A1A2E);

  /// Secondary / muted label.
  static const textMuted = Color(0xFF7A7A9A);

  /// Dividers & borders.
  static const border = Color(0xFFEEEBE0);

  /// Shadow.
  static const shadowColor = Color(0x14000000);

  /// Success tag (Added).
  static const tagGreen = Color(0xFF52B788);

  /// Warning / reorder tag.
  static const tagCoral = Color(0xFFE07070);

  /// Cancel / destructive.
  static const cancel = Color(0xFFE53935);

  /// Positive bar.
  static const barBlue = Color(0xFF5C6BC0);

  /// Warning bar.
  static const barOrange = Color(0xFFFF8F00);

  /// Neutral bar.
  static const barYellow = Color(0xFFFFCA28);
}

/// Global radius tokens.
abstract final class AppRadius {
  static const card = 20.0;
  static const button = 30.0;
  static const tag = 8.0;
  static const chip = 24.0;
}

ThemeData myTradeTheme() {
  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.scaffold,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.gold,
      primary: AppColors.gold,
      secondary: AppColors.navy,
      surface: AppColors.cardSurface,
      brightness: Brightness.light,
    ),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      backgroundColor: Colors.transparent,
      foregroundColor: AppColors.textDark,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: const TextStyle(
        color: AppColors.textDark,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
      ),
      iconTheme: const IconThemeData(color: AppColors.textDark),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.cta,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button),
        ),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
        // Use finite minimum width so buttons not inside Expanded don't crash.
        // Buttons that need full width set their own minimumSize/Size.fromHeight.
        minimumSize: const Size(64, 54),
      ),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
          color: AppColors.textDark, fontWeight: FontWeight.w900),
      headlineMedium: TextStyle(
          color: AppColors.textDark, fontWeight: FontWeight.w800),
      titleLarge: TextStyle(
          color: AppColors.textDark, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(
          color: AppColors.textDark, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(color: AppColors.textDark),
      bodyMedium: TextStyle(color: AppColors.textDark),
      bodySmall: TextStyle(color: AppColors.textMuted, fontSize: 12),
      labelSmall: TextStyle(
          color: AppColors.textMuted,
          fontSize: 11,
          letterSpacing: 0.3),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.cardSurface,
      elevation: 4,
      shadowColor: AppColors.shadowColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppRadius.card)),
      ),
      margin: EdgeInsets.zero,
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.border,
      thickness: 1,
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: AppColors.lavender,
      labelStyle: TextStyle(
          color: AppColors.navy, fontWeight: FontWeight.w600, fontSize: 12),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      shape: StadiumBorder(),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.textDark,
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tag + 4),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tag + 4),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tag + 4),
        borderSide: const BorderSide(color: AppColors.gold, width: 2),
      ),
      hintStyle: const TextStyle(color: AppColors.textMuted),
    ),
  );
}
