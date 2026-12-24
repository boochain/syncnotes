import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Selectable UI & reading font presets.
/// - [noto]: Bundled Noto Sans SC (思源黑体, SIL OFL 1.1) — crisp modern sans-serif.
/// - [wenkai]: Bundled SyncNotes WenKai (霞鹜文楷 GB 屏幕版, SIL OFL 1.1) — warm,
///   harmonious Simplified Chinese humanist calligraphy/book font.
/// - [system]: OS-native UI font (Microsoft YaHei UI / PingFang SC / HarmonyOS·Roboto).
enum AppFontPreset { noto, wenkai, system }

AppFontPreset fontPresetFromWire(String? raw) => switch (raw) {
  'wenkai' => AppFontPreset.wenkai,
  'system' => AppFontPreset.system,
  _ => AppFontPreset.noto,
};

String fontPresetWire(AppFontPreset preset) => switch (preset) {
  AppFontPreset.noto => 'noto',
  AppFontPreset.wenkai => 'wenkai',
  AppFontPreset.system => 'system',
};

/// Bundled Noto Sans SC on every client by default, plus selectable bundled
/// SyncNotes WenKai (SIL OFL 1.1) and system-native UI rendering.
/// Do not use "Segoe UI Variable Text" as the primary Windows font.
abstract final class FontTokens {
  static const bundled = 'Noto Sans SC';
  static const wenkai = 'SyncNotes WenKai';

  static AppFontPreset activePreset = AppFontPreset.noto;

  static String get _systemPrimary {
    if (kIsWeb) return 'PingFang SC';
    return switch (defaultTargetPlatform) {
      TargetPlatform.windows => 'Microsoft YaHei UI',
      TargetPlatform.macOS || TargetPlatform.iOS => 'PingFang SC',
      _ => 'Roboto',
    };
  }

  static String get family => switch (activePreset) {
    AppFontPreset.noto => bundled,
    AppFontPreset.wenkai => wenkai,
    AppFontPreset.system => _systemPrimary,
  };

  /// Default fallback list (starts with [bundled], never includes "Segoe UI Variable Text").
  static const cjkFallback = <String>[
    bundled,
    wenkai,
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

  static List<String> get activeFallback => switch (activePreset) {
    AppFontPreset.noto => cjkFallback,
    AppFontPreset.wenkai => const [wenkai, ...cjkFallback],
    AppFontPreset.system => const [
      'PingFang SC',
      'HarmonyOS Sans SC',
      'MiSans',
      'Microsoft YaHei UI',
      'Segoe UI',
      'Roboto',
      ...cjkFallback,
    ],
  };

  static const mono = 'JetBrains Mono';
  static const _baseMonoFallback = <String>[
    'Cascadia Code',
    'SF Mono',
    'Menlo',
    'Consolas',
    'Noto Sans Mono CJK SC',
  ];

  static List<String> get monoFallback => <String>[
    ..._baseMonoFallback,
    ...activeFallback,
    'monospace',
  ];
  /// Preserves even leading distribution across CJK and Latin single-line labels.
  static const buttonTextHeightBehavior = TextHeightBehavior(
    applyHeightToFirstAscent: true,
    applyHeightToLastDescent: true,
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// Optical vertical offset (px) that brings single-line CJK/Latin glyphs to
  /// true 50% visual center alongside Material icons and pill/button bounds:
  /// - Noto Sans SC ships `hhea=(1160,-288)` with `useTypo=False`, placing its
  ///   CJK glyph center (`+380/1000`) ~`0.056 * fontSize` below geometric center.
  /// - SyncNotes WenKai ships `hhea=(928,-256)`, placing glyph center slightly high.
  static double opticalCenterDy(double fontSize) => switch (activePreset) {
    AppFontPreset.noto => -0.056 * fontSize,
    AppFontPreset.wenkai => 0.040 * fontSize,
    AppFontPreset.system => 0.0,
  };

  /// Asymmetric vertical padding for standard Material buttons so text labels
  /// sit at exact optical vertical center across all bundled font presets.
  static EdgeInsets buttonOpticalPadding(double horizontal) => switch (activePreset) {
    AppFontPreset.noto => EdgeInsets.fromLTRB(horizontal, 0, horizontal, 1.5),
    AppFontPreset.wenkai => EdgeInsets.fromLTRB(horizontal, 1.0, horizontal, 0),
    AppFontPreset.system => EdgeInsets.symmetric(horizontal: horizontal, vertical: 0),
  };
}

class TypeStyle {
  const TypeStyle(this.size, this.lineHeight, this.weight, [this.tracking = 0]);

  final double size;
  final double lineHeight;
  final FontWeight weight;
  final double tracking;

  TextStyle get style => TextStyle(
    fontFamily: FontTokens.family,
    fontFamilyFallback: FontTokens.activeFallback,
    fontSize: size,
    height: lineHeight / size,
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: weight,
    letterSpacing: tracking,
  );

  /// Optically centered single-line style for buttons, pills, tabs and chips.
  /// Uses 1.2 line-height with even leading for clean single-line controls.
  TextStyle get buttonStyle => style.copyWith(
    height: 1.2,
    leadingDistribution: TextLeadingDistribution.even,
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

  /// Display scale token (24/32). Workspace top bars use [AppText.title] so top
  /// chrome stays proportional to body text.
  static const display = TypeStyle(24, 32, FontWeight.w600);
}

/// Notion-like editor scale; Chinese line-height is about 1.55.
abstract final class EditorType {
  static const pageTitle = TypeStyle(32, 40, FontWeight.w700, -0.3);
  static const h1 = TypeStyle(26, 34, FontWeight.w600, -0.2);
  static const h2 = TypeStyle(21, 28, FontWeight.w600, -0.1);
  static const h3 = TypeStyle(17.5, 25, FontWeight.w600);
  static const body = TypeStyle(15.5, 24, FontWeight.w400);
  static const code = TypeStyle(13.5, 20, FontWeight.w400);

  /// Notion-style symmetric page column: 688px of centered text flanked by
  /// equal 52px desktop margins (left hosts hover-only `[+][⋮⋮]` controls) or
  /// equal 28px mobile margins so cover, title, blocks, and bottom floating
  /// dock share the exact same horizontal center.
  static const gutterWidth = 52.0;
  static const mobileGutterWidth = 28.0;
  static const maxWidth = 792.0;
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
