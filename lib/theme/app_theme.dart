import 'package:flutter/material.dart';

/// Strictly monochrome themes.
///
/// Every surface is derived from black, white and grey. The only difference
/// between light and dark is which end of the scale becomes the background.
class AppTheme {
  const AppTheme._();

  static ColorScheme scheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return ColorScheme(
      brightness: brightness,
      primary: dark ? Colors.white : Colors.black,
      onPrimary: dark ? Colors.black : Colors.white,
      secondary: dark ? Colors.grey.shade300 : Colors.grey.shade800,
      onSecondary: dark ? Colors.black : Colors.white,
      tertiary: dark ? Colors.grey.shade500 : Colors.grey.shade600,
      onTertiary: dark ? Colors.black : Colors.white,
      error: dark ? Colors.grey.shade200 : Colors.grey.shade900,
      onError: dark ? Colors.black : Colors.white,
      surface: dark ? Colors.black : Colors.white,
      onSurface: dark ? Colors.white : Colors.black,
      surfaceContainerHighest: dark ? Colors.grey.shade900 : Colors.grey.shade100,
      onSurfaceVariant: dark ? Colors.grey.shade400 : Colors.grey.shade700,
      outline: dark ? Colors.grey.shade700 : Colors.grey.shade400,
      outlineVariant: dark ? Colors.grey.shade800 : Colors.grey.shade200,
      shadow: dark ? Colors.white24 : Colors.black26,
      scrim: dark ? Colors.black54 : Colors.black38,
      inverseSurface: dark ? Colors.white : Colors.black,
      onInverseSurface: dark ? Colors.black : Colors.white,
      surfaceTint: dark ? Colors.white : Colors.black,
    );
  }

  static ThemeData build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = AppTheme.scheme(brightness);
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      cardColor: scheme.surface,
      dividerColor: scheme.outlineVariant,
      hintColor: scheme.onSurfaceVariant,
      iconTheme: IconThemeData(color: scheme.onSurface),
      primaryIconTheme: IconThemeData(color: scheme.onPrimary),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: dark ? Colors.white24 : Colors.black12,
        selectionHandleColor: scheme.primary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: dark ? Colors.white : Colors.black,
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? (dark ? Colors.black : Colors.white)
                  : scheme.onSurfaceVariant,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontSize: 12,
              fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w400,
              color: states.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant,
            )),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: dark ? Colors.white : Colors.black,
        foregroundColor: dark ? Colors.black : Colors.white,
        elevation: 0,
        shape: const CircleBorder(),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: dark ? Colors.white : Colors.black,
          foregroundColor: dark ? Colors.black : Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? Colors.grey.shade900 : Colors.grey.shade50,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: BorderSide(color: scheme.outline),
        checkColor: WidgetStateProperty.all(dark ? Colors.black : Colors.white),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return dark ? Colors.white : Colors.black;
          return Colors.transparent;
        }),
      ),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide(color: scheme.outline),
        selectedColor: dark ? Colors.white : Colors.black,
        // The label must follow the same state as the checkmark: on a selected
        // chip the background flips (black in light / white in dark), so the
        // text has to invert with it — otherwise black-on-black.
        labelStyle: TextStyle(
          color: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected)
              ? (dark ? Colors.black : Colors.white)
              : scheme.onSurface),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurface,
        textColor: scheme.onSurface,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? Colors.white : Colors.black,
        contentTextStyle: TextStyle(color: dark ? Colors.black : Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(color: scheme.onSurface, fontSize: 20, fontWeight: FontWeight.w700),
        contentTextStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
      ),
      textTheme: _textTheme(scheme),
    );
  }

  static TextTheme _textTheme(ColorScheme scheme) {
    final base = Typography.material2021().black.apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    return base.copyWith(
      displayLarge: base.displayLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.5),
      displayMedium: base.displayMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.2),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.4),
    );
  }
}
