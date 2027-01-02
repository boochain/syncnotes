import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/theme/app_icons.dart';
import 'package:syncnotes/theme/colors.dart';
import 'package:syncnotes/theme/motion.dart';
import 'package:syncnotes/theme/theme.dart';
import 'package:syncnotes/theme/tokens.dart';
import 'package:syncnotes/theme/typography.dart';
import 'package:syncnotes/widgets/ui.dart';

void main() {
  test('page insets are 16 on a narrow window and 24 on a wide one', () {
    expect(PageInsets.marginFor(const Size(390, 844)), PageInsets.mobile);
    expect(PageInsets.marginFor(const Size(390, 844)), 16);
    expect(PageInsets.marginFor(const Size(1280, 800)), PageInsets.desktop);
    expect(PageInsets.marginFor(const Size(1280, 800)), 24);
    expect(PageInsets.isWide(const Size(719, 800)), isFalse);
    expect(PageInsets.isWide(const Size(720, 800)), isTrue);
  });

  test('primary UI font is bundled Noto Sans SC, not Segoe UI Variable Text', () {
    expect(FontTokens.family, 'Noto Sans SC');
    expect(FontTokens.cjkFallback.first, 'Noto Sans SC');
    expect(FontTokens.cjkFallback, isNot(contains('Segoe UI Variable Text')));
    expect(AppText.body.style.fontFamily, 'Noto Sans SC');
  });

  test('motion uses Flutter official presets with faster exits than enters', () {
    expect(Motion.pageExit < Motion.pageEnter, isTrue);
    expect(Motion.dialogExit < Motion.dialogEnter, isTrue);
    expect(Motion.menuExit < Motion.menuEnter, isTrue);
    expect(Motion.pageEnter, const Duration(milliseconds: 280));
    expect(Motion.pageExit, const Duration(milliseconds: 220));
    expect(Motion.dialogEnter, const Duration(milliseconds: 240));
    expect(Motion.dialogExit, const Duration(milliseconds: 180));
    expect(Motion.hover, const Duration(milliseconds: 100));
    expect(Motion.listInsert, const Duration(milliseconds: 220));
    expect(Motion.listRemove, const Duration(milliseconds: 180));
    expect(MotionCurves.emphasizedDecelerate, Curves.easeOutCubic);
    expect(MotionCurves.emphasizedAccelerate, Curves.easeInCubic);
  });

  test('component metrics follow compact desktop geometry and ergonomic mobile proportions', () {
    const d = Metrics.desktop;
    const m = Metrics.mobile;
    // Desktop: 30px controls, 40/56 rows, 12px tactile cards, 6px gaps, 14px row pad, 8px control corners.
    expect([d.control, d.rowOneLine, d.rowTwoLine, d.cardRadius, d.cardGap, d.rowPadH], [30, 40, 56, 12, 6, 14]);
    expect([d.navItem, d.leadTile, d.controlRadius], [32, 20, 8]);
    // Mobile: 34dp controls, 44dp touch target, 48/64 list rows, 56dp appBar, 56dp M3 drawer items.
    expect([m.control, m.hitTarget, m.rowOneLine, m.rowTwoLine, m.cardRadius, m.cardGap, m.rowPadH], [34, 44, 56, 72, 12, 8, 16]);
    expect([m.navItem, m.leadTile, m.appBar, m.icon, m.navIcon], [56, 24, 56, 20, 24]);
    // Font-aware optical vertical centering offsets cancel Noto/WenKai hhea bias.
    FontTokens.activePreset = AppFontPreset.noto;
    expect(FontTokens.opticalCenterDy(14), lessThan(0));
    FontTokens.activePreset = AppFontPreset.wenkai;
    expect(FontTokens.opticalCenterDy(14), greaterThan(0));
    FontTokens.activePreset = AppFontPreset.noto;
    // Three-step tonal surface ladder (sidebar -> canvas -> elevated).
    expect(AppColors.light.sidebar != AppColors.light.canvas, isTrue);
    expect(AppColors.light.canvas != AppColors.light.elevated, isTrue);
    expect(AppColors.dark.sidebar != AppColors.dark.canvas, isTrue);
    expect(AppColors.dark.canvas != AppColors.dark.elevated, isTrue);
    // Critically damped official Flutter springs (ratio = 1.0, positive stiffness).
    expect(Springs.snappy.stiffness, greaterThan(300));
    expect(Springs.drawer.damping, greaterThan(30));
    // The completed bar fits inside the row's leading padding.
    expect(d.doneBar < d.rowPadH, isTrue);
    expect(m.doneBar < m.rowPadH, isTrue);
    expect(Metrics.forWidth(412), same(m));
    expect(Metrics.forWidth(1280), same(d));
  });

  test('type ramp: Fluent caption/body, 24/32 page title, CJK line height 1.33-1.5', () {
    expect([AppText.caption.size, AppText.caption.lineHeight], [12, 16]);
    expect([AppText.body.size, AppText.body.lineHeight], [14, 20]);
    expect([AppText.display.size, AppText.display.lineHeight], [24, 32]);
    for (final t in [AppText.caption, AppText.body, AppText.title, AppText.headline, AppText.display]) {
      expect(t.lineHeight / t.size, inInclusiveRange(1.33, 1.5));
    }
  });

  test('card material: WinUI hairline strokes, soft shadows, Acrylic blur', () {
    expect(cardStroke(false), const Color(0x0F000000));
    expect(cardStroke(true), const Color(0x12FFFFFF));
    expect(restShadow(true), isEmpty);
    for (final s in restShadow(false)) {
      expect(s.color.a, lessThanOrEqualTo(0.06));
    }
    expect(frostSigma, 30);
  });

  test('body text contrast meets WCAG AA against the content background', () {
    double contrast(Color a, Color b) {
      final l1 = a.computeLuminance();
      final l2 = b.computeLuminance();
      final hi = l1 > l2 ? l1 : l2;
      final lo = l1 > l2 ? l2 : l1;
      return (hi + 0.05) / (lo + 0.05);
    }

    expect(contrast(AppColors.light.text, AppColors.light.background), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.dark.text, AppColors.dark.background), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.light.text, AppColors.light.elevated), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.dark.text, AppColors.dark.elevated), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.light.text2, AppColors.light.canvas), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.dark.text2, AppColors.dark.canvas), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.light.text2, AppColors.light.background), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.light.text3, AppColors.light.background), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.light.text3, AppColors.light.fill), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.dark.text2, AppColors.dark.background), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.dark.text3, AppColors.dark.background), greaterThanOrEqualTo(4.5));
    expect(contrast(AppColors.dark.text3, AppColors.dark.elevated), greaterThanOrEqualTo(4.5));
  });

  testWidgets('app theme uses the bundled family', (tester) async {
    final theme = buildAppTheme(Brightness.light);
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Noto Sans SC');
    expect(theme.textTheme.titleMedium?.fontFamily, 'Noto Sans SC');
  });

  test('theme exposes a visible focus ring and 2px focused input border', () {
    final theme = buildAppTheme(Brightness.light);
    expect(theme.focusColor.a, greaterThan(0));
    final border = theme.inputDecorationTheme.focusedBorder;
    expect(border, isA<OutlineInputBorder>());
    expect((border! as OutlineInputBorder).borderSide.width, 2);
    expect((border as OutlineInputBorder).borderSide.color, AppColors.light.accent);
  });

  test('tap targets are padded on Android; compact density is for native desktop only', () {
    // flutter test defaults to TargetPlatform.android, and kIsWeb is false.
    expect(usePaddedTapTargets, isTrue);
    expect(useCompactDensity, isFalse);
    final theme = buildAppTheme(Brightness.light);
    expect(theme.materialTapTargetSize, MaterialTapTargetSize.padded);
    expect(theme.visualDensity, VisualDensity.standard);
  });

  test('system overlay icons flip with the theme', () {
    final light = systemOverlayFor(Brightness.light, AppColors.light);
    final dark = systemOverlayFor(Brightness.dark, AppColors.dark);
    expect(light.statusBarIconBrightness, Brightness.dark);
    expect(dark.statusBarIconBrightness, Brightness.light);
    expect(light.statusBarColor, Colors.transparent);
  });

  test('AppIcons switches to Fluent icons on desktop and Material icons on Android', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(useFluentIcons, isFalse);
    expect(AppIcons.inbox(), Icons.inbox_outlined);

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(useFluentIcons, isTrue);
    expect(AppIcons.inbox(), isNot(Icons.inbox_outlined));
    expect(AppIcons.inbox().fontPackage, 'fluentui_system_icons');
  });
}
