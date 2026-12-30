import 'package:flutter/material.dart';

/// Visual tokens matching `docs/DESIGN.md` (black canvas, red action).
class CinemaColors {
  const CinemaColors._();

  static const Color canvas = Color(0xFF000000);
  static const Color surface = Color(0xFF141414);
  static const Color elevated = Color(0xFF1F1F1F);
  static const Color brand = Color(0xFFE50914);
  static const Color brandPressed = Color(0xFFB20710);
  static const Color accentGreen = Color(0xFF46D369);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB3B3B3);
  static const Color separator = Color(0xFF333333);
  static const Color posterPlaceholder = Color(0xFF232323);
}

class CinemaTheme {
  const CinemaTheme._();

  /// Cap decoded image memory at 150 MiB and 400 images for smooth desktop scrolling.
  static void configureImageCache() {
    PaintingBinding.instance.imageCache
      ..maximumSize = 400
      ..maximumSizeBytes = 150 << 20;
  }

  static TextStyle eyebrow(BuildContext context) => const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.1,
        color: CinemaColors.textSecondary,
      );

  static TextStyle meta(BuildContext context) => const TextStyle(
        fontSize: 13,
        color: CinemaColors.textSecondary,
      );

  static ThemeData build() {
    const scheme = ColorScheme.dark(
      primary: CinemaColors.brand,
      onPrimary: CinemaColors.textPrimary,
      secondary: CinemaColors.accentGreen,
      onSecondary: CinemaColors.canvas,
      surface: CinemaColors.surface,
      onSurface: CinemaColors.textPrimary,
      outline: CinemaColors.separator,
      error: Color(0xFFFF5A5F),
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: CinemaColors.canvas,
      canvasColor: CinemaColors.canvas,
      dividerColor: CinemaColors.separator,
      cardColor: CinemaColors.surface,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        headlineLarge: const TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w900,
          height: 1.05,
          color: CinemaColors.textPrimary,
        ),
        headlineMedium: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          color: CinemaColors.textPrimary,
        ),
        titleLarge: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: CinemaColors.textPrimary,
        ),
        titleMedium: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: CinemaColors.textPrimary,
        ),
        titleSmall: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: CinemaColors.textPrimary,
        ),
        bodyLarge: const TextStyle(
          fontSize: 15,
          height: 1.45,
          color: CinemaColors.textPrimary,
        ),
        bodyMedium: const TextStyle(
          fontSize: 14,
          height: 1.4,
          color: CinemaColors.textPrimary,
        ),
        bodySmall: const TextStyle(color: CinemaColors.textSecondary),
        labelLarge: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: CinemaColors.textPrimary,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: CinemaColors.separator,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: CinemaColors.brand,
          foregroundColor: CinemaColors.textPrimary,
          disabledBackgroundColor: CinemaColors.separator,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: CinemaColors.textPrimary,
          side: const BorderSide(color: CinemaColors.separator),
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: CinemaColors.textPrimary,
          minimumSize: const Size(44, 44),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: CinemaColors.textPrimary,
          minimumSize: const Size(44, 44),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: CinemaColors.elevated,
        hintStyle: const TextStyle(color: CinemaColors.textSecondary),
        prefixIconColor: CinemaColors.textSecondary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: CinemaColors.separator),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: CinemaColors.separator),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: CinemaColors.textPrimary),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: CinemaColors.brand,
        inactiveTrackColor: CinemaColors.separator,
        thumbColor: CinemaColors.textPrimary,
        overlayColor: CinemaColors.textPrimary.withValues(alpha: 0.12),
        trackHeight: 3,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: CinemaColors.brand,
        linearTrackColor: CinemaColors.separator,
        circularTrackColor: CinemaColors.separator,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: CinemaColors.elevated,
        contentTextStyle: TextStyle(color: CinemaColors.textPrimary),
        behavior: SnackBarBehavior.floating,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: CinemaColors.elevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: CinemaColors.separator),
        ),
        textStyle: const TextStyle(color: CinemaColors.textPrimary),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(CinemaColors.elevated),
          side: WidgetStateProperty.all(const BorderSide(color: CinemaColors.separator)),
        ),
        textStyle: const TextStyle(color: CinemaColors.textPrimary),
      ),
    );
  }
}
