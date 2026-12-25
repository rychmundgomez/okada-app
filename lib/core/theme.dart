import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// OKADA brand colours.
class OkadaColors {
  static const forest = Color(0xFF07552F); // main buttons, routes, active tab
  static const deepForest = Color(0xFF04331D); // dark areas, rider splash
  static const leaf = Color(0xFFE6F0E9); // quiet green background, good status
  static const white = Color(0xFFFFFFFF);
  static const quiet = Color(0xFFF4F7F5); // grey panels
  static const ink = Color(0xFF12211A); // text
  static const muted = Color(0xFF55645B); // secondary text
  static const line = Color(0xFFDCE4DE); // dividers
  static const fieldBorder = Color(0xFF9FAFA5);
  static const neutral = Color(0xFFEAEFEC); // neutral status
  static const travelled = Color(0xFF8FBBA0); // finished part of a route, past bars
  static const reflective = Color(0xFFD9EC4A); // rider side only, small touches
  static const alert = Color(0xFFA8261B); // emergency and errors only
  static const alertSoft = Color(0xFFFBE7E4);
  static const waiting = Color(0xFF8A4B00); // needs attention
  static const waitingSoft = Color(0xFFFFF0D2);
}

/// Archivo is one variable file, so weight and width are set as axes.
/// Always use this instead of FontWeight: the file has no separate bold.
TextStyle archivo(
  double size, {
  double weight = 400,
  double width = 100,
  Color? color = OkadaColors.ink,
  double height = 1.4,
  double spacing = 0, // set, so text never picks up Material's default
  bool tabular = false,
}) =>
    TextStyle(
      fontFamily: 'Archivo',
      fontSize: size,
      height: height,
      letterSpacing: spacing,
      color: color,
      fontWeight: FontWeight.w400,
      fontVariations: [FontVariation('wght', weight), FontVariation('wdth', width)],
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );

/// Text styles used on the screens.
class OkadaText {
  static final fareBig = archivo(52, weight: 800, width: 114, height: 1.1, spacing: -0.5, tabular: true);
  static final fare = archivo(42, weight: 800, width: 114, height: 1.1, spacing: -0.4, tabular: true);
  static final h1 = archivo(30, weight: 750, width: 112, height: 1.12, spacing: -0.4);
  static final h2 = archivo(28, weight: 750, width: 112, height: 1.12, spacing: -0.4);
  static final h3 = archivo(26, weight: 750, width: 112, height: 1.15, spacing: -0.35);
  static final bar = archivo(20, weight: 650, width: 105, height: 1.2);
  static final section = archivo(18, weight: 650, height: 1.3);
  static final row = archivo(16, weight: 600, height: 1.3);
  static final body = archivo(16);
  static final bodyMuted = archivo(16, color: OkadaColors.muted, height: 1.45);
  static final small = archivo(14, color: OkadaColors.muted, height: 1.4);
  static final label = archivo(15, weight: 600, height: 1.3);
  static final group = archivo(15, weight: 600, color: OkadaColors.muted, height: 1.3);
  static final money = archivo(16, weight: 650, height: 1.3, tabular: true);
  static final button = archivo(17, weight: 650, height: 1.2, color: null);
}

const kButtonRadius = 10.0;
const kSheetRadius = 18.0;

/// Status-bar icons for dark (green) and light screens.
const kLightStatusBar = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
);
const kDarkStatusBar = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
);

OutlineInputBorder _outline(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(kButtonRadius),
      borderSide: BorderSide(color: color, width: width),
    );

ThemeData buildOkadaTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: OkadaColors.forest,
    onPrimary: OkadaColors.white,
    primaryContainer: OkadaColors.leaf,
    onPrimaryContainer: OkadaColors.forest,
    secondary: OkadaColors.deepForest,
    onSecondary: OkadaColors.white,
    error: OkadaColors.alert,
    onError: OkadaColors.white,
    errorContainer: OkadaColors.alertSoft,
    onErrorContainer: OkadaColors.alert,
    surface: OkadaColors.white,
    onSurface: OkadaColors.ink,
    onSurfaceVariant: OkadaColors.muted,
    outline: OkadaColors.fieldBorder,
    outlineVariant: OkadaColors.line,
    surfaceContainerHighest: OkadaColors.quiet,
  );

  final text = TextTheme(
    displayLarge: OkadaText.fareBig,
    displayMedium: OkadaText.fareBig,
    displaySmall: OkadaText.fare,
    headlineLarge: OkadaText.h1,
    headlineMedium: OkadaText.h2,
    headlineSmall: OkadaText.h3,
    titleLarge: OkadaText.bar,
    titleMedium: OkadaText.section,
    titleSmall: OkadaText.row,
    bodyLarge: OkadaText.body,
    bodyMedium: OkadaText.body,
    bodySmall: OkadaText.small,
    labelLarge: OkadaText.label,
    labelMedium: archivo(14, weight: 600),
    labelSmall: archivo(13, weight: 600),
  );

  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(kButtonRadius));

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Archivo',
    scaffoldBackgroundColor: OkadaColors.white,
    textTheme: text,
    splashFactory: InkRipple.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: OkadaColors.white,
      foregroundColor: OkadaColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: OkadaText.bar,
      systemOverlayStyle: kDarkStatusBar,
    ),
    inputDecorationTheme: InputDecorationTheme(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: _outline(OkadaColors.fieldBorder),
      enabledBorder: _outline(OkadaColors.fieldBorder),
      focusedBorder: _outline(OkadaColors.forest, 2),
      errorBorder: _outline(OkadaColors.alert),
      focusedErrorBorder: _outline(OkadaColors.alert, 2),
      labelStyle: OkadaText.body.copyWith(color: OkadaColors.muted),
      hintStyle: archivo(17, color: OkadaColors.muted),
      errorStyle: archivo(14, color: OkadaColors.alert),
      errorMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: OkadaColors.forest,
        foregroundColor: OkadaColors.white,
        disabledBackgroundColor: OkadaColors.neutral,
        disabledForegroundColor: OkadaColors.muted,
        minimumSize: const Size(64, 54),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        shape: shape,
        textStyle: OkadaText.button,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: OkadaColors.forest,
        minimumSize: const Size(64, 54),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: shape,
        side: const BorderSide(color: OkadaColors.forest, width: 1.5),
        textStyle: OkadaText.button,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: OkadaColors.forest,
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: OkadaText.button,
      ),
    ),
    dividerTheme: const DividerThemeData(color: OkadaColors.line, space: 1, thickness: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: OkadaColors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kSheetRadius)),
      titleTextStyle: OkadaText.bar,
      contentTextStyle: OkadaText.bodyMuted,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: OkadaColors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(kSheetRadius))),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: OkadaColors.ink,
      contentTextStyle: archivo(15, color: OkadaColors.white),
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: OkadaColors.forest,
      linearTrackColor: OkadaColors.line,
    ),
  );
}
