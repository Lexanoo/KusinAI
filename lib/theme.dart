// KusinAI's theme: a Filipino fiesta palette (sili red, mango yellow, banana-leaf green) with glass
// cards and the Poppins typeface; plus a matching dark version. Screens read colours from `context.palette`
// (never hard-coded greys or whites), so light and dark mode match.

import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Brand colours, the same in light and dark mode.
abstract final class Brand {
  /// Sili red: buttons, active tab, links, the chef badge.
  static const accent = Color(0xFFE5352B);
  static const accentBright = Color(0xFFFF5A3C);
  static const accentDeep = Color(0xFFB8241C);

  /// Mango yellow: star ratings, highlights on the leaf-green header.
  static const amber = Color(0xFFFFB81C);

  /// Banana leaf: Home's header.
  static const leaf = Color(0xFF1F6B47);
  static const leafDeep = Color(0xFF0F4430);

  static const blue = Color(0xFF4C7DF0);
  static const green = Color(0xFF1F8A55);
  static const pink = Color(0xFFE85D8E);
  static const purple = Color(0xFF8B6CEF);
  static const orange = Color(0xFFF08A3C);

  /// The AI Cooking "stage" is always dark, whatever the app's mode.
  static const stage = Color(0xFF121116);
}

/// Older code reads these; they point at the brand colours.
abstract final class KColors {
  static const orange = Brand.accent;
  static const amber = Brand.amber;
  static const darkBg = Brand.stage;
  static const green = Brand.green;
  static const blue = Brand.blue;
  static const pink = Brand.pink;
  static const red = Color(0xFFC23B3B);
}

/// The colours that change between light and dark mode.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.divider,
    required this.text,
    required this.textMuted,
    required this.textSubtle,
    required this.textFaint,
    required this.primary,
    required this.primaryText,
    required this.primarySoft,
    required this.accent,
    required this.accentText,
    required this.accentSoft,
    required this.info,
    required this.infoSoft,
    required this.success,
    required this.successSoft,
    required this.danger,
    required this.dangerSoft,
    required this.shadow,
    required this.artBg,
    required this.glass,
    required this.glassBorder,
    required this.blobs,
  });

  final Brightness brightness;

  /// Page background.
  final Color bg;

  /// Cards, sheets, the tab bar.
  final Color surface;

  /// Inputs, chips, secondary buttons.
  final Color surfaceAlt;
  final Color border;
  final Color divider;

  final Color text;
  final Color textMuted;
  final Color textSubtle;

  /// Placeholders, disabled icons, chevrons.
  final Color textFaint;

  /// Buttons, active tabs, highlights.
  final Color primary;

  /// Red text and icons that stay readable on [bg] / [surface].
  final Color primaryText;

  /// Tinted background behind red pills and info boxes.
  final Color primarySoft;

  final Color accent;

  /// Yellow-ish text that stays readable (amounts, timers).
  final Color accentText;
  final Color accentSoft;
  final Color info;
  final Color infoSoft;
  final Color success;
  final Color successSoft;
  final Color danger;
  final Color dangerSoft;

  final Color shadow;

  /// Behind the kitchen-skill illustrations.
  final Color artBg;

  /// Frosted-glass card fill (translucent) and its light edge.
  final Color glass;
  final Color glassBorder;

  /// Soft colour blobs behind the glass.
  final List<Color> blobs;

  bool get isDark => brightness == Brightness.dark;

  // iOS system colours (systemGroupedBackground, label, secondaryLabel…) with sili red as the tint
  static const light = Palette(
    brightness: Brightness.light,
    bg: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE9E9EE),
    border: Color(0x1F3C3C43),
    divider: Color(0x1A3C3C43),
    text: Color(0xFF000000),
    textMuted: Color(0xFF2C2C2E),
    textSubtle: Color(0xFF6C6C70),
    textFaint: Color(0xFFAEAEB2),
    primary: Brand.accent,
    primaryText: Color(0xFFD12E24),
    primarySoft: Color(0xFFFDECEA),
    accent: Brand.amber,
    accentText: Color(0xFFA86F00),
    accentSoft: Color(0xFFFFF3D6),
    info: Color(0xFF007AFF),
    infoSoft: Color(0xFFE5F0FF),
    success: Color(0xFF34C759),
    successSoft: Color(0xFFE6F8EA),
    danger: Color(0xFFFF3B30),
    dangerSoft: Color(0xFFFFEBEA),
    shadow: Color(0xFF000000),
    artBg: Color(0xFFF2F2F7),
    glass: Color(0xC7FFFFFF),
    glassBorder: Color(0xFFFFFFFF),
    blobs: [Color(0x1FE5352B), Color(0x24FFB81C), Color(0x00000000)],
  );

  static const dark = Palette(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceAlt: Color(0xFF2C2C2E),
    border: Color(0x29FFFFFF),
    divider: Color(0x1FFFFFFF),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFFE5E5EA),
    textSubtle: Color(0xFF98989F),
    textFaint: Color(0xFF636366),
    primary: Color(0xFFFF453A),
    primaryText: Color(0xFFFF6961),
    primarySoft: Color(0xFF3A1614),
    accent: Brand.amber,
    accentText: Color(0xFFFFD60A),
    accentSoft: Color(0xFF332A0A),
    info: Color(0xFF0A84FF),
    infoSoft: Color(0xFF0B2240),
    success: Color(0xFF30D158),
    successSoft: Color(0xFF0E2A16),
    danger: Color(0xFFFF453A),
    dangerSoft: Color(0xFF3A1614),
    shadow: Color(0xFF000000),
    artBg: Color(0xFF2C2C2E),
    glass: Color(0xB31C1C1E),
    glassBorder: Color(0x33FFFFFF),
    blobs: [Color(0x2EFF453A), Color(0x1AFFB81C), Color(0x00000000)],
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) => t < 0.5 || other == null ? this : other;
}

extension PaletteContext on BuildContext {
  Palette get palette => Theme.of(this).extension<Palette>() ?? Palette.light;
}

ThemeData buildTheme(Palette p) {
  final scheme = ColorScheme.fromSeed(seedColor: Brand.accent, brightness: p.brightness).copyWith(
    primary: p.primary,
    onPrimary: Colors.white,
    secondary: p.accent,
    tertiary: p.info,
    surface: p.surface,
    onSurface: p.text,
    error: p.danger,
  );
  return ThemeData(
    fontFamily: 'Poppins',
    brightness: p.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.divider,
    textTheme: ThemeData(brightness: p.brightness).textTheme.apply(fontFamily: 'Poppins', bodyColor: p.text, displayColor: p.text),
    textSelectionTheme: TextSelectionThemeData(cursorColor: p.primary, selectionColor: p.primary.withValues(alpha: 0.25), selectionHandleColor: p.primary),
    dialogTheme: DialogThemeData(backgroundColor: p.surface),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    cupertinoOverrideTheme: CupertinoThemeData(primaryColor: p.primary, brightness: p.brightness),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
    }),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.isDark ? const Color(0xFF2C2C2E) : const Color(0xF21C1C1E),
      contentTextStyle: const TextStyle(fontFamily: 'Poppins', fontSize: 14, color: Colors.white),
      actionTextColor: Brand.amber,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
    ),
    extensions: [p],
  );
}

/// A CSS-style linear gradient: [angle] works like `linear-gradient(<angle>deg, …)`.
LinearGradient cssGradient(List<Color> colors, {double angle = 135, List<double>? stops}) {
  final rad = angle * pi / 180;
  final end = Alignment(sin(rad), -cos(rad));
  return LinearGradient(colors: colors, stops: stops, begin: -end, end: end);
}

/// Primary buttons: chili red warming into orange, like a jeepney's paint job.
const brandColors = [Color(0xFFFF8A2B), Brand.accent];

final brandGradient = cssGradient(brandColors);

Color difficultyColor(String d) => d == 'Beginner'
    ? Brand.green
    : d == 'Intermediate'
        ? Brand.orange
        : KColors.red;

/// Soft, diffuse shadows (small → large) that make glass cards float.
List<BoxShadow> shadow(int level, [Color color = const Color(0xFF2A2340)]) {
  final (h, r, o) = switch (level) {
    1 => (2.0, 10.0, 0.04),
    2 => (6.0, 20.0, 0.06),
    3 => (10.0, 30.0, 0.09),
    _ => (16.0, 40.0, 0.14),
  };
  return [BoxShadow(color: color.withValues(alpha: o), offset: Offset(0, h), blurRadius: r)];
}

// White text on dark or photo backgrounds, kept bright enough to read easily
const white70 = Color(0xEBFFFFFF);
const white60 = Color(0xDEFFFFFF);
const white50 = Color(0xD1FFFFFF);

/// Text style shorthand. Without [color] the text takes the theme's text colour.
TextStyle ts(double size, {FontWeight weight = FontWeight.w400, Color? color, double? height, double? spacing, FontStyle? style, TextDecoration? decoration}) =>
    TextStyle(fontSize: typeScale(size), fontWeight: weight, color: color, height: height, letterSpacing: spacing, fontStyle: style, decoration: decoration);

/// One mobile type scale for the whole app, so the same kind of text is the same size on every
/// screen. Any size asked for snaps to the nearest step:
///   10 tiny label · 11 caption · 12 secondary · 13 label · 14 body · 16 card/sheet title
///   18 screen subtitle · 20 section title · 24 page title · 28 hero · 32 display
double typeScale(double size) => switch (size) {
      <= 10.5 => 10,
      <= 11.5 => 11,
      <= 12.5 => 12,
      <= 13.5 => 13,
      <= 15 => 14,
      <= 17 => 16,
      <= 20 => 18,
      <= 23 => 20,
      <= 28 => 24,
      <= 34 => 28,
      _ => 32,
    };
