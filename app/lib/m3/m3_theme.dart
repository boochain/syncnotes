import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../sync/settings_prefs.dart';
import '../theme/typography.dart';
import '../widgets/frost.dart';
import '../widgets/ui.dart';

/// Material 3 Expressive design tokens (Android 16/17 + Google Workspace 2026).
///
/// Hard-constraint guarantees:
/// - Pure Gaussian frosted glass ONLY on non-Windows platforms; Windows ALWAYS
///   uses solid/tinted matte surfaces (zero BackdropFilter, zero WS_EX_LAYERED)
///   to permanently preserve the Windows snow-screen fix.
/// - No liquid glass, refraction, specular distortion, or animated backgrounds.
abstract final class M3Tokens {
  static const double rHero = 28;
  static const double rCard = 24;
  static const double rGroupOuter = 24;
  static const double rGroupInner = 4;
  static const double rControl = 16;
  static const double rChip = 12;
  static const double rPill = 999;
  static const double dockClearance = 116;

  static const double spaceXS = 4;
  static const double spaceS = 8;
  static const double spaceM = 12;
  static const double spaceL = 16;
  static const double spaceXL = 20;
  static const double spaceXXL = 24;
  static const double space3XL = 32;

  static const double railCompact = 80;
  static const double railExpanded = 224;
  static const double desktopBreak = 1080;
  static const double tabletBreak = 640;
  static const double paneRadius = 28;

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static bool isDesktop(BuildContext context) => MediaQuery.sizeOf(context).width >= desktopBreak;
  static bool isTablet(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= tabletBreak && w < desktopBreak;
  }

  static bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < tabletBreak;

  /// Bottom scroll clearance: reserves space for the floating pill dock ONLY on
  /// compact mobile screens; desktop/tablet use a left navigation rail/sidebar.
  static double pageBottomPadding(BuildContext context) =>
      isCompact(context) ? dockClearance : 32;

  /// True only when real BackdropFilter Gaussian blur is allowed and safe.
  /// ALWAYS false on native Windows to preserve the snow-screen fix, and also
  /// honors reduced-motion, FrostSurface.envDisabled, and FrostPauseScope.
  static bool allowBlur(BuildContext context, {bool enabled = true}) {
    final windows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    if (windows) return false;
    return frostUsesBlur(
      enableBlur: enabled && !FrostPauseScope.of(context),
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      envDisabled: FrostSurface.envDisabled,
      web: false,
      windows: windows,
      sigma: 24,
    );
  }
}

/// Official Material 3 Expressive (M3E) spring-driven motion curves.
abstract final class M3EMotion {
  /// Spatial spring curve for shape morphing, rail expansion, and pill transitions.
  static const Curve spatial = Cubic(0.38, 1.21, 0.22, 1.0);

  /// Effects curve for color, surface tint, and opacity transitions (zero overshoot).
  static const Curve effects = Cubic(0.34, 0.80, 0.34, 1.0);

  static const Duration spatialDuration = Duration(milliseconds: 280);
  static const Duration effectsDuration = Duration(milliseconds: 180);

  static Duration duration(BuildContext context, Duration base) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;
}

Color m3SeedColor(M3SeedPalette palette) => switch (palette) {
  M3SeedPalette.googleBlue => const Color(0xFF505D8C),
  M3SeedPalette.sageGreen => const Color(0xFF1E8E3E),
  M3SeedPalette.indigo => const Color(0xFF4F46E5),
  M3SeedPalette.terracotta => const Color(0xFFC2593F),
  M3SeedPalette.graphite => const Color(0xFF5F6368),
};

String m3SeedLabel(M3SeedPalette palette) => switch (palette) {
  M3SeedPalette.googleBlue => tr('钴蓝靛青', 'Cobalt Indigo'),
  M3SeedPalette.sageGreen => tr('鼠尾草绿', 'Sage Green'),
  M3SeedPalette.indigo => tr('星夜靛紫', 'Indigo'),
  M3SeedPalette.terracotta => tr('暖陶红', 'Terracotta'),
  M3SeedPalette.graphite => tr('石墨灰', 'Graphite'),
};

/// Inherited config for M3 Expressive runtime options (frosted toggle, seed).
class M3ConfigScope extends InheritedWidget {
  const M3ConfigScope({
    super.key,
    required this.frostedEnabled,
    required this.seed,
    required super.child,
  });

  final bool frostedEnabled;
  final M3SeedPalette seed;

  static M3ConfigScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<M3ConfigScope>();

  static bool frostedOf(BuildContext context) => maybeOf(context)?.frostedEnabled ?? true;

  @override
  bool updateShouldNotify(M3ConfigScope oldWidget) =>
      oldWidget.frostedEnabled != frostedEnabled || oldWidget.seed != seed;
}

/// Exact Stitch DESIGN.md Cobalt Indigo Expressive ColorSchemes (Light & Dark).
const _stitchLightScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF505D8C),
  onPrimary: Color(0xFFFAF8FF),
  primaryContainer: Color(0xFFBBC7FD),
  onPrimaryContainer: Color(0xFF33406D),
  secondary: Color(0xFF5A5E72),
  onSecondary: Color(0xFFFAF8FF),
  secondaryContainer: Color(0xFFDEE1F9),
  onSecondaryContainer: Color(0xFF4D5164),
  tertiary: Color(0xFF6E567E),
  onTertiary: Color(0xFFFFF6FD),
  tertiaryContainer: Color(0xFFEBCCFC),
  onTertiaryContainer: Color(0xFF594268),
  error: Color(0xFFA8364B),
  onError: Color(0xFFFFF7F7),
  errorContainer: Color(0xFFFCD8DE),
  onErrorContainer: Color(0xFF6E0523),
  surface: Color(0xFFFBF8FE),
  onSurface: Color(0xFF30323B),
  surfaceDim: Color(0xFFD9D9E4),
  surfaceBright: Color(0xFFFBF8FE),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFF4F3FB),
  surfaceContainer: Color(0xFFEEEDF6),
  surfaceContainerHigh: Color(0xFFE8E7F1),
  surfaceContainerHighest: Color(0xFFE2E1ED),
  onSurfaceVariant: Color(0xFF5D5E68),
  outline: Color(0xFF797A84),
  outlineVariant: Color(0xFFB1B1BC),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  inverseSurface: Color(0xFF0D0E12),
  onInverseSurface: Color(0xFFE5E4F0),
  inversePrimary: Color(0xFFBBC7FD),
);

const _stitchDarkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFFBCC5EE),
  onPrimary: Color(0xFF353F61),
  primaryContainer: Color(0xFF485174),
  onPrimaryContainer: Color(0xFFDDE2FF),
  secondary: Color(0xFFC2C5DD),
  onSecondary: Color(0xFF3B3F52),
  secondaryContainer: Color(0xFF363B4D),
  onSecondaryContainer: Color(0xFFBABED5),
  tertiary: Color(0xFFE5C4FA),
  onTertiary: Color(0xFF4B355B),
  tertiaryContainer: Color(0xFF553E64),
  onTertiaryContainer: Color(0xFFF4DDFF),
  error: Color(0xFFF97386),
  onError: Color(0xFF490013),
  errorContainer: Color(0xFF871C34),
  onErrorContainer: Color(0xFFFFD9DE),
  surface: Color(0xFF0D0E12),
  onSurface: Color(0xFFE5E4F0),
  surfaceDim: Color(0xFF0D0E12),
  surfaceBright: Color(0xFF2A2C34),
  surfaceContainerLowest: Color(0xFF000000),
  surfaceContainerLow: Color(0xFF121318),
  surfaceContainer: Color(0xFF181920),
  surfaceContainerHigh: Color(0xFF1E1F26),
  surfaceContainerHighest: Color(0xFF24252E),
  onSurfaceVariant: Color(0xFFAAAAB5),
  outline: Color(0xFF74757F),
  outlineVariant: Color(0xFF464750),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  inverseSurface: Color(0xFFFBF8FE),
  onInverseSurface: Color(0xFF30323B),
  inversePrimary: Color(0xFF545D82),
);

/// Builds the full Material 3 Expressive [ThemeData] grounded in Stitch DESIGN.md.
ThemeData buildM3ExpressiveTheme(
  Brightness brightness, {
  M3SeedPalette seed = M3SeedPalette.googleBlue,
}) {
  final isDark = brightness == Brightness.dark;
  final scheme = seed == M3SeedPalette.googleBlue
      ? (isDark ? _stitchDarkScheme : _stitchLightScheme)
      : ColorScheme.fromSeed(
          seedColor: m3SeedColor(seed),
          brightness: brightness,
          dynamicSchemeVariant: seed == M3SeedPalette.graphite
              ? DynamicSchemeVariant.neutral
              : DynamicSchemeVariant.tonalSpot,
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

  // Stitch DESIGN.md typography with 12px legibility floor.
  final textTheme = TextTheme(
    displaySmall: ts(34, FontWeight.w600, 1.22, ls: -0.35),
    headlineLarge: ts(30, FontWeight.w600, 1.25, ls: -0.25),
    headlineMedium: ts(24, FontWeight.w600, 1.30, ls: -0.15),
    headlineSmall: ts(20, FontWeight.w600, 1.35),
    titleLarge: ts(18, FontWeight.w600, 1.38),
    titleMedium: ts(16, FontWeight.w600, 1.40, ls: 0.1),
    titleSmall: ts(14, FontWeight.w600, 1.40, ls: 0.1),
    bodyLarge: ts(15.5, FontWeight.w400, 1.55),
    bodyMedium: ts(14, FontWeight.w400, 1.50, ls: 0.1),
    bodySmall: ts(12.5, FontWeight.w400, 1.45, ls: 0.15),
    labelLarge: ts(14, FontWeight.w500, 1.30, ls: 0.1),
    labelMedium: ts(12.5, FontWeight.w500, 1.28, ls: 0.2),
    labelSmall: ts(12, FontWeight.w500, 1.20, ls: 0.25),
  ).apply(
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );

  final pillShape = const StadiumBorder();
  final btnLabel = ts(14, FontWeight.w600, 1.20);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: fontFamily,
    fontFamilyFallback: fallback,
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: scheme.surface,
    textTheme: textTheme,
    visualDensity: VisualDensity.standard,
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.55),
      thickness: 1,
      space: 1,
    ),
    iconTheme: IconThemeData(size: 22, color: scheme.onSurfaceVariant),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge?.copyWith(color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      color: isDark ? scheme.surfaceContainer : scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(M3Tokens.rCard),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: pillShape,
        minimumSize: const Size(0, 40),
        padding: FontTokens.buttonOpticalPadding(18),
        textStyle: btnLabel,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pillShape,
        minimumSize: const Size(0, 40),
        padding: FontTokens.buttonOpticalPadding(16),
        side: BorderSide(color: scheme.outlineVariant),
        textStyle: btnLabel,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: pillShape,
        minimumSize: const Size(0, 38),
        padding: FontTokens.buttonOpticalPadding(14),
        textStyle: btnLabel,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        textStyle: WidgetStatePropertyAll(ts(13.5, FontWeight.w600, 1.15)),
        padding: WidgetStatePropertyAll(FontTokens.buttonOpticalPadding(14)),
        side: WidgetStatePropertyAll(
          BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        ),
        shape: WidgetStatePropertyAll(pillShape),
        visualDensity: VisualDensity.compact,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: scheme.secondaryContainer,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(M3Tokens.rChip)),
      labelStyle: ts(13, FontWeight.w500, 1.15).copyWith(color: scheme.onSurfaceVariant),
      secondaryLabelStyle: ts(13, FontWeight.w600, 1.15).copyWith(color: scheme.onSecondaryContainer),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      elevation: 1,
      focusElevation: 2,
      hoverElevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerHigh.withValues(alpha: 0.72),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(M3Tokens.rControl),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(M3Tokens.rControl),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(M3Tokens.rControl),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(M3Tokens.rControl),
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(M3Tokens.rControl),
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
      hintStyle: ts(14, FontWeight.w400, 1.4).copyWith(
        color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
      ),
      labelStyle: ts(14, FontWeight.w500, 1.25).copyWith(color: scheme.onSurfaceVariant),
      floatingLabelStyle: ts(12.5, FontWeight.w500, 1.2).copyWith(color: scheme.primary),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(M3Tokens.rHero)),
      titleTextStyle: textTheme.headlineSmall?.copyWith(color: scheme.onSurface),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: isDark ? scheme.surfaceContainer : scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: scheme.outlineVariant,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(M3Tokens.rHero)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      textStyle: textTheme.bodyMedium,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: scheme.onInverseSurface),
      actionTextColor: scheme.inversePrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(M3Tokens.rControl)),
      elevation: 4,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(10),
      ),
      textStyle: textTheme.bodySmall?.copyWith(color: scheme.onInverseSurface),
      waitDuration: const Duration(milliseconds: 450),
    ),
    switchTheme: SwitchThemeData(
      thumbIcon: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const Icon(Icons.check_rounded, size: 14);
        }
        return null;
      }),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: scheme.surfaceContainerHighest,
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(M3Tokens.rControl)),
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: scheme.onSurface),
      subtitleTextStyle: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
    ),
  );
}

SystemUiOverlayStyle m3SystemOverlayFor(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  );
}
