import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'colors.dart';
import 'tokens.dart';
import 'typography.dart';

/// Native desktop shells use a denser layout; phone, tablet and web stay at standard density.
bool get useCompactDensity =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Touch-first platforms keep 48dp padded hit targets; compact desktop uses shrink-wrap.
bool get usePaddedTapTargets =>
    kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// Status / navigation bar icons follow the current theme (edge-to-edge, no washed-out dark icons).
SystemUiOverlayStyle systemOverlayFor(Brightness brightness, AppColors colors) {
  final icons = brightness == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: brightness == Brightness.dark ? Brightness.dark : Brightness.light,
    statusBarIconBrightness: icons,
    systemNavigationBarColor: colors.background,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarDividerColor: Colors.transparent,
  );
}

ThemeData buildAppTheme(Brightness brightness) {
  final colors = AppColors.of(brightness);
  final text = buildTextTheme(colors.text);
  RoundedRectangleBorder rounded(double r, [BorderSide side = BorderSide.none]) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: side);
  final focused = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.small),
    borderSide: BorderSide(color: colors.accent, width: 2),
  );
  // Fields are filled, not outlined (Refactoring UI "use fewer borders";
  // Fluent 2 text fields on layers). Focus still draws the 2px accent ring.
  final resting = OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small), borderSide: BorderSide.none);
  // One state-layer recipe for every interactive surface.
  WidgetStateProperty<Color?> overlay([Color? base]) => WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.pressed)) return base?.withValues(alpha: 0.16) ?? colors.pressed;
    if (states.contains(WidgetState.hovered)) return base?.withValues(alpha: 0.08) ?? colors.hover;
    if (states.contains(WidgetState.focused)) return colors.accent.withValues(alpha: 0.14);
    return null;
  });
  final menuShape = rounded(Radii.card, BorderSide(color: colors.stroke));
  final wash = colors.isDark ? const Color(0x12FFFFFF) : const Color(0x0D000000);
  final buttonHeight = useCompactDensity ? Metrics.desktop.control : Metrics.mobile.control;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: FontTokens.family,
    fontFamilyFallback: FontTokens.cjkFallback,
    visualDensity: useCompactDensity ? VisualDensity.compact : VisualDensity.standard,
    materialTapTargetSize: usePaddedTapTargets ? MaterialTapTargetSize.padded : MaterialTapTargetSize.shrinkWrap,
    splashFactory: usePaddedTapTargets ? InkRipple.splashFactory : NoSplash.splashFactory,
    highlightColor: usePaddedTapTargets ? Colors.transparent : colors.pressed,
    hoverColor: colors.hover,
    splashColor: colors.pressed,
    focusColor: colors.accent.withValues(alpha: 0.18),
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: colors.accentFill,
      onPrimary: colors.onAccent,
      primaryContainer: colors.accentContainer,
      onPrimaryContainer: colors.onAccentContainer,
      secondary: colors.accent,
      onSecondary: colors.onAccent,
      secondaryContainer: colors.accentContainer,
      onSecondaryContainer: colors.onAccentContainer,
      error: colors.danger,
      onError: Colors.white,
      surface: colors.background,
      onSurface: colors.text,
      onSurfaceVariant: colors.text2,
      outline: colors.stroke,
      outlineVariant: colors.separator,
      surfaceContainerLowest: colors.background,
      surfaceContainerLow: colors.sidebar,
      surfaceContainer: colors.elevated,
      surfaceContainerHigh: colors.elevated,
      surfaceContainerHighest: colors.fill,
      surfaceTint: Colors.transparent,
      shadow: Colors.black,
      scrim: colors.scrim,
    ),
    scaffoldBackgroundColor: colors.background,
    canvasColor: colors.background,
    textTheme: text,
    iconTheme: IconThemeData(color: colors.text2, size: 20),
    dividerColor: colors.separator,
    dividerTheme: DividerThemeData(color: colors.separator, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.background,
      foregroundColor: colors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: AppText.title.style.copyWith(color: colors.text),
      toolbarHeight: Sizes.bar,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.isDark ? const Color(0xFFF3F3F5) : const Color(0xFF2B2C30),
      contentTextStyle: AppText.body.style.copyWith(
        color: colors.isDark ? const Color(0xFF1B1C1F) : const Color(0xFFF3F3F5),
      ),
      actionTextColor: colors.isDark ? AppColors.light.accent : AppColors.dark.accent,
      elevation: Elevation.level3,
      shape: rounded(Radii.card),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: Elevation.level3,
      shape: rounded(Radii.dialog, BorderSide(color: colors.stroke)),
      titleTextStyle: AppText.headline.style.copyWith(color: colors.text),
      contentTextStyle: AppText.body.style.copyWith(color: colors.text2),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.elevated,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: colors.text3.withValues(alpha: 0.5),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.large))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: Elevation.level3,
      shadowColor: Colors.black.withValues(alpha: 0.4),
      shape: menuShape,
      textStyle: AppText.body.style.copyWith(color: colors.text),
      labelTextStyle: WidgetStatePropertyAll(AppText.body.style.copyWith(color: colors.text)),
      menuPadding: const EdgeInsets.all(Space.xs),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.elevated),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(menuShape),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(Space.xs)),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: rounded(Radii.card, BorderSide(color: colors.stroke)),
    ),
    listTileTheme: ListTileThemeData(
      shape: rounded(Radii.small),
      iconColor: colors.text2,
      titleTextStyle: AppText.body.style.copyWith(color: colors.text),
      subtitleTextStyle: AppText.caption.style.copyWith(color: colors.text3),
      selectedColor: colors.onAccentContainer,
      selectedTileColor: colors.accentContainer,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: rounded(Radii.extraSmall + 1),
      side: BorderSide(color: colors.text3, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.accentFill : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(colors.onAccent),
      overlayColor: overlay(),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.accentFill : colors.text3,
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.accentFill : colors.fill,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.accentFill : colors.text3,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.onAccent : colors.text2,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.fill,
      selectedColor: colors.accentContainer,
      side: BorderSide.none,
      shape: rounded(Radii.pill),
      labelStyle: AppText.caption.style.copyWith(color: colors.text2),
      secondaryLabelStyle: AppText.caption.style.copyWith(color: colors.onAccentContainer),
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        textStyle: WidgetStatePropertyAll(AppText.bodyStrong.style),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? colors.onAccentContainer : colors.text2,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? colors.accentContainer : wash,
        ),
        side: const WidgetStatePropertyAll(BorderSide.none),
        overlayColor: overlay(),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.accent,
      linearTrackColor: colors.fill,
      circularTrackColor: colors.fill,
      linearMinHeight: 4,
      borderRadius: BorderRadius.circular(Radii.pill),
    ),
    scrollbarTheme: ScrollbarThemeData(
      radius: const Radius.circular(Radii.pill),
      thickness: const WidgetStatePropertyAll(6),
      thumbColor: WidgetStatePropertyAll(colors.text3.withValues(alpha: 0.4)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(colors.text2),
        overlayColor: overlay(),
        shape: WidgetStatePropertyAll(rounded(Radii.small)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: colors.accentFill,
        foregroundColor: colors.onAccent,
        disabledBackgroundColor: colors.fill,
        disabledForegroundColor: colors.text3,
        minimumSize: Size(64, buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        shape: rounded(Radii.small),
        textStyle: AppText.bodyStrong.style,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.text,
        // Secondary buttons are a quiet neutral fill (baseWash), never an outlined box.
        side: BorderSide.none,
        backgroundColor: wash,
        minimumSize: Size(64, buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        shape: rounded(Radii.small),
        textStyle: AppText.bodyStrong.style,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.accent,
        minimumSize: Size(64, buttonHeight),
        shape: rounded(Radii.small),
        textStyle: AppText.bodyStrong.style,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.fill,
      hoverColor: colors.hover,
      hintStyle: AppText.body.style.copyWith(color: colors.text3),
      labelStyle: AppText.body.style.copyWith(color: colors.text2),
      prefixIconColor: colors.text3,
      suffixIconColor: colors.text3,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s + 2),
      border: resting,
      enabledBorder: resting,
      disabledBorder: resting,
      focusedBorder: focused,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 400),
      textStyle: AppText.caption.style.copyWith(
        color: colors.isDark ? const Color(0xFF1B1C1F) : const Color(0xFFF3F3F5),
      ),
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
      decoration: BoxDecoration(
        color: colors.isDark ? const Color(0xFFE9E9EC) : const Color(0xFF2B2C30),
        borderRadius: BorderRadius.circular(Radii.extraSmall + 2),
      ),
    ),
  );
}

List<BoxShadow> elevationShadow(bool dark) => [
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.24 : 0.12), blurRadius: 2),
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.28 : 0.14), offset: const Offset(0, 8), blurRadius: 16),
];

/// Content-layer card at rest. Windows 11 draws the card edge with a 1px
/// stroke instead of a key shadow (Fluent 2 elevation, "Platform
/// distinction"), so the shadow here is only a faint ambient (Fluent shadow2
/// ambient 0 0 2px, at a third of its 12% so frosted cards stay airy). The
/// edge comes from [cardStroke]. Dark theme: no shadow, stroke only.
List<BoxShadow> restShadow(bool dark) => dark
    ? const []
    : const [
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.04), blurRadius: 2),
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.04), offset: Offset(0, 1), blurRadius: 3),
      ];

/// Hover lift for a card (Fluent shadow4 shape: 0 0 2px + 0 2px 4px), soft.
List<BoxShadow> hoverShadow(bool dark) => dark
    ? const []
    : const [
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.06), blurRadius: 2),
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.08), offset: Offset(0, 2), blurRadius: 4),
      ];

/// 1px card hairline: WinUI CardStrokeColorDefault (#0F000000, 5.9% black)
/// in light, ControlStrokeColorDefault (#12FFFFFF, 7% white) in dark.
Color cardStroke(bool dark) => dark ? const Color(0x12FFFFFF) : const Color(0x0F000000);

/// Resting card: barely-there ambient plus key shadow (Fluent "shadow4").
List<BoxShadow> cardShadow(bool dark) => [
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.28 : 0.05), blurRadius: 2),
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.24 : 0.06), offset: const Offset(0, 2), blurRadius: 6),
];

/// Floating surfaces (composer, popovers): Fluent "shadow16".
List<BoxShadow> floatingShadow(bool dark) => [
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.30 : 0.06), blurRadius: 2),
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.36 : 0.12), offset: const Offset(0, 10), blurRadius: 28),
];
