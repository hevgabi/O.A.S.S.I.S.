// Shared app theme: colors, text, and controls for every screen.
import 'package:flutter/material.dart';

import 'app_colors.dart';

class AppTheme {
  AppTheme._();

  static const double _radius = 18;

  // Component text styles replace the default one, so each must name the font.
  static const _font = 'PlusJakartaSans';

  static final ColorScheme _scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.water,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.water,
        onPrimary: AppColors.white,
        primaryContainer: AppColors.waterTint,
        onPrimaryContainer: AppColors.waterDeep,
        secondary: AppColors.earth,
        onSecondary: AppColors.white,
        secondaryContainer: AppColors.sandSoft,
        onSecondaryContainer: AppColors.earth,
        tertiary: AppColors.sand,
        surface: AppColors.white,
        onSurface: AppColors.ink,
        onSurfaceVariant: AppColors.inkMuted,
        outline: AppColors.line,
        outlineVariant: AppColors.line,
        error: AppColors.error,
        surfaceTint: Colors.transparent,
      );

  // Fields have no outline at rest: white on the warm page is the edge.
  static OutlineInputBorder _border([Color? color, double width = 1.6]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(_radius),
        borderSide: color == null
            ? BorderSide.none
            : BorderSide(color: color, width: width),
      );

  static final light = ThemeData(
    useMaterial3: true,
    fontFamily: _font,
    colorScheme: _scheme,
    scaffoldBackgroundColor: AppColors.background,
    // Material's default letter spacing is too loose for this font.
    textTheme:
        const TextTheme(
          titleLarge: TextStyle(letterSpacing: -0.4),
          titleMedium: TextStyle(letterSpacing: 0),
          titleSmall: TextStyle(letterSpacing: 0),
          bodyLarge: TextStyle(letterSpacing: 0),
          bodyMedium: TextStyle(letterSpacing: 0),
          bodySmall: TextStyle(letterSpacing: 0),
          labelLarge: TextStyle(letterSpacing: 0),
          labelMedium: TextStyle(letterSpacing: 0),
          labelSmall: TextStyle(letterSpacing: 0),
        ).apply(
          fontFamily: _font,
          bodyColor: AppColors.ink,
          displayColor: AppColors.ink,
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: _font,
        color: AppColors.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.water,
        foregroundColor: AppColors.white,
        disabledBackgroundColor: AppColors.waterTint,
        disabledForegroundColor: AppColors.inkMuted,
        minimumSize: const Size(64, 56),
        elevation: 4,
        shadowColor: AppColors.water.withValues(alpha: 0.35),
        textStyle: const TextStyle(
          fontFamily: _font,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_radius),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.water,
        foregroundColor: AppColors.white,
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_radius),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.waterDeep,
        backgroundColor: AppColors.waterTint,
        minimumSize: const Size(64, 56),
        side: BorderSide.none,
        textStyle: const TextStyle(
          fontFamily: _font,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_radius),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.waterDeep,
        textStyle: const TextStyle(
          fontFamily: _font,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.white,
      hintStyle: const TextStyle(color: AppColors.inkMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      border: _border(),
      enabledBorder: _border(),
      focusedBorder: _border(AppColors.water),
      errorBorder: _border(AppColors.error),
      focusedErrorBorder: _border(AppColors.error, 2),
      errorStyle: const TextStyle(
        color: AppColors.error,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    chipTheme: ChipThemeData(
      labelStyle: const TextStyle(
        fontFamily: _font,
        color: AppColors.ink,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    // The page color, so white fields stay visible on dialogs.
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.background,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: const TextStyle(
        fontFamily: _font,
        color: AppColors.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: const TextStyle(
        fontFamily: _font,
        color: AppColors.white,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.waterTint,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? AppColors.waterDeep
              : AppColors.inkMuted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: _font,
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? AppColors.waterDeep
              : AppColors.inkMuted,
        ),
      ),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.water,
    ),
  );
}
