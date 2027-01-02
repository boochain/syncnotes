import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../sync/settings_prefs.dart';
import '../theme/typography.dart';
import '../widgets/frost.dart';
import '../widgets/ui.dart';

/// Authentic Apple Human Interface Guidelines (macOS Sequoia + iOS 18) tokens.
///
/// Hard-constraint guarantees:
/// - Pure Gaussian frosted vibrancy ONLY on non-Windows platforms; native Windows
///   ALWAYS renders solid/tinted matte surfaces (zero BackdropFilter, zero
///   WS_EX_LAYERED) to permanently preserve the Windows snow-screen fix.
/// - ZERO liquid glass, refraction, specular distortion, or animated backgrounds.
abstract final class AppleTokens {
  static const double rSheet = 18;
  static const double rCard = 14;
  static const double rGroup = 12;
  static const double rControl = 10;
  static const double rThumb = 7.5;
  static const double rPill = 999;

  static const double sidebarExpanded = 236;
  static const double sidebarCompact = 68;
  static const double desktopBreak = 960;
  static const double tabletBreak = 640;
  static const double toolbarHeight = 52;
  static const double tabBarHeight = 54;

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static bool isDesktop(BuildContext context) => MediaQuery.sizeOf(context).width >= desktopBreak;

  static bool isTablet(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= tabletBreak && w < desktopBreak;
  }

  static bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < tabletBreak;

  static double pageBottomPadding(BuildContext context) =>
      isCompact(context) ? tabBarHeight + MediaQuery.paddingOf(context).bottom + 28 : 32;

  /// True only when Gaussian frosted vibrancy blur is allowed and safe.
  /// ALWAYS false on native Windows to preserve the snow-screen fix.
  static bool allowBlur(BuildContext context, {bool enabled = true}) {
    final windows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    if (windows) return false;
    return frostUsesBlur(
      enableBlur: enabled && !FrostPauseScope.of(context),
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      envDisabled: FrostSurface.envDisabled,
      web: false,
      windows: windows,
      sigma: 26,
    );
  }
}

/// Crisp Apple spring-decelerate motion curves (zero bouncy overshoot).
abstract final class AppleMotion {
  static const Curve easeOut = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration standard = Duration(milliseconds: 240);

  static Duration duration(BuildContext context, Duration base) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;
}

Color appleAccentColor(AppleAccent accent, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return switch (accent) {
    AppleAccent.blue => dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF),
    AppleAccent.indigo => dark ? const Color(0xFF5E5CE6) : const Color(0xFF5856D6),
    AppleAccent.purple => dark ? const Color(0xFFBF5AF2) : const Color(0xFFAF52DE),
    AppleAccent.green => dark ? const Color(0xFF30D158) : const Color(0xFF34C759),
    AppleAccent.orange => dark ? const Color(0xFFFF9F0A) : const Color(0xFFFF9500),
    AppleAccent.graphite => dark ? const Color(0xFF98989D) : const Color(0xFF636366),
  };
}

String appleAccentLabel(AppleAccent accent) => switch (accent) {
  AppleAccent.blue => tr('苹果蓝', 'Blue'),
  AppleAccent.indigo => tr('靛蓝', 'Indigo'),
  AppleAccent.purple => tr('优雅紫', 'Purple'),
  AppleAccent.green => tr('森绿', 'Green'),
  AppleAccent.orange => tr('暖橙', 'Orange'),
  AppleAccent.graphite => tr('石墨灰', 'Graphite'),
};

/// Inherited config for Apple HIG runtime options (frosted vibrancy & accent).
class AppleConfigScope extends InheritedWidget {
  const AppleConfigScope({
    super.key,
    required this.frostedEnabled,
    required this.accent,
    required super.child,
  });

  final bool frostedEnabled;
  final AppleAccent accent;

  static AppleConfigScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppleConfigScope>();

  static bool frostedOf(BuildContext context) => maybeOf(context)?.frostedEnabled ?? true;

  static AppleAccent accentOf(BuildContext context) => maybeOf(context)?.accent ?? AppleAccent.blue;

  @override
  bool updateShouldNotify(AppleConfigScope oldWidget) =>
      oldWidget.frostedEnabled != frostedEnabled || oldWidget.accent != accent;
}

/// Authentic Apple System semantic color palette (macOS Sequoia & iOS 18).
@immutable
class ApplePalette {
  const ApplePalette({
    required this.isDark,
    required this.canvas,
    required this.sidebar,
    required this.card,
    required this.cardSecondary,
    required this.fill,
    required this.fillStrong,
    required this.separator,
    required this.stroke,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.accent,
    required this.accentFill,
    required this.onAccent,
    required this.accentTint,
    required this.red,
    required this.green,
    required this.orange,
    required this.teal,
    required this.indigo,
    required this.hover,
    required this.selected,
  });

  final bool isDark;
  final Color canvas;
  final Color sidebar;
  final Color card;
  final Color cardSecondary;
  final Color fill;
  final Color fillStrong;
  final Color separator;
  final Color stroke;
  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;
  final Color accent;
  final Color accentFill;
  final Color onAccent;
  final Color accentTint;
  final Color red;
  final Color green;
  final Color orange;
  final Color teal;
  final Color indigo;
  final Color hover;
  final Color selected;

  static ApplePalette of(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final accentChoice = AppleConfigScope.accentOf(context);
    return resolve(brightness, accentChoice, compact: AppleTokens.isCompact(context));
  }

  static ApplePalette resolve(
    Brightness brightness,
    AppleAccent accentChoice, {
    bool compact = false,
  }) {
    final dark = brightness == Brightness.dark;
    final accent = appleAccentColor(accentChoice, brightness);
    if (dark) {
      return ApplePalette(
        isDark: true,
        canvas: compact ? const Color(0xFF000000) : const Color(0xFF141416),
        sidebar: const Color(0xFF1C1C1E),
        card: compact ? const Color(0xFF1C1C1E) : const Color(0xFF212124),
        cardSecondary: const Color(0xFF2C2C2E),
        fill: const Color(0x3D767680), // 24% systemFill dark
        fillStrong: const Color(0x52767680),
        separator: const Color(0x75545458),
        stroke: const Color(0x28FFFFFF),
        label: const Color(0xFFFFFFFF),
        secondaryLabel: const Color(0xB3EBEBF5),
        tertiaryLabel: const Color(0x7AEBEBF5),
        accent: accent,
        accentFill: accent,
        onAccent: const Color(0xFFFFFFFF),
        accentTint: accent.withValues(alpha: 0.18),
        red: const Color(0xFFFF453A),
        green: const Color(0xFF30D158),
        orange: const Color(0xFFFF9F0A),
        teal: const Color(0xFF40C8E0),
        indigo: const Color(0xFF5E5CE6),
        hover: const Color(0x0FFFFFFF),
        selected: accent.withValues(alpha: 0.22),
      );
    }
    return ApplePalette(
      isDark: false,
      canvas: const Color(0xFFF2F2F7),
      sidebar: const Color(0xFFF5F5F7),
      card: const Color(0xFFFFFFFF),
      cardSecondary: const Color(0xFFF7F7FA),
      fill: const Color(0x1E767680), // 12% systemFill light
      fillStrong: const Color(0x2E767680),
      separator: const Color(0x2B3C3C43),
      stroke: const Color(0x18000000),
      label: const Color(0xFF1C1C1E),
      secondaryLabel: const Color(0xB33C3C43),
      tertiaryLabel: const Color(0x803C3C43),
      accent: accent,
      accentFill: accent,
      onAccent: const Color(0xFFFFFFFF),
      accentTint: accent.withValues(alpha: 0.12),
      red: const Color(0xFFFF3B30),
      green: const Color(0xFF34C759),
      orange: const Color(0xFFFF9500),
      teal: const Color(0xFF30B0C7),
      indigo: const Color(0xFF5856D6),
      hover: const Color(0x0A000000),
      selected: accent.withValues(alpha: 0.13),
    );
  }
}

/// Builds the full Apple HIG [ThemeData] paired with Cupertino transitions,
/// Apple system colors, and strict optically centered typography.
ThemeData buildAppleTheme(
  Brightness brightness, {
  AppleAccent accent = AppleAccent.blue,
}) {
  final pal = ApplePalette.resolve(brightness, accent);
  final dark = pal.isDark;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: pal.accent,
    onPrimary: pal.onAccent,
    primaryContainer: pal.accentTint,
    onPrimaryContainer: pal.accent,
    secondary: pal.indigo,
    onSecondary: Colors.white,
    secondaryContainer: pal.fill,
    onSecondaryContainer: pal.label,
    tertiary: pal.orange,
    onTertiary: Colors.white,
    tertiaryContainer: pal.orange.withValues(alpha: dark ? 0.22 : 0.14),
    onTertiaryContainer: pal.orange,
    error: pal.red,
    onError: Colors.white,
    errorContainer: pal.red.withValues(alpha: dark ? 0.22 : 0.12),
    onErrorContainer: pal.red,
    surface: pal.canvas,
    onSurface: pal.label,
    surfaceDim: pal.canvas,
    surfaceBright: pal.card,
    surfaceContainerLowest: pal.card,
    surfaceContainerLow: pal.canvas,
    surfaceContainer: pal.card,
    surfaceContainerHigh: pal.cardSecondary,
    surfaceContainerHighest: dark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA),
    onSurfaceVariant: pal.secondaryLabel,
    outline: pal.tertiaryLabel,
    outlineVariant: pal.separator,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: dark ? const Color(0xFFF2F2F7) : const Color(0xFF1C1C1E),
    onInverseSurface: dark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF),
    inversePrimary: pal.accent,
  );

  final fontFamily = FontTokens.family;
  final fallback = FontTokens.activeFallback;
  TextStyle ts(double size, FontWeight weight, double height, {double ls = 0}) => TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fallback,
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: ls,
    leadingDistribution: TextLeadingDistribution.even,
  );

  final textTheme = TextTheme(
    displaySmall: ts(30, FontWeight.w700, 1.20, ls: -0.45),
    headlineLarge: ts(28, FontWeight.w700, 1.22, ls: -0.40),
    headlineMedium: ts(22, FontWeight.w700, 1.26, ls: -0.30),
    headlineSmall: ts(19, FontWeight.w600, 1.30, ls: -0.20),
    titleLarge: ts(17, FontWeight.w600, 1.32, ls: -0.15),
    titleMedium: ts(15.5, FontWeight.w600, 1.36, ls: -0.10),
    titleSmall: ts(14, FontWeight.w600, 1.36),
    bodyLarge: ts(15, FontWeight.w400, 1.48),
    bodyMedium: ts(14, FontWeight.w400, 1.46),
    bodySmall: ts(12.5, FontWeight.w400, 1.42),
    labelLarge: ts(14, FontWeight.w500, 1.25),
    labelMedium: ts(12.5, FontWeight.w500, 1.22),
    labelSmall: ts(12, FontWeight.w500, 1.20),
  ).apply(
    bodyColor: pal.label,
    displayColor: pal.label,
  );

  final btnShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppleTokens.rControl),
  );
  final btnText = ts(14, FontWeight.w500, 1.20);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: fontFamily,
    fontFamilyFallback: fallback,
    scaffoldBackgroundColor: pal.canvas,
    canvasColor: pal.canvas,
    textTheme: textTheme,
    splashFactory: NoSplash.splashFactory,
    highlightColor: pal.hover,
    hoverColor: pal.hover,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      },
    ),
    cupertinoOverrideTheme: CupertinoThemeData(
      brightness: brightness,
      primaryColor: pal.accent,
      scaffoldBackgroundColor: pal.canvas,
      barBackgroundColor: pal.sidebar,
    ),
    dividerTheme: DividerThemeData(
      color: pal.separator,
      thickness: 0.5,
      space: 0.5,
    ),
    iconTheme: IconThemeData(size: 20, color: pal.secondaryLabel),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: pal.label,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: textTheme.titleLarge?.copyWith(color: pal.label),
    ),
    cardTheme: CardThemeData(
      color: pal.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppleTokens.rCard),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: btnShape,
        minimumSize: const Size(0, 36),
        padding: FontTokens.buttonOpticalPadding(16),
        textStyle: btnText,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: btnShape,
        minimumSize: const Size(0, 36),
        padding: FontTokens.buttonOpticalPadding(14),
        side: BorderSide(color: pal.separator, width: 0.75),
        textStyle: btnText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: btnShape,
        minimumSize: const Size(0, 34),
        padding: FontTokens.buttonOpticalPadding(12),
        textStyle: btnText,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: pal.fill,
      selectedColor: pal.accentTint,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppleTokens.rControl)),
      labelStyle: ts(13, FontWeight.w500, 1.15).copyWith(color: pal.secondaryLabel),
      secondaryLabelStyle: ts(13, FontWeight.w600, 1.15).copyWith(color: pal.accent),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: pal.fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppleTokens.rControl),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppleTokens.rControl),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppleTokens.rControl),
        borderSide: BorderSide(color: pal.accent, width: 1.75),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppleTokens.rControl),
        borderSide: BorderSide(color: pal.red, width: 1.25),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppleTokens.rControl),
        borderSide: BorderSide(color: pal.red, width: 1.75),
      ),
      hintStyle: ts(14, FontWeight.w400, 1.35).copyWith(color: pal.tertiaryLabel),
      labelStyle: ts(13.5, FontWeight.w500, 1.25).copyWith(color: pal.secondaryLabel),
      floatingLabelStyle: ts(12, FontWeight.w500, 1.2).copyWith(color: pal.accent),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: pal.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppleTokens.rSheet),
        side: BorderSide(color: pal.stroke, width: 0.5),
      ),
      titleTextStyle: textTheme.titleLarge?.copyWith(color: pal.label),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: pal.secondaryLabel),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: pal.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: pal.separator,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppleTokens.rSheet)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: pal.card,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: pal.stroke, width: 0.5),
      ),
      textStyle: textTheme.bodyMedium,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 76),
      backgroundColor: dark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
      actionTextColor: const Color(0xFF0A84FF),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 4,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: textTheme.bodySmall?.copyWith(color: Colors.white),
      waitDuration: const Duration(milliseconds: 450),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? pal.green : pal.fillStrong,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: pal.accent,
      linearTrackColor: pal.fill,
      circularTrackColor: pal.fill,
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppleTokens.rControl)),
      iconColor: pal.secondaryLabel,
      titleTextStyle: textTheme.bodyLarge?.copyWith(color: pal.label),
      subtitleTextStyle: textTheme.bodySmall?.copyWith(color: pal.secondaryLabel),
    ),
  );
}

SystemUiOverlayStyle appleSystemOverlayFor(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  );
}
