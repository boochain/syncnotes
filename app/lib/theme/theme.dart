import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'colors.dart';
import 'tokens.dart';
import 'typography.dart';

/// Desktop platforms (both native and desktop web browsers) use compact pointer
/// density; touch phones/tablets stay at mobile ergonomic proportions.
bool get useCompactDensity =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Touch-first platforms keep generous hit targets; desktop pointer uses shrink-wrap.
bool get usePaddedTapTargets =>
    defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// Status / navigation bar icons follow the current theme.
SystemUiOverlayStyle systemOverlayFor(Brightness brightness, AppColors colors) {
  final icons = brightness == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: brightness == Brightness.dark ? Brightness.dark : Brightness.light,
    statusBarIconBrightness: icons,
    systemNavigationBarColor: colors.canvas,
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
  final resting = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.small),
    borderSide: BorderSide.none,
  );
  WidgetStateProperty<Color?> overlay([Color? base]) => WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.pressed)) return base?.withValues(alpha: 0.16) ?? colors.pressed;
    if (states.contains(WidgetState.hovered)) return base?.withValues(alpha: 0.08) ?? colors.hover;
    if (states.contains(WidgetState.focused)) return colors.accent.withValues(alpha: 0.14);
    return null;
  });
  final menuShape = rounded(Radii.card, BorderSide(color: cardStroke(colors.isDark)));
  final wash = colors.isDark ? const Color(0x14FFFFFF) : const Color(0x0D000000);
  final buttonHeight = useCompactDensity ? Metrics.desktop.control : Metrics.mobile.control;
  final buttonTextStyle = AppText.bodyStrong.buttonStyle.copyWith(fontSize: useCompactDensity ? 13 : 13.5);
  final buttonIconSize = useCompactDensity ? 15.0 : 16.0;
  final buttonPadH = useCompactDensity ? 12.0 : 14.0;
  final textButtonPadH = useCompactDensity ? 8.0 : 10.0;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: FontTokens.family,
    fontFamilyFallback: FontTokens.activeFallback,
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
      surfaceContainerLow: colors.canvas,
      surfaceContainer: colors.elevated,
      surfaceContainerHigh: colors.elevated,
      surfaceContainerHighest: colors.fill,
      surfaceTint: Colors.transparent,
      shadow: Colors.black,
      scrim: colors.scrim,
    ),
    scaffoldBackgroundColor: colors.canvas,
    canvasColor: colors.background,
    textTheme: text,
    iconTheme: IconThemeData(color: colors.text2, size: 20),
    dividerColor: colors.separator,
    dividerTheme: DividerThemeData(color: colors.separator, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.canvas,
      foregroundColor: colors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: AppText.title.style.copyWith(color: colors.text),
      toolbarHeight: Sizes.bar,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F),
      contentTextStyle: AppText.body.style.copyWith(
        color: colors.isDark ? const Color(0xFF1D1D1F) : const Color(0xFFF5F5F7),
      ),
      actionTextColor: colors.isDark ? AppColors.light.accent : AppColors.dark.accent,
      elevation: Elevation.level3,
      shape: rounded(Radii.card),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: Elevation.level3,
      shape: rounded(Radii.dialog, BorderSide(color: cardStroke(colors.isDark))),
      titleTextStyle: AppText.headline.style.copyWith(color: colors.text),
      contentTextStyle: AppText.body.style.copyWith(color: colors.text2),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.elevated,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: colors.text3.withValues(alpha: 0.45),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.large))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: Elevation.level3,
      shadowColor: Colors.black.withValues(alpha: colors.isDark ? 0.5 : 0.22),
      shape: menuShape,
      textStyle: AppText.body.buttonStyle.copyWith(color: colors.text),
      labelTextStyle: WidgetStatePropertyAll(AppText.body.buttonStyle.copyWith(color: colors.text)),
      menuPadding: const EdgeInsets.all(Space.xs + 2),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.elevated),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(menuShape),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(Space.xs + 2)),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: rounded(Radii.card, BorderSide(color: cardStroke(colors.isDark))),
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
      shape: rounded(Radii.extraSmall + 2),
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
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.accentFill : colors.fill,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.accentFill : colors.separator,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? colors.onAccent : (colors.isDark ? colors.text2 : Colors.white),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.isDark ? colors.elevated : colors.fill,
      selectedColor: colors.accentContainer,
      showCheckmark: false,
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return BorderSide(color: colors.accent.withValues(alpha: colors.isDark ? 0.34 : 0.28), width: 1);
        }
        return BorderSide(color: colors.separator, width: 0.75);
      }),
      shape: rounded(Radii.small),
      labelStyle: AppText.caption.buttonStyle.copyWith(color: colors.text2, fontSize: 12.5),
      secondaryLabelStyle: AppText.caption.buttonStyle.copyWith(
        color: colors.onAccentContainer,
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
      ),
      padding: FontTokens.buttonOpticalPadding(8),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        alignment: Alignment.center,
        textStyle: WidgetStatePropertyAll(AppText.bodyStrong.buttonStyle),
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
      color: colors.accentFill,
      linearTrackColor: colors.fill,
      circularTrackColor: colors.fill,
      linearMinHeight: 4,
      borderRadius: BorderRadius.circular(Radii.pill),
    ),
    scrollbarTheme: ScrollbarThemeData(
      radius: const Radius.circular(Radii.pill),
      thickness: const WidgetStatePropertyAll(6),
      thumbColor: WidgetStatePropertyAll(colors.text3.withValues(alpha: 0.35)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(colors.text2),
        overlayColor: overlay(),
        shape: WidgetStatePropertyAll(rounded(Radii.small)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        minimumSize: WidgetStatePropertyAll(Size.square(useCompactDensity ? 30 : 38)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        alignment: Alignment.center,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: colors.accentFill,
        foregroundColor: colors.onAccent,
        disabledBackgroundColor: colors.fill,
        disabledForegroundColor: colors.text3,
        minimumSize: Size(0, buttonHeight),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        padding: FontTokens.buttonOpticalPadding(buttonPadH),
        alignment: Alignment.center,
        iconSize: buttonIconSize,
        shape: rounded(Radii.small),
        textStyle: buttonTextStyle,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.text,
        side: BorderSide(color: colors.stroke, width: 1),
        backgroundColor: colors.elevated,
        minimumSize: Size(0, buttonHeight),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        padding: FontTokens.buttonOpticalPadding(buttonPadH),
        alignment: Alignment.center,
        iconSize: buttonIconSize,
        shape: rounded(Radii.small),
        textStyle: buttonTextStyle,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.accent,
        minimumSize: Size(0, useCompactDensity ? 28 : 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        padding: FontTokens.buttonOpticalPadding(textButtonPadH),
        alignment: Alignment.center,
        iconSize: buttonIconSize,
        shape: rounded(Radii.small),
        textStyle: buttonTextStyle,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      isDense: true,
      fillColor: colors.fill,
      hoverColor: colors.hover,
      hintStyle: AppText.body.style.copyWith(color: colors.text3, fontSize: 13.5),
      labelStyle: AppText.body.style.copyWith(color: colors.text2, fontSize: 13.5),
      prefixIconColor: colors.text3,
      suffixIconColor: colors.text3,
      contentPadding: EdgeInsets.symmetric(horizontal: Space.m, vertical: useCompactDensity ? 9 : 11),
      border: resting,
      enabledBorder: resting,
      disabledBorder: resting,
      focusedBorder: focused,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 420),
      textStyle: AppText.caption.style.copyWith(
        color: const Color(0xFFF3F4FA),
        fontSize: 12,
      ),
      padding: const EdgeInsets.symmetric(horizontal: Space.s + 2, vertical: Space.xs + 1),
      decoration: BoxDecoration(
        color: colors.isDark ? const Color(0xFF282B36) : const Color(0xFF1F222C),
        borderRadius: BorderRadius.circular(Radii.small),
        border: colors.isDark ? Border.all(color: const Color(0xFF3A3E4E), width: 0.75) : null,
      ),
    ),
  );
}

List<BoxShadow> elevationShadow(bool dark) => [
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.28 : 0.08), blurRadius: 3),
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.40 : 0.14), offset: const Offset(0, 10), blurRadius: 28),
];

/// Content-layer card at rest: crisp 1px hairline + soft ambient paper lift in
/// light theme; tonal step + 1px hairline in dark theme (Linear dark ladder).
List<BoxShadow> restShadow(bool dark) => dark
    ? const []
    : const [
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.03), blurRadius: 2),
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.045), offset: Offset(0, 2), blurRadius: 6),
      ];

/// Hover lift for interactive cards.
List<BoxShadow> hoverShadow(bool dark) => dark
    ? const [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.24), offset: Offset(0, 3), blurRadius: 10)]
    : const [
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.05), blurRadius: 2),
        BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.085), offset: Offset(0, 4), blurRadius: 12),
      ];

/// 1px card hairline.
Color cardStroke(bool dark) => dark ? const Color(0x12FFFFFF) : const Color(0x0F000000);

/// Resting sticky-note / board card shadow.
List<BoxShadow> cardShadow(bool dark) => [
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.28 : 0.045), blurRadius: 2),
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.26 : 0.07), offset: const Offset(0, 3), blurRadius: 10),
];

/// Floating chrome surfaces (quick-send capsule, popovers, dragged cards).
List<BoxShadow> floatingShadow(bool dark) => [
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.32 : 0.06), blurRadius: 3),
  BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.42 : 0.12), offset: const Offset(0, 10), blurRadius: 28),
];
