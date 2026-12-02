import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Organic palette: earth tones taken from Ghana's laterite roads.
/// No pure white, no pure black, no cold greys.
class OkadaColors {
  static const sand = Color(0xFFE8DCC7); // app background
  static const card = Color(0xFFEBDFC9); // cards and inputs
  static const oat = Color(0xFFD4B895); // soft containers, pills
  static const line = Color(0xFFC9B898); // hairline borders
  static const ink = Color(0xFF2E2A1F); // text
  static const inkSoft = Color(0xFF5E5742); // secondary text
  static const moss = Color(0xFF4A5527); // primary action, success
  static const terracotta = Color(0xFFC66B3D); // route line, highlights
  static const ochre = Color(0xFFC08E3A); // ratings, pending
  static const clay = Color(0xFFB08B6E); // outlines, disabled
  static const danger = Color(0xFFA23B1E); // errors, cancelled
}

OutlineInputBorder _outline(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide(color: color, width: width),
    );

ThemeData buildOkadaTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: OkadaColors.moss,
    onPrimary: OkadaColors.sand,
    primaryContainer: OkadaColors.oat,
    onPrimaryContainer: OkadaColors.ink,
    secondary: OkadaColors.terracotta,
    onSecondary: OkadaColors.ink,
    error: OkadaColors.danger,
    onError: OkadaColors.sand,
    surface: OkadaColors.sand,
    onSurface: OkadaColors.ink,
    onSurfaceVariant: OkadaColors.inkSoft,
    outline: OkadaColors.clay,
    outlineVariant: OkadaColors.line,
    surfaceContainerHighest: OkadaColors.oat,
  );

  final base = GoogleFonts.epilogueTextTheme(ThemeData(brightness: Brightness.light).textTheme)
      .apply(bodyColor: OkadaColors.ink, displayColor: OkadaColors.ink);

  TextStyle serif(TextStyle? s, {FontWeight weight = FontWeight.w600}) =>
      GoogleFonts.fraunces(textStyle: s, fontWeight: weight, color: OkadaColors.ink);

  final textTheme = base.copyWith(
    displaySmall: serif(base.displaySmall, weight: FontWeight.w700),
    headlineMedium: serif(base.headlineMedium),
    headlineSmall: serif(base.headlineSmall),
    titleLarge: serif(base.titleLarge),
    titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    titleSmall: base.titleSmall?.copyWith(fontWeight: FontWeight.w700),
  );

  const buttonText = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: OkadaColors.sand,
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: OkadaColors.sand,
      foregroundColor: OkadaColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: serif(null).copyWith(fontSize: 22),
    ),
    cardTheme: CardThemeData(
      color: OkadaColors.card,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: OkadaColors.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: OkadaColors.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: _outline(OkadaColors.line),
      enabledBorder: _outline(OkadaColors.clay),
      focusedBorder: _outline(OkadaColors.moss, 2),
      errorBorder: _outline(OkadaColors.danger),
      focusedErrorBorder: _outline(OkadaColors.danger, 2),
      labelStyle: const TextStyle(color: OkadaColors.inkSoft),
      hintStyle: const TextStyle(color: OkadaColors.clay),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: OkadaColors.moss,
        foregroundColor: OkadaColors.sand,
        disabledBackgroundColor: OkadaColors.oat,
        disabledForegroundColor: OkadaColors.clay,
        minimumSize: const Size(64, 54),
        shape: const StadiumBorder(),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: OkadaColors.ink,
        minimumSize: const Size(64, 54),
        shape: const StadiumBorder(),
        side: const BorderSide(color: OkadaColors.clay, width: 1.5),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: OkadaColors.moss,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    dividerTheme: const DividerThemeData(color: OkadaColors.line, space: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: OkadaColors.card,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: OkadaColors.ink,
      contentTextStyle: const TextStyle(color: OkadaColors.sand),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    listTileTheme: const ListTileThemeData(iconColor: OkadaColors.ink),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: OkadaColors.card,
      indicatorColor: OkadaColors.oat,
      elevation: 0,
      height: 68,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? OkadaColors.ink : OkadaColors.inkSoft,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected) ? OkadaColors.moss : OkadaColors.inkSoft,
          )),
    ),
  );
}
