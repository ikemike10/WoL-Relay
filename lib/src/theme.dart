import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

/// Material Design 3 淺色（藍色種子）色票，與舊版 Android / Windows 一致。
class M3 {
  static const bg = Color(0xFFF7F4FB);
  static const surface = Color(0xFFFFFFFF);
  static const primary = Color(0xFF1B5FC1);
  static const onPrimary = Color(0xFFFFFFFF);
  static const primaryContainer = Color(0xFFD8E2FF);
  static const onPrimaryContainer = Color(0xFF001A41);
  static const secondary = Color(0xFF5A5D72);
  static const secondaryContainer = Color(0xFFD9E2FA);
  static const onSecondaryContainer = Color(0xFF0B1D45);
  static const surfaceVariant = Color(0xFFEFEAF3);
  static const rail = Color(0xFFF1EDF8);
  static const onSurface = Color(0xFF1C1B1F);
  static const onSurfaceVariant = Color(0xFF49454F);
  static const outline = Color(0xFF79747E);
  static const outlineVariant = Color(0xFFCAC4D0);
  static const divider = Color(0xFFE7E0EC);

  static const softOk = Color(0xFFC6EFD3);
  static const softWarn = Color(0xFFFFDDB3);
  static const softErr = Color(0xFFF9DEDC);
  static const softNone = Color(0xFFE8E0EB);

  static const ok = Color(0xFF1C6B3F);
  static const err = Color(0xFFB3261E);
  static const warn = Color(0xFF7A4F00);

  static const version = '1.6.6';
}

ThemeData buildM3Theme() {
  final scheme = ColorScheme.fromSeed(seedColor: M3.primary).copyWith(
    primary: M3.primary,
    onPrimary: M3.onPrimary,
    primaryContainer: M3.primaryContainer,
    onPrimaryContainer: M3.onPrimaryContainer,
    secondary: M3.secondary,
    secondaryContainer: M3.secondaryContainer,
    onSecondaryContainer: M3.onSecondaryContainer,
    surface: M3.surface,
    onSurface: M3.onSurface,
    onSurfaceVariant: M3.onSurfaceVariant,
    outline: M3.outline,
    outlineVariant: M3.outlineVariant,
    surfaceContainerLowest: M3.surface,
    surfaceContainerLow: M3.surface,
    surfaceContainer: M3.surface,
    surfaceContainerHigh: M3.surface,
    surfaceContainerHighest: M3.surfaceVariant,
    error: M3.err,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: M3.bg,
    fontFamily: Platform.isWindows ? 'Microsoft JhengHei UI' : null,
  );

  const stadium = StadiumBorder();
  const label = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: M3.onSurface,
      displayColor: M3.onSurface,
    ),
    dividerColor: M3.divider,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: stadium,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: label,
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: stadium,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        side: const BorderSide(color: M3.outlineVariant),
        foregroundColor: M3.primary,
        textStyle: label,
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: stadium,
        foregroundColor: M3.primary,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: label,
        minimumSize: const Size(0, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: M3.surfaceVariant,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      labelStyle: const TextStyle(color: M3.onSurfaceVariant, fontSize: 13),
      floatingLabelStyle: const TextStyle(color: M3.primary, fontSize: 13),
      hintStyle: TextStyle(
        color: M3.onSurfaceVariant.withValues(alpha: 0.7),
        fontSize: 13,
      ),
      helperStyle: const TextStyle(color: M3.onSurfaceVariant, fontSize: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: M3.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: M3.err, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: M3.err, width: 1.6),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: M3.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: M3.onSurface,
      ),
      contentTextStyle: const TextStyle(
        fontSize: 14,
        height: 1.55,
        color: M3.onSurfaceVariant,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: M3.onSurface,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: M3.primary,
      linearTrackColor: M3.surfaceVariant,
      linearMinHeight: 6,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : null,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? M3.primary : null,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: M3.onSurface,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(M3.outlineVariant),
      radius: const Radius.circular(8),
      thickness: WidgetStateProperty.all(6),
    ),
  );
}
