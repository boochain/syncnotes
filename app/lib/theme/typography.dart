import 'package:flutter/material.dart';

/// Bundled Noto Sans SC on every client, including Windows and Flutter web.
/// Do not use "Segoe UI Variable Text" as the primary Windows font.
abstract final class FontTokens {
  static const bundled = 'Noto Sans SC';

  static String get family => bundled;

  /// Fallback after the bundled family: system CJK, then system UI, then emoji.
  static const cjkFallback = <String>[
    bundled,
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Microsoft JhengHei UI',
    'Microsoft JhengHei',
    'PingFang SC',
    'Hiragino Sans GB',
    'HarmonyOS Sans SC',
    'MiSans',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
    'WenQuanYi Micro Hei',
    'Segoe UI',
    'Roboto',
    'Noto Sans',
    'Noto Color Emoji',
    'Segoe UI Emoji',
    'Apple Color Emoji',
    'sans-serif',
  ];

  static const mono = 'JetBrains Mono';
  static const monoFallback = ['Cascadia Code', 'SF Mono', 'Menlo', 'Consolas', 'Noto Sans Mono CJK SC', 'monospace'];
}

class TypeStyle {
  const TypeStyle(this.size, this.lineHeight, this.weight, [this.tracking = 0]);

  final double size;
  final double lineHeight;
  final FontWeight weight;
  final double tracking;

  TextStyle get style => TextStyle(
    fontFamily: FontTokens.family,
    fontFamilyFallback: FontTokens.cjkFallback,
    fontSize: size,
    height: lineHeight / size,
    fontWeight: weight,
    letterSpacing: tracking,
  );
}

/// UI type ramp (Fluent 2 / M3 sizes, three weights). Editor styles are separate.
abstract final class AppText {
  /// Section headers, badges, keycaps: small but medium weight.
  static const label = TypeStyle(12, 16, FontWeight.w500, 0.2);
  static const caption = TypeStyle(12, 16, FontWeight.w400);
  static const body = TypeStyle(14, 20, FontWeight.w400);
  static const bodyStrong = TypeStyle(14, 20, FontWeight.w500);
  static const title = TypeStyle(16, 22, FontWeight.w600);
  static const headline = TypeStyle(20, 28, FontWeight.w600);

  /// Page titles in the content header ("收件箱", "日历").
  static const display = TypeStyle(24, 32, FontWeight.w600);
}

/// Notion-like editor scale; Chinese line-height is about 1.5.
abstract final class EditorType {
  static const pageTitle = TypeStyle(36, 44, FontWeight.w600);
  static const h1 = TypeStyle(30, 38, FontWeight.w600);
  static const h2 = TypeStyle(24, 32, FontWeight.w600);
  static const h3 = TypeStyle(20, 28, FontWeight.w600);
  static const body = TypeStyle(16, 24, FontWeight.w400);
  static const code = TypeStyle(14, 20, FontWeight.w400);
  /// Notion's default (non full-width) page column is 708px of text; the
  /// extra 28 holds the block drag handles in the left margin.
  static const maxWidth = 736.0;
}

TextTheme buildTextTheme(Color color) {
  TextStyle paint(TypeStyle s) => s.style.copyWith(color: color);
  return TextTheme(
    headlineLarge: paint(AppText.display),
    headlineMedium: paint(AppText.headline),
    titleMedium: paint(AppText.title),
    titleSmall: paint(AppText.bodyStrong),
    bodyLarge: paint(AppText.body),
    bodyMedium: paint(AppText.body),
    bodySmall: paint(AppText.caption),
    labelLarge: paint(AppText.bodyStrong),
    labelMedium: paint(AppText.caption),
    labelSmall: paint(AppText.caption),
  );
}
