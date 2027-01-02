import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../theme/typography.dart';
import '../widgets/frost.dart';
import '../widgets/ui.dart';

/// Refined visual language skins sharing ONE mature, release-grade product
/// architecture (Master-Detail desktop + clean 4-tab mobile, zero legacy boxes).
enum StudioStyle { minimal, apple, material }

String studioStyleWire(StudioStyle s) => s.name;

StudioStyle studioStyleFromWire(String? raw) => switch (raw) {
  'apple' => StudioStyle.apple,
  'material' => StudioStyle.material,
  _ => StudioStyle.minimal,
};

String studioStyleLabel(StudioStyle s) => switch (s) {
  StudioStyle.minimal => tr('极简原研', 'Minimal'),
  StudioStyle.apple => tr('Apple 原生', 'Apple'),
  StudioStyle.material => tr('Material 3', 'Material 3'),
};

String studioStyleDesc(StudioStyle s) => switch (s) {
  StudioStyle.minimal => tr('Linear × Things 3 冷静单色细线，克制高密度', 'Linear × Things 3 monochrome hairline restraint'),
  StudioStyle.apple => tr('macOS × Apple Notes 清澈中性色与苹果蓝强调', 'macOS × Apple Notes crisp native neutrals & blue'),
  StudioStyle.material => tr('Google Workspace 柔和色调层次与圆润控件', 'Google Workspace soft tonal surfaces & rounded pills'),
};

/// Curated single-accent choices (never rainbow sticker clutter).
enum StudioAccent { blue, indigo, emerald, amber, rose, graphite }

String studioAccentWire(StudioAccent a) => a.name;

StudioAccent studioAccentFromWire(String? raw) {
  for (final v in StudioAccent.values) {
    if (v.name == raw) return v;
  }
  return StudioAccent.blue;
}

String studioAccentLabel(StudioAccent a) => switch (a) {
  StudioAccent.blue => tr('钴蓝', 'Blue'),
  StudioAccent.indigo => tr('靛蓝', 'Indigo'),
  StudioAccent.emerald => tr('松绿', 'Emerald'),
  StudioAccent.amber => tr('琥珀', 'Amber'),
  StudioAccent.rose => tr('绯红', 'Rose'),
  StudioAccent.graphite => tr('石墨', 'Graphite'),
};

Color studioAccentColor(StudioAccent accent, StudioStyle style, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return switch (accent) {
    StudioAccent.blue => switch (style) {
      StudioStyle.apple => dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF),
      StudioStyle.material => dark ? const Color(0xFF8BA8FF) : const Color(0xFF3B5CCC),
      StudioStyle.minimal => dark ? const Color(0xFF4D8DFF) : const Color(0xFF2563EB),
    },
    StudioAccent.indigo => dark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
    StudioAccent.emerald => dark ? const Color(0xFF34D399) : const Color(0xFF059669),
    StudioAccent.amber => dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
    StudioAccent.rose => dark ? const Color(0xFFFB7185) : const Color(0xFFE11D48),
    StudioAccent.graphite => dark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B),
  };
}

/// Layout geometry & hard-constraint tokens for SyncNotes Studio.
abstract final class StudioTokens {
  static const double desktopBreak = 960;
  static const double tabletBreak = 640;
  static const double splitDetailBreak = 860;

  static const double sidebarExpanded = 224;
  static const double sidebarCompact = 60;
  static const double masterListWidth = 316;
  static const double inspectorWidth = 340;
  static const double headerHeight = 50;
  static const double mobileBarHeight = 50;
  static const double mobileTabHeight = 54;

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static bool isDesktop(BuildContext context) => MediaQuery.sizeOf(context).width >= desktopBreak;
  static bool isTablet(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= tabletBreak && w < desktopBreak;
  }

  static bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < tabletBreak;

  /// Pure Gaussian frosted glass ONLY on non-Windows platforms.
  /// Native Windows ALWAYS returns false (zero BackdropFilter, zero WS_EX_LAYERED)
  /// to permanently preserve the Windows snow-screen fix.
  static bool allowBlur(BuildContext context, {bool enabled = true}) {
    final windows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    if (windows) return false;
    return frostUsesBlur(
      enableBlur: enabled && !FrostPauseScope.of(context),
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      envDisabled: FrostSurface.envDisabled,
      web: false,
      windows: windows,
      sigma: 22,
    );
  }
}

/// Inherited runtime config for the clean-sheet Studio UI.
class StudioConfigScope extends InheritedWidget {
  const StudioConfigScope({
    super.key,
    required this.style,
    required this.accent,
    required this.frostedEnabled,
    required super.child,
  });

  final StudioStyle style;
  final StudioAccent accent;
  final bool frostedEnabled;

  static StudioConfigScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StudioConfigScope>();

  static StudioStyle styleOf(BuildContext context) => maybeOf(context)?.style ?? StudioStyle.minimal;
  static StudioAccent accentOf(BuildContext context) => maybeOf(context)?.accent ?? StudioAccent.blue;
  static bool frostedOf(BuildContext context) => maybeOf(context)?.frostedEnabled ?? true;

  @override
  bool updateShouldNotify(StudioConfigScope oldWidget) =>
      oldWidget.style != style ||
      oldWidget.accent != accent ||
      oldWidget.frostedEnabled != frostedEnabled;
}

/// Monochrome-first semantic surface & ink palette modeled on Linear, Things 3,
/// Apple Notes, Craft, and Google Workspace.
@immutable
class StudioPalette {
  const StudioPalette({
    required this.isDark,
    required this.style,
    required this.canvas,
    required this.sidebar,
    required this.listPane,
    required this.elevated,
    required this.fill,
    required this.hover,
    required this.selected,
    required this.border,
    required this.divider,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.warning,
    required this.controlRadius,
    required this.cardRadius,
    required this.pillButtons,
  });

  final bool isDark;
  final StudioStyle style;
  final Color canvas;
  final Color sidebar;
  final Color listPane;
  final Color elevated;
  final Color fill;
  final Color hover;
  final Color selected;
  final Color border;
  final Color divider;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color danger;
  final Color dangerSoft;
  final Color success;
  final Color warning;
  final double controlRadius;
  final double cardRadius;
  final bool pillButtons;

  static StudioPalette of(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final style = StudioConfigScope.styleOf(context);
    final accent = StudioConfigScope.accentOf(context);
    return resolve(brightness, style: style, accentChoice: accent);
  }

  static StudioPalette resolve(
    Brightness brightness, {
    StudioStyle style = StudioStyle.minimal,
    StudioAccent accentChoice = StudioAccent.blue,
  }) {
    final dark = brightness == Brightness.dark;
    final accent = studioAccentColor(accentChoice, style, brightness);
    final onAccent = accent.computeLuminance() > 0.52 ? const Color(0xFF111215) : const Color(0xFFFFFFFF);
    final controlRadius = switch (style) {
      StudioStyle.minimal => 7.0,
      StudioStyle.apple => 9.0,
      StudioStyle.material => 12.0,
    };
    final cardRadius = switch (style) {
      StudioStyle.minimal => 10.0,
      StudioStyle.apple => 12.0,
      StudioStyle.material => 16.0,
    };
    final pillButtons = style == StudioStyle.material;

    if (dark) {
      final (canvas, sidebar, listPane, elevated, fill, border) = switch (style) {
        StudioStyle.apple => (
          const Color(0xFF1C1C1E),
          const Color(0xFF141416),
          const Color(0xFF18181A),
          const Color(0xFF242427),
          const Color(0xFF2C2C30),
          const Color(0xFF2E2E33),
        ),
        StudioStyle.material => (
          const Color(0xFF12141A),
          const Color(0xFF171A22),
          const Color(0xFF14171F),
          const Color(0xFF1D202A),
          const Color(0xFF242836),
          const Color(0xFF292E3D),
        ),
        StudioStyle.minimal => (
          const Color(0xFF111215),
          const Color(0xFF16171B),
          const Color(0xFF131418),
          const Color(0xFF1A1B20),
          const Color(0xFF21232A),
          const Color(0xFF252730),
        ),
      };
      return StudioPalette(
        isDark: true,
        style: style,
        canvas: canvas,
        sidebar: sidebar,
        listPane: listPane,
        elevated: elevated,
        fill: fill,
        hover: const Color(0x0DFFFFFF),
        selected: accent.withValues(alpha: 0.16),
        border: border,
        divider: border.withValues(alpha: 0.72),
        ink: const Color(0xFFF2F3F7),
        ink2: const Color(0xFFA0A3B1),
        ink3: const Color(0xFF6B6E7B),
        accent: accent,
        onAccent: onAccent,
        accentSoft: accent.withValues(alpha: 0.16),
        danger: const Color(0xFFFF5C5C),
        dangerSoft: const Color(0x29FF5C5C),
        success: const Color(0xFF34D399),
        warning: const Color(0xFFF59E0B),
        controlRadius: controlRadius,
        cardRadius: cardRadius,
        pillButtons: pillButtons,
      );
    }

    final (canvas, sidebar, listPane, elevated, fill, border) = switch (style) {
      StudioStyle.apple => (
        const Color(0xFFFFFFFF),
        const Color(0xFFF4F4F6),
        const Color(0xFFFAFAFC),
        const Color(0xFFFFFFFF),
        const Color(0xFFEFEFF4),
        const Color(0xFFE5E5EA),
      ),
      StudioStyle.material => (
        const Color(0xFFFFFFFF),
        const Color(0xFFF3F5FA),
        const Color(0xFFF8F9FC),
        const Color(0xFFFFFFFF),
        const Color(0xFFECEFF7),
        const Color(0xFFE1E5F0),
      ),
      StudioStyle.minimal => (
        const Color(0xFFFFFFFF),
        const Color(0xFFF7F7F8),
        const Color(0xFFFAFAFB),
        const Color(0xFFFFFFFF),
        const Color(0xFFF0F1F4),
        const Color(0xFFE6E7EC),
      ),
    };
    return StudioPalette(
      isDark: false,
      style: style,
      canvas: canvas,
      sidebar: sidebar,
      listPane: listPane,
      elevated: elevated,
      fill: fill,
      hover: const Color(0x0A111215),
      selected: accent.withValues(alpha: 0.10),
      border: border,
      divider: border.withValues(alpha: 0.85),
      ink: const Color(0xFF14151A),
      ink2: const Color(0xFF5A5D6B),
      ink3: const Color(0xFF8B8E9C),
      accent: accent,
      onAccent: onAccent,
      accentSoft: accent.withValues(alpha: 0.10),
      danger: const Color(0xFFDC2626),
      dangerSoft: const Color(0x16DC2626),
      success: const Color(0xFF16A34A),
      warning: const Color(0xFFD97706),
      controlRadius: controlRadius,
      cardRadius: cardRadius,
      pillButtons: pillButtons,
    );
  }
}

/// Builds the cohesive release-grade [ThemeData] for SyncNotes Studio.
ThemeData buildStudioTheme(
  Brightness brightness, {
  StudioStyle style = StudioStyle.minimal,
  StudioAccent accent = StudioAccent.blue,
}) {
  final p = StudioPalette.resolve(brightness, style: style, accentChoice: accent);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: p.accent,
    onPrimary: p.onAccent,
    primaryContainer: p.accentSoft,
    onPrimaryContainer: p.accent,
    secondary: p.ink2,
    onSecondary: p.canvas,
    secondaryContainer: p.fill,
    onSecondaryContainer: p.ink,
    tertiary: p.warning,
    onTertiary: Colors.white,
    tertiaryContainer: p.warning.withValues(alpha: 0.14),
    onTertiaryContainer: p.warning,
    error: p.danger,
    onError: Colors.white,
    errorContainer: p.dangerSoft,
    onErrorContainer: p.danger,
    surface: p.canvas,
    onSurface: p.ink,
    surfaceDim: p.sidebar,
    surfaceBright: p.elevated,
    surfaceContainerLowest: p.canvas,
    surfaceContainerLow: p.listPane,
    surfaceContainer: p.sidebar,
    surfaceContainerHigh: p.fill,
    surfaceContainerHighest: p.fill,
    onSurfaceVariant: p.ink2,
    outline: p.ink3,
    outlineVariant: p.border,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: p.isDark ? const Color(0xFFF2F3F7) : const Color(0xFF18191F),
    onInverseSurface: p.isDark ? const Color(0xFF14151A) : const Color(0xFFFFFFFF),
    inversePrimary: p.accent,
  );

  final family = FontTokens.family;
  final fallback = FontTokens.activeFallback;
  TextStyle ts(double size, FontWeight weight, double height, {double ls = 0}) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: ls,
    leadingDistribution: TextLeadingDistribution.even,
  );

  final textTheme = TextTheme(
    displaySmall: ts(26, FontWeight.w700, 1.22, ls: -0.4),
    headlineLarge: ts(24, FontWeight.w700, 1.25, ls: -0.35),
    headlineMedium: ts(20, FontWeight.w600, 1.28, ls: -0.25),
    headlineSmall: ts(17, FontWeight.w600, 1.30, ls: -0.15),
    titleLarge: ts(16, FontWeight.w600, 1.32, ls: -0.1),
    titleMedium: ts(14.5, FontWeight.w600, 1.35),
    titleSmall: ts(13.5, FontWeight.w600, 1.35),
    bodyLarge: ts(14.5, FontWeight.w400, 1.50),
    bodyMedium: ts(13.5, FontWeight.w400, 1.48),
    bodySmall: ts(12.5, FontWeight.w400, 1.42),
    labelLarge: ts(13.5, FontWeight.w500, 1.20),
    labelMedium: ts(12.5, FontWeight.w500, 1.20),
    labelSmall: ts(11.5, FontWeight.w500, 1.18),
  ).apply(bodyColor: p.ink, displayColor: p.ink);

  final btnShape = p.pillButtons
      ? const StadiumBorder()
      : RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.controlRadius));
  final btnLabel = ts(13.5, FontWeight.w500, 1.2);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: family,
    fontFamilyFallback: fallback,
    scaffoldBackgroundColor: p.canvas,
    canvasColor: p.canvas,
    textTheme: textTheme,
    splashFactory: style == StudioStyle.material ? InkSparkle.splashFactory : NoSplash.splashFactory,
    hoverColor: p.hover,
    highlightColor: p.hover,
    pageTransitionsTheme: style == StudioStyle.apple
        ? const PageTransitionsTheme(
            builders: {
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.android: CupertinoPageTransitionsBuilder(),
              TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
              TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
            },
          )
        : const PageTransitionsTheme(),
    dividerTheme: DividerThemeData(color: p.divider, thickness: 1, space: 1),
    iconTheme: IconThemeData(size: 18, color: p.ink2),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: btnShape,
        minimumSize: const Size(0, 34),
        padding: FontTokens.buttonOpticalPadding(14),
        textStyle: btnLabel,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: btnShape,
        minimumSize: const Size(0, 34),
        padding: FontTokens.buttonOpticalPadding(13),
        side: BorderSide(color: p.border),
        textStyle: btnLabel,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: btnShape,
        minimumSize: const Size(0, 32),
        padding: FontTokens.buttonOpticalPadding(10),
        textStyle: btnLabel,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.fill,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.controlRadius),
        borderSide: BorderSide(color: p.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.controlRadius),
        borderSide: BorderSide(color: Colors.transparent),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.controlRadius),
        borderSide: BorderSide(color: p.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.controlRadius),
        borderSide: BorderSide(color: p.danger, width: 1.25),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.controlRadius),
        borderSide: BorderSide(color: p.danger, width: 1.5),
      ),
      hintStyle: ts(13.5, FontWeight.w400, 1.35).copyWith(color: p.ink3),
      labelStyle: ts(13, FontWeight.w500, 1.25).copyWith(color: p.ink2),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.cardRadius + 2),
        side: BorderSide(color: p.border),
      ),
      titleTextStyle: textTheme.headlineSmall?.copyWith(color: p.ink),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: p.ink2),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.elevated,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: p.border,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(p.cardRadius + 4)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.cardRadius),
        side: BorderSide(color: p.border),
      ),
      textStyle: textTheme.bodyMedium,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.isDark ? const Color(0xFF272932) : const Color(0xFF18191F),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
      actionTextColor: const Color(0xFF60A5FA),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      elevation: 4,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: p.isDark ? const Color(0xFF272932) : const Color(0xFF18191F),
        borderRadius: BorderRadius.circular(7),
      ),
      textStyle: textTheme.labelSmall?.copyWith(color: Colors.white),
      waitDuration: const Duration(milliseconds: 420),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : p.border,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accent,
      linearTrackColor: p.fill,
      circularTrackColor: p.fill,
    ),
  );
}

SystemUiOverlayStyle studioSystemOverlayFor(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  );
}
