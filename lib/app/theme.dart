import 'package:flutter/material.dart';

/// 暖纸 + 墨绿。所有颜色、字号、间距集中在这里。
class Palette {
  const Palette({
    required this.bg,
    required this.surface,
    required this.text,
    required this.muted,
    required this.line,
    required this.primary,
    required this.pending,
    required this.danger,
  });

  final Color bg;
  final Color surface;
  final Color text;
  final Color muted;
  final Color line;
  final Color primary;
  final Color pending;
  final Color danger;

  static const light = Palette(
    bg: Color(0xFFF7F3EA),
    surface: Color(0xFFFFFDF8),
    text: Color(0xFF2B2A26),
    muted: Color(0xFF6B675E),
    line: Color(0xFFE5DED0),
    primary: Color(0xFF3F5B4A),
    pending: Color(0xFFB08A4A),
    danger: Color(0xFFA5453B),
  );

  static const dark = Palette(
    bg: Color(0xFF171613),
    surface: Color(0xFF1F1E1A),
    text: Color(0xFFE8E2D6),
    muted: Color(0xFF9A948A),
    line: Color(0xFF33312B),
    primary: Color(0xFF8FB09A),
    pending: Color(0xFFC9A66B),
    danger: Color(0xFFD08B80),
  );
}

Palette paletteOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? Palette.dark : Palette.light;

class Gap {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
}

class Radii {
  static const card = 12.0;
  static const chip = 8.0;
  static const button = 10.0;
}

ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final base = ThemeData(brightness: brightness, useMaterial3: true);

  final scheme = ColorScheme(
    brightness: brightness,
    primary: p.primary,
    onPrimary: brightness == Brightness.dark ? const Color(0xFF12261A) : Colors.white,
    secondary: p.pending,
    onSecondary: Colors.white,
    error: p.danger,
    onError: Colors.white,
    surface: p.surface,
    onSurface: p.text,
    surfaceContainerHighest: p.bg,
    outlineVariant: p.line,
  );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.line,
    textTheme: base.textTheme.copyWith(
      displaySmall: TextStyle(fontSize: 26, height: 1.3, color: p.text, fontWeight: FontWeight.w600),
      headlineSmall: TextStyle(fontSize: 20, height: 1.3, color: p.text, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(fontSize: 15, height: 1.4, color: p.text, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 17, height: 1.7, color: p.text),
      bodyMedium: TextStyle(fontSize: 15, height: 1.6, color: p.text),
      bodySmall: TextStyle(fontSize: 12, height: 1.5, color: p.muted),
      labelMedium: TextStyle(fontSize: 12, height: 1.4, color: p.muted),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      foregroundColor: p.text,
      titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: p.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.primary.withValues(alpha: 0.14),
      elevation: 0,
      height: 60,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, color: p.text)),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected) ? p.primary : p.muted,
        ),
      ),
    ),
    dividerTheme: DividerThemeData(color: p.line, thickness: 0.6, space: 0.6),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.text,
      contentTextStyle: TextStyle(color: p.bg, fontSize: 13),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: brightness == Brightness.dark ? const Color(0xFF12261A) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        minimumSize: const Size(0, 44),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: p.primary, minimumSize: const Size(0, 40)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      hintStyle: TextStyle(color: p.muted, fontSize: 15),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.button),
        borderSide: BorderSide(color: p.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.button),
        borderSide: BorderSide(color: p.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.button),
        borderSide: BorderSide(color: p.primary, width: 1.2),
      ),
    ),
  );
}
