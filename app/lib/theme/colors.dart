import 'package:flutter/material.dart';

import '../apple/apple_theme.dart';
import '../m3/m3_theme.dart';
import '../widgets/wallpaper.dart';

/// Color roles for light and dark, modeled on the v0.8.5 Apple HIG palette
/// fused with Linear's three-step tonal surface ladder:
/// [sidebar] (navigation shell) -> [canvas] (workspace stage) -> [elevated]
/// (floating content cards, composer, menus and dialogs).
///
/// Status colors ([danger], [success], [warning]) strictly represent status.
@immutable
class AppColors {
  const AppColors({
    required this.background,
    required this.canvas,
    required this.sidebar,
    required this.elevated,
    required this.fill,
    required this.separator,
    required this.stroke,
    required this.text,
    required this.text2,
    required this.text3,
    required this.accent,
    required this.accentFill,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.danger,
    required this.success,
    required this.warning,
    required this.hover,
    required this.pressed,
    required this.selected,
    required this.scrim,
  });

  /// Content/paper layer (editors, full-screen reading surfaces, light cards).
  final Color background;

  /// Workspace base stage behind floating content cards (between [sidebar] and [elevated]).
  final Color canvas;

  /// Navigation shell layer behind the sidebar / drawer.
  final Color sidebar;

  /// Floating cards, menus, dialogs, and the quick-send capsule.
  final Color elevated;

  /// Sunken tracks, inputs, neutral pills, and skeletons.
  final Color fill;

  /// Hairline dividers inside a grouped surface or between panes.
  final Color separator;

  /// Hairline border around cards and floating surfaces.
  final Color stroke;

  final Color text;
  final Color text2;
  final Color text3;

  /// Accent for text, active icons and focus rings (clears WCAG AA on [background]).
  final Color accent;

  /// Primary action fill behind white text (v0.8.5 system blue).
  final Color accentFill;
  final Color onAccent;

  /// Low-emphasis accent wash for active pills, today highlights and badges.
  final Color accentContainer;
  final Color onAccentContainer;

  final Color danger;
  final Color success;
  final Color warning;

  /// State layers painted over interactive surfaces.
  final Color hover;
  final Color pressed;
  final Color selected;

  /// Light dimming for partial overlays.
  final Color scrim;

  bool get isDark => background.computeLuminance() < 0.5;

  static const light = AppColors(
    background: Color(0xFFFFFFFF),
    canvas: Color(0xFFF7F8FC),
    sidebar: Color(0xFFF1F3FA),
    elevated: Color(0xFFFFFFFF),
    fill: Color(0xFFECEDF5),
    separator: Color(0xFFE4E6F0),
    stroke: Color(0xFFDCDFE9),
    text: Color(0xFF191B23),
    text2: Color(0xFF4A4E5E),
    // Clears WCAG AA (>= 5.2:1) on both [fill] and [background].
    text3: Color(0xFF5E6275),
    accent: Color(0xFF004AC6),
    accentFill: Color(0xFF2563EB),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFFE9F0FF),
    onAccentContainer: Color(0xFF003B9E),
    danger: Color(0xFFBA1A1A),
    success: Color(0xFF15803D),
    warning: Color(0xFFB45309),
    hover: Color(0x0A191B23), // 4% ink
    pressed: Color(0x14191B23), // 8% ink
    selected: Color(0x0F191B23), // 6% ink
    scrim: Color(0x29000000), // 16% black
  );

  static const dark = AppColors(
    background: Color(0xFF14161F),
    canvas: Color(0xFF11131B),
    sidebar: Color(0xFF0D0F16),
    elevated: Color(0xFF1B1D26),
    fill: Color(0xFF252834),
    separator: Color(0xFF2A2D39),
    stroke: Color(0xFF343746),
    text: Color(0xFFE6E7F0),
    text2: Color(0xFFB4B7C5),
    // Clears WCAG AA (>= 5.6:1) on [elevated] and [background].
    text3: Color(0xFF9A9EAD),
    accent: Color(0xFF85AEFF),
    accentFill: Color(0xFF2563EB),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFF1B2848),
    onAccentContainer: Color(0xFFDAE6FF),
    danger: Color(0xFFFF6B6B),
    success: Color(0xFF4CC38A),
    warning: Color(0xFFF5B544),
    hover: Color(0x0FFFFFFF), // 6% white
    pressed: Color(0x1AFFFFFF), // 10% white
    selected: Color(0x16FFFFFF), // 8.6% white
    scrim: Color(0x52000000), // 32% black
  );

  static AppColors of(Brightness brightness) => brightness == Brightness.dark ? dark : light;

  /// Stronger secondary text over translucent frosted panes so contrast keeps AA.
  AppColors get overWallpaper => isDark
      ? copyText(text2: const Color(0xFFD5D6DD), text3: const Color(0xFFC1C2CA))
      : copyText(text2: const Color(0xFF3E3E44), text3: const Color(0xFF505057));

  AppColors copyText({required Color text2, required Color text3}) => AppColors(
    background: background,
    canvas: canvas,
    sidebar: sidebar,
    elevated: elevated,
    fill: fill,
    separator: separator,
    stroke: stroke,
    text: text,
    text2: text2,
    text3: text3,
    accent: accent,
    accentFill: accentFill,
    onAccent: onAccent,
    accentContainer: accentContainer,
    onAccentContainer: onAccentContainer,
    danger: danger,
    success: success,
    warning: warning,
    hover: hover,
    pressed: pressed,
    selected: selected,
    scrim: scrim,
  );

  static AppColors ofContext(BuildContext context) {
    if (AppleConfigScope.maybeOf(context) != null) {
      final pal = ApplePalette.of(context);
      final mapped = AppColors(
        background: pal.card,
        canvas: pal.canvas,
        sidebar: pal.sidebar,
        elevated: pal.card,
        fill: pal.fill,
        separator: pal.separator,
        stroke: pal.stroke,
        text: pal.label,
        text2: pal.secondaryLabel,
        text3: pal.tertiaryLabel,
        accent: pal.accent,
        accentFill: pal.accentFill,
        onAccent: pal.onAccent,
        accentContainer: pal.accentTint,
        onAccentContainer: pal.accent,
        danger: pal.red,
        success: pal.green,
        warning: pal.orange,
        hover: pal.hover,
        pressed: pal.fillStrong,
        selected: pal.selected,
        scrim: Colors.black.withValues(alpha: pal.isDark ? 0.50 : 0.24),
      );
      return WallpaperScope.of(context) ? mapped.overWallpaper : mapped;
    }
    if (M3ConfigScope.maybeOf(context) != null) {
      final scheme = Theme.of(context).colorScheme;
      final isDark = scheme.brightness == Brightness.dark;
      final mapped = AppColors(
        background: scheme.surface,
        canvas: scheme.surfaceContainerLow,
        sidebar: scheme.surfaceContainer,
        elevated: isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
        fill: scheme.surfaceContainer,
        separator: scheme.outlineVariant.withValues(alpha: isDark ? 0.36 : 0.48),
        stroke: scheme.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.55),
        text: scheme.onSurface,
        text2: scheme.onSurfaceVariant,
        text3: scheme.onSurfaceVariant.withValues(alpha: 0.78),
        accent: scheme.primary,
        accentFill: scheme.primary,
        onAccent: scheme.onPrimary,
        accentContainer: scheme.primaryContainer,
        onAccentContainer: scheme.onPrimaryContainer,
        danger: scheme.error,
        success: isDark ? const Color(0xFF4ADE80) : const Color(0xFF1B6E43),
        warning: isDark ? const Color(0xFFFBBF24) : const Color(0xFF8F4E00),
        hover: scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.05),
        pressed: scheme.onSurface.withValues(alpha: isDark ? 0.14 : 0.10),
        selected: scheme.secondaryContainer.withValues(alpha: isDark ? 0.65 : 0.85),
        scrim: Colors.black.withValues(alpha: isDark ? 0.52 : 0.26),
      );
      return WallpaperScope.of(context) ? mapped.overWallpaper : mapped;
    }
    final base = of(Theme.of(context).brightness);
    return WallpaperScope.of(context) ? base.overWallpaper : base;
  }
}

/// Categorical tint for an item type or calendar role.
@immutable
class CategoryTint {
  const CategoryTint(this.foreground, this.container);

  final Color foreground;
  final Color container;

  static const _hues = <String, (int, int)>{
    // type: (light foreground, dark foreground)
    'message': (0xFF0066CC, 0xFF66B2FF),
    'note': (0xFFA35F00, 0xFFF2BC5C),
    'page': (0xFF6A4BC4, 0xFFB9A3F5),
    'file': (0xFF0B7A70, 0xFF5CCFC2),
    'folder': (0xFFB8560F, 0xFFF4A261),
    'task': (0xFF1D8348, 0xFF6FD08A),
    'link': (0xFF4652C4, 0xFF9AA4F7),
    'calendar': (0xFFB8326A, 0xFFF08DB5),
    'image': (0xFF8A3FB0, 0xFFD39CF2),
  };

  static CategoryTint of(String kind, AppColors colors) {
    final hue = _hues[kind] ?? _hues['message']!;
    final fg = Color(colors.isDark ? hue.$2 : hue.$1);
    return CategoryTint(fg, fg.withValues(alpha: colors.isDark ? 0.18 : 0.11));
  }

  /// Stable tint for free-form labels (calendars) from a small palette.
  static CategoryTint forLabel(String label, AppColors colors) {
    const order = ['message', 'page', 'file', 'note', 'calendar', 'task', 'link', 'folder', 'image'];
    var h = 0;
    for (final unit in label.codeUnits) {
      h = (h * 31 + unit) & 0x7fffffff;
    }
    return of(order[h % order.length], colors);
  }
}
