import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/theme/colors.dart';
import 'package:syncnotes/theme/motion.dart';
import 'package:syncnotes/theme/theme.dart';
import 'package:syncnotes/theme/tokens.dart';
import 'package:syncnotes/theme/typography.dart';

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

  test('motion exits are shorter than or equal to enters and stay snappy', () {
    expect(Motion.pageExit <= Motion.pageEnter, isTrue);
    expect(Motion.dialogExit <= Motion.dialogEnter, isTrue);
    expect(Motion.menuExit <= Motion.menuEnter, isTrue);
    expect(Motion.pageEnter, const Duration(milliseconds: 250));
    expect(Motion.pageExit, const Duration(milliseconds: 200));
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
}
