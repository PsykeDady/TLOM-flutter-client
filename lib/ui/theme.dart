import 'package:material_ui/material_ui.dart';

/// Design tokens of the game shell. 1rem = 16 logical pixels.
abstract final class TlomColors {
  static const background = Color(0xFF191A2A);
  static const surface = Color(0xFF252638);
  static const surfaceElevated = Color(0xFF303247);
  static const foreground = Color(0xFFF8F8F2);
  static const muted = Color(0xFFB7B5C8);
  static const primary = Color(0xFFBD93F9);
  static const accent = Color(0xFFFF79C6);
  static const cyan = Color(0xFF8BE9FD);
  static const success = Color(0xFF50FA7B);
  static const warning = Color(0xFFF1FA8C);
  static const danger = Color(0xFFFF5555);
  static const border = Color(0xFF4A4C67);
  static const onPrimary = Color(0xFF1D1628);
  static const track = Color(0xFF171827);
  static const selected = Color(0xFF3B3655);
  static const typeBadge = Color(0xFF393450);
  static const rewardBadge = Color(0xFF343344);
  static const notice = Color(0xFF203B34);
  static const noticeWarning = Color(0xFF423D27);
  static const topbar = Color(0xF8252638);
}

abstract final class Space {
  static const s1 = 4.0;
  static const s2 = 8.0;
  static const s3 = 12.0;
  static const s4 = 16.0;
  static const s5 = 24.0;
  static const s6 = 32.0;
}

abstract final class Radii {
  static const sm = Radius.circular(6);
  static const md = Radius.circular(8);
  static const lg = Radius.circular(12);
}

/// Breakpoints of the responsive shell:
/// < 48rem phone column, >= 48rem two-column cards, >= 64rem permanent sidebar.
enum ScreenClass {
  mobile,
  tablet,
  desktop;

  static const tabletWidth = 768.0;
  static const desktopWidth = 1024.0;

  static ScreenClass of(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= desktopWidth) return desktop;
    return width >= tabletWidth ? tablet : mobile;
  }
}

/// Serif stack matching the web client (`Georgia, "Times New Roman", serif`) with per-platform fallbacks.
const _fontFallback = [
  'Times New Roman',
  'Noto Serif',
  'DejaVu Serif',
  'Liberation Serif',
  'serif',
];

abstract final class TlomText {
  static const eyebrow = TextStyle(
    color: TlomColors.cyan,
    fontSize: 11.2,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.9,
  );
  static const muted = TextStyle(color: TlomColors.muted);
  static const mutedSmall = TextStyle(color: TlomColors.muted, fontSize: 12.8);
  static const h3 = TextStyle(fontSize: 18.7, fontWeight: FontWeight.w700);
  static const h4 = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);
  static const strong = TextStyle(fontWeight: FontWeight.w700);
}

ThemeData buildTlomTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: TlomColors.primary,
        brightness: Brightness.dark,
      ).copyWith(
        primary: TlomColors.primary,
        onPrimary: TlomColors.onPrimary,
        secondary: TlomColors.accent,
        surface: TlomColors.surface,
        onSurface: TlomColors.foreground,
        error: TlomColors.danger,
        outline: TlomColors.border,
      );
  const inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radii.sm),
    borderSide: BorderSide(color: TlomColors.border),
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: TlomColors.background,
    fontFamily: 'Georgia',
    fontFamilyFallback: _fontFallback,
    dividerColor: TlomColors.border,
    splashFactory: InkSparkle.splashFactory,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: TlomColors.foreground,
      displayColor: TlomColors.foreground,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: TlomColors.background,
      hintStyle: const TextStyle(color: TlomColors.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 13),
      border: inputBorder,
      enabledBorder: inputBorder,
      disabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: TlomColors.cyan, width: 2),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(6),
      thumbColor: WidgetStateProperty.all(TlomColors.border),
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: TlomColors.surfaceElevated,
    ),
    timePickerTheme: const TimePickerThemeData(
      backgroundColor: TlomColors.surfaceElevated,
    ),
    focusColor: TlomColors.cyan.withValues(alpha: 0.18),
  );
}
