import 'package:flutter/material.dart';

/// Neutral greys plus a single accent (HIG systemBlue).
/// Status colors are used only for status, never to tint block-type icons.
@immutable
class AppColors {
  const AppColors({
    required this.background,
    required this.sidebar,
    required this.elevated,
    required this.fill,
    required this.separator,
    required this.text,
    required this.text2,
    required this.text3,
    required this.accent,
    required this.danger,
    required this.success,
    required this.warning,
    required this.hover,
    required this.selected,
    required this.scrim,
  });

  final Color background;
  final Color sidebar;
  final Color elevated;
  final Color fill;
  final Color separator;
  final Color text;
  final Color text2;
  final Color text3;
  final Color accent;
  final Color danger;
  final Color success;
  final Color warning;
  final Color hover;
  final Color selected;

  /// Light Notion-like dimming for partial overlays. Not a heavy blur.
  final Color scrim;

  bool get isDark => background.computeLuminance() < 0.5;

  static const light = AppColors(
    background: Color(0xFFFFFFFF),
    sidebar: Color(0xFFF5F5F7),
    elevated: Color(0xFFFFFFFF),
    fill: Color(0xFFF2F2F7),
    separator: Color(0xFFE5E5EA),
    text: Color(0xFF1D1D1F),
    text2: Color(0xFF6E6E73),
    // Darker than HIG tertiary gray so 12px captions clear WCAG AA on white.
    text3: Color(0xFF5E5E63),
    accent: Color(0xFF007AFF),
    danger: Color(0xFFFF3B30),
    success: Color(0xFF34C759),
    warning: Color(0xFFFF9500),
    hover: Color(0x0A000000), // 4% black
    selected: Color(0x12000000), // 7% black
    scrim: Color(0x29000000), // 16% black
  );

  static const dark = AppColors(
    background: Color(0xFF1C1C1E),
    sidebar: Color(0xFF232325),
    elevated: Color(0xFF2C2C2E),
    fill: Color(0xFF2C2C2E),
    separator: Color(0xFF38383A),
    text: Color(0xFFF5F5F7),
    text2: Color(0xFFAEAEB2),
    // Lighter than HIG tertiary so 12px captions clear WCAG AA on elevated #2C2C2E.
    text3: Color(0xFFA1A1A6),
    accent: Color(0xFF0A84FF),
    danger: Color(0xFFFF453A),
    success: Color(0xFF30D158),
    warning: Color(0xFFFF9F0A),
    hover: Color(0x0FFFFFFF), // 6% white
    selected: Color(0x1AFFFFFF), // 10% white
    scrim: Color(0x73000000), // 45% black
  );

  static AppColors of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  static AppColors ofContext(BuildContext context) =>
      of(Theme.of(context).brightness);
}
