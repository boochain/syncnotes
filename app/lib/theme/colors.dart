import 'package:flutter/material.dart';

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
    canvas: Color(0xFFF6F6F9),
    sidebar: Color(0xFFF0F1F5),
    elevated: Color(0xFFFFFFFF),
    fill: Color(0xFFEFEFF4),
    separator: Color(0xFFE5E5EA),
    stroke: Color(0xFFE2E2E8),
    text: Color(0xFF1D1D1F),
    text2: Color(0xFF515156),
    // Clears WCAG AA (>= 5.2:1) on both [fill] and [background].
    text3: Color(0xFF636369),
    accent: Color(0xFF0066CC),
    accentFill: Color(0xFF007AFF),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFFE5F1FF),
    onAccentContainer: Color(0xFF004C99),
    danger: Color(0xFFD92D20),
    success: Color(0xFF16833A),
    warning: Color(0xFFB86E00),
    hover: Color(0x0A000000), // 4% black
    pressed: Color(0x14000000), // 8% black
    selected: Color(0x0F000000), // 6% black
    scrim: Color(0x29000000), // 16% black
  );

  static const dark = AppColors(
    background: Color(0xFF1A1B20),
    canvas: Color(0xFF15161A),
    sidebar: Color(0xFF111216),
    elevated: Color(0xFF212228),
    fill: Color(0xFF2A2B32),
    separator: Color(0xFF31323A),
    stroke: Color(0xFF383942),
    text: Color(0xFFF5F5F7),
    text2: Color(0xFFB8B9C2),
    // Clears WCAG AA (>= 5.8:1) on [elevated] and [background].
    text3: Color(0xFF9E9FA8),
    accent: Color(0xFF52A8FF),
    accentFill: Color(0xFF0A84FF),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFF152E4D),
    onAccentContainer: Color(0xFFD4E8FF),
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
