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
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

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
  final focused = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.small),
    borderSide: BorderSide(color: colors.accent, width: 2),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: FontTokens.family,
    fontFamilyFallback: FontTokens.cjkFallback,
    visualDensity: useCompactDensity ? VisualDensity.compact : VisualDensity.standard,
    materialTapTargetSize: usePaddedTapTargets ? MaterialTapTargetSize.padded : MaterialTapTargetSize.shrinkWrap,
    splashFactory: usePaddedTapTargets ? InkRipple.splashFactory : NoSplash.splashFactory,
    highlightColor: colors.hover,
    hoverColor: colors.hover,
    focusColor: colors.accent.withValues(alpha: 0.18),
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: Colors.white,
      secondary: colors.accent,
      onSecondary: Colors.white,
      error: colors.danger,
      onError: Colors.white,
      surface: colors.background,
      onSurface: colors.text,
      onSurfaceVariant: colors.text2,
      outline: colors.separator,
      surfaceContainerLow: colors.sidebar,
      surfaceContainerHighest: colors.fill,
    ),
    scaffoldBackgroundColor: colors.background,
    textTheme: text,
    iconTheme: IconThemeData(color: colors.text2, size: 20),
    dividerColor: colors.separator,
    dividerTheme: DividerThemeData(color: colors.separator, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.background,
      foregroundColor: colors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: AppText.title.style.copyWith(color: colors.text),
      toolbarHeight: Sizes.bar,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.elevated,
      contentTextStyle: AppText.body.style.copyWith(color: colors.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.elevated,
      elevation: Elevation.level3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.dialog)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, Sizes.input),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.small)),
        textStyle: AppText.bodyStrong.style,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, Sizes.input),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.small)),
        textStyle: AppText.bodyStrong.style,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, Sizes.input),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.small)),
        textStyle: AppText.bodyStrong.style,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.fill,
      hintStyle: AppText.body.style.copyWith(color: colors.text3),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.small),
        borderSide: BorderSide(color: colors.separator),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.small),
        borderSide: BorderSide(color: colors.separator),
      ),
      focusedBorder: focused,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 400),
      textStyle: AppText.caption.style.copyWith(color: colors.text),
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: BorderRadius.circular(Radii.extraSmall),
        boxShadow: elevationShadow(colors.isDark),
      ),
    ),
  );
}

List<BoxShadow> elevationShadow(bool dark) => [
      BoxShadow(
        color: Color.fromRGBO(0, 0, 0, dark ? 0.24 : 0.12),
        blurRadius: 2,
      ),
      BoxShadow(
        color: Color.fromRGBO(0, 0, 0, dark ? 0.28 : 0.14),
        offset: const Offset(0, 8),
        blurRadius: 16,
      ),
    ];
