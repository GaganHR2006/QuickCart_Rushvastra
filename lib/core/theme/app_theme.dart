import 'package:flutter/material.dart';

/// Spacing tokens for QuickCart UI.
class AppSpacing {
  const AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

/// Centralized brand & semantic colour tokens for QuickCart Phase 3.
class AppColors {
  const AppColors._();

  static const Color primary = Color(0xFF7A1F3D);
  static const Color accent = Color(0xFFC9A24B);
  static const Color background = Color(0xFFFFF9F2);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color text = Color(0xFF1F1A1C);
  static const Color mutedText = Color(0xFF6B5B60);
  static const Color border = Color(0xFFEADFE2);
  static const Color softSurface = Color(0xFFF6ECE5);

  static const Color inStockBackground = Color(0xFFE6F6EC);
  static const Color inStockText = Color(0xFF166534);
  static const Color outOfStockBackground = Color(0xFFFDE8E8);
  static const Color outOfStockText = Color(0xFF991B1B);
  static const Color warningBackground = Color(0xFFFEF3C7);
  static const Color warningText = Color(0xFF92400E);
}

/// Central Material 3 theme for QuickCart Phase 3.
class AppTheme {
  const AppTheme._();

  static const double radius = 12;
  static const String fontFamily = 'Plus Jakarta Sans';

  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.light,
      primary: AppColors.primary,
      secondary: AppColors.accent,
      surface: AppColors.surface,
      onSurface: AppColors.text,
    );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 14,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.border),
          minimumSize: const Size.fromHeight(48),
          shape: shape,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Color(0x1F7A1F3D),
      ),
    );
  }
}
