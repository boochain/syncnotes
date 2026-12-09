import 'package:flutter/material.dart';

import '../widgets/wallpaper.dart';

/// Color roles for light and dark. Neutrals follow the Windows 11 / Fluent 2
/// layering (a gray shell, white or near-black content layer, hairline
/// strokes); the accent is Fluent's communication blue.
///
/// Status colors ([danger], [success], [warning]) mean status. Item types get
/// their own categorical tints from [CategoryTint], never a status color.
@immutable
class AppColors {
  const AppColors({
    required this.background,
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

  /// Content layer (list panes, editors, full-screen pages).
  final Color background;

  /// Shell layer behind the content card and under the navigation.
  final Color sidebar;

  /// Cards, menus, dialogs, the floating composer.
  final Color elevated;

  /// Inputs, chips, segmented-control tracks, skeletons.
  final Color fill;

  /// Dividers inside a surface.
  final Color separator;

  /// Hairline border around cards and floating surfaces.
  final Color stroke;

  final Color text;
  final Color text2;
  final Color text3;

  /// Accent for text, icons and focus rings (meets AA on [background]).
  final Color accent;

  /// Fill behind white text on primary buttons and badges.
  final Color accentFill;
  final Color onAccent;

  /// Low-emphasis accent wash: the selected nav pill, today, chips.
  final Color accentContainer;
  final Color onAccentContainer;

  final Color danger;
  final Color success;
  final Color warning;

  /// State layers, painted over any surface.
  final Color hover;
  final Color pressed;
  final Color selected;

  /// Light Notion-like dimming for partial overlays. Not a heavy blur.
  final Color scrim;

  bool get isDark => background.computeLuminance() < 0.5;

  static const light = AppColors(
    background: Color(0xFFFFFFFF),
    sidebar: Color(0xFFF3F3F5),
    elevated: Color(0xFFFFFFFF),
    fill: Color(0xFFF1F2F4),
    separator: Color(0xFFE6E7EB),
    stroke: Color(0xFFE1E2E7),
    text: Color(0xFF1B1C1F),
    text2: Color(0xFF55575E),
    // Still clears WCAG AA (4.5:1) for 12px captions on [fill].
    text3: Color(0xFF6A6C73),
    accent: Color(0xFF0F6CBD),
    accentFill: Color(0xFF0F6CBD),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFFE3EEFA),
    onAccentContainer: Color(0xFF0B4C86),
    danger: Color(0xFFC92A2A),
    success: Color(0xFF16833A),
    warning: Color(0xFFB86E00),
    hover: Color(0x0A000000), // 4% black
    pressed: Color(0x14000000), // 8% black
    selected: Color(0x0F000000), // 6% black
    scrim: Color(0x29000000), // 16% black
  );

  static const dark = AppColors(
    background: Color(0xFF232326),
    sidebar: Color(0xFF19191B),
    elevated: Color(0xFF2C2C30),
    fill: Color(0xFF2F3034),
    separator: Color(0xFF35363B),
    stroke: Color(0xFF3A3B41),
    text: Color(0xFFF3F3F5),
    text2: Color(0xFFBBBCC2),
    // Clears AA for 12px captions on [elevated].
    text3: Color(0xFFA2A3AA),
    accent: Color(0xFF6CB0F5),
    accentFill: Color(0xFF2F6FCB),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFF1C3450),
    onAccentContainer: Color(0xFFD3E6FB),
    danger: Color(0xFFFF6B6B),
    success: Color(0xFF4CC38A),
    warning: Color(0xFFF5B544),
    hover: Color(0x0FFFFFFF), // 6% white
    pressed: Color(0x1AFFFFFF), // 10% white
    selected: Color(0x17FFFFFF), // 9% white
    scrim: Color(0x52000000), // 32% black (M3 scrim opacity)
  );

  static AppColors of(Brightness brightness) => brightness == Brightness.dark ? dark : light;

  /// Colors for panes that show a wallpaper through frost: secondary text is
  /// one step stronger, so the tint can stay translucent and still reach 4.5:1
  /// (Fluent: text on acrylic uses its own, stronger fills).
  AppColors get overWallpaper => isDark
      ? copyText(text2: const Color(0xFFD4D5DA), text3: const Color(0xFFC0C1C7))
      : copyText(text2: const Color(0xFF3F4046), text3: const Color(0xFF52545B));

  AppColors copyText({required Color text2, required Color text3}) => AppColors(
    background: background,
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

/// Categorical tint for an item type or a tag: a readable foreground plus a
/// soft container behind it (icon tiles, chips). Not a status color.
@immutable
class CategoryTint {
  const CategoryTint(this.foreground, this.container);

  final Color foreground;
  final Color container;

  static const _hues = <String, (int, int)>{
    // type: (light foreground, dark foreground)
    'message': (0xFF1F6FC5, 0xFF79B8F7),
    'note': (0xFFA35F00, 0xFFF2BC5C),
    'page': (0xFF6A4BC4, 0xFFB9A3F5),
    'file': (0xFF0B7A70, 0xFF5CCFC2),
    'folder': (0xFFB8560F, 0xFFF4A261),
    'task': (0xFF2A8540, 0xFF6FD08A),
    'link': (0xFF4652C4, 0xFF9AA4F7),
    'calendar': (0xFFB8326A, 0xFFF08DB5),
    'image': (0xFF8A3FB0, 0xFFD39CF2),
  };

  static CategoryTint of(String kind, AppColors colors) {
    final hue = _hues[kind] ?? _hues['message']!;
    final fg = Color(colors.isDark ? hue.$2 : hue.$1);
    return CategoryTint(fg, fg.withValues(alpha: colors.isDark ? 0.18 : 0.11));
  }

  /// Stable tint for free-form labels (tags, calendars) from a small palette.
  static CategoryTint forLabel(String label, AppColors colors) {
    const order = ['message', 'page', 'file', 'note', 'calendar', 'task', 'link', 'folder', 'image'];
    var h = 0;
    for (final unit in label.codeUnits) {
      h = (h * 31 + unit) & 0x7fffffff;
    }
    return of(order[h % order.length], colors);
  }
}
