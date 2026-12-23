import 'package:flutter/material.dart';

abstract final class AppColors {
  static const primary = Color(0xFF000000);
  static const secondary = Color(0xFF333333);
  static const background = Color(0xFFF4F4F4);
  static const surface = Colors.white;
  static const ink = Color(0xFF000000);
  static const muted = Color(0xFF525252);
  static const field = Color(0xFFF0F0F0);
  static const searchField = Color(0xFFF2F2F2);
  static const danger = Color(0xFFDC2626);
  static const heading = Color(0xFF000000);
  static const primaryContainer = Color(0xFFF0F0F0);
  static const onPrimaryContainer = Color(0xFF333333);
  static const outline = Color(0xFFE3E3E3);
}

abstract final class AppRadii {
  static const small = 4.0;
  static const medium = 8.0;
  static const large = 16.0;
  static const extraLarge = 32.0;
}

abstract final class DarkButtonStyle {
  static const background = Color(0xFF1A1A1A);
  static const foreground = Color(0xFFF5F5F5);
  static const disabledBackground = Color(0xFF111111);
  static const disabledForeground = Color(0xFF626262);
  static const border = Color(0xFF222222);
  static const overlay = Color(0x33FFFFFF);

  static ButtonStyle get filled => FilledButton.styleFrom(
    backgroundColor: background,
    foregroundColor: foreground,
    disabledBackgroundColor: disabledBackground,
    disabledForegroundColor: disabledForeground,
    overlayColor: overlay,
    elevation: 0,
    shadowColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    side: const BorderSide(color: border),
    splashFactory: InkSparkle.splashFactory,
  );
}

abstract final class AppTheme {
  /// Modal routes capture themes. Reapply button appearance when their live
  /// light/dark preference changes, instead of retaining a captured dark style.
  static ThemeData buttonAppearance(ThemeData base, {required bool light}) {
    final source = light ? AppTheme.light : AppTheme.dark;
    // Resolve partial button typography against the existing label style so
    // live appearance changes keep TextStyle.inherit consistent.
    ButtonStyle? resolveTextStyle(ButtonStyle? style) => style?.copyWith(
      textStyle: WidgetStatePropertyAll(
        base.textTheme.labelLarge!.merge(style.textStyle?.resolve({})),
      ),
    );
    return base.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: resolveTextStyle(source.filledButtonTheme.style),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: resolveTextStyle(source.elevatedButtonTheme.style),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: resolveTextStyle(source.outlinedButtonTheme.style),
      ),
      textButtonTheme: TextButtonThemeData(
        style: resolveTextStyle(source.textButtonTheme.style),
      ),
      iconButtonTheme: source.iconButtonTheme,
      splashFactory: source.splashFactory,
      splashColor: source.splashColor,
      highlightColor: source.highlightColor,
    );
  }

  static ThemeData get light {
    const scheme = ColorScheme.light(
      primary: AppColors.primary,
      secondary: AppColors.secondary,
      surfaceContainerHighest: AppColors.field,
      primaryContainer: AppColors.primaryContainer,
      onPrimaryContainer: AppColors.onPrimaryContainer,
      outline: AppColors.outline,
      outlineVariant: AppColors.field,
      surface: AppColors.surface,
      error: AppColors.danger,
      onPrimary: Colors.white,
      onSecondary: Colors.white,
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.muted,
      secondaryContainer: AppColors.field,
      onSecondaryContainer: AppColors.ink,
      tertiary: AppColors.muted,
      tertiaryContainer: AppColors.field,
      onTertiaryContainer: AppColors.ink,
      surfaceTint: Colors.transparent,
    );
    const textTheme = TextTheme(
      bodySmall: TextStyle(fontSize: 13, fontWeight: FontWeight.normal),
      bodyMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.normal),
      bodyLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.normal),
      titleSmall: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
      titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      titleLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.background,
      fontFamily: null,
      textTheme: textTheme.apply(
        bodyColor: AppColors.ink,
        displayColor: AppColors.heading,
      ),
      iconTheme: const IconThemeData(color: AppColors.muted),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: AppColors.ink,
        selectionColor: Color(0x33525252),
        selectionHandleColor: AppColors.ink,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: Colors.black,
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: AppColors.heading,
          fontSize: 22,
          fontWeight: FontWeight.w600,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.secondary,
          disabledForegroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.medium),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.medium),
          ),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
          ),
        ),
      ),
      cardTheme: const CardThemeData(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.medium)),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppColors.field,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.medium)),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.medium)),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.medium)),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  static ThemeData get dark => ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: const ColorScheme.dark(
      primary: Colors.white,
      surface: Color(0xFF0B0B0B),
      onSurface: Color(0xFFF5F5F5),
    ),
    scaffoldBackgroundColor: const Color(0xFF0B0B0B),
    splashFactory: InkSparkle.splashFactory,
    splashColor: DarkButtonStyle.overlay,
    highlightColor: const Color(0x0FFFFFFF),
    filledButtonTheme: FilledButtonThemeData(style: DarkButtonStyle.filled),
    elevatedButtonTheme: ElevatedButtonThemeData(style: DarkButtonStyle.filled),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: DarkButtonStyle.filled.copyWith(
        elevation: const WidgetStatePropertyAll(0),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: DarkButtonStyle.foreground,
        disabledForegroundColor: DarkButtonStyle.disabledForeground,
        overlayColor: DarkButtonStyle.overlay,
        splashFactory: InkSparkle.splashFactory,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: const Color(0xFFA4A4A4),
        disabledForegroundColor: DarkButtonStyle.disabledForeground,
        highlightColor: DarkButtonStyle.overlay,
        splashFactory: InkSparkle.splashFactory,
      ),
    ),
  );
}
