import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/ui/context_menu.dart';
import 'package:syncnotes/ui/motion.dart';
import 'package:syncnotes/ui/theme.dart';

/// v0.8.4 回归：
/// - 全屏页面从被点的地方长出来（容器变换），第一帧不是一整块；返回是倒放；结束后不透明。
/// - 只盖住一部分的浮层（对话框 / 底部面板 / 菜单）后面内容保持可见：不模糊、只淡压暗；
///   浮层从原点放大淡入，离屏幕边缘至少 12。
void main() {
  Future<GlobalKey<NavigatorState>> app(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [TapOriginObserver()],
      theme: buildAppTheme(Brightness.light),
      home: const Scaffold(body: Center(child: Text('ROOT'))),
    ));
    return nav;
  }

  RenderContainerTransform? ct(WidgetTester tester) {
    final f = find.byKey(const Key('containerTransform'));
    if (f.evaluate().isEmpty) return null;
    return tester.renderObject<RenderContainerTransform>(f);
  }

  for (final size in [const Size(400, 800), const Size(1400, 900)]) {
    final w = size.width.toInt();
    testWidgets('page grows from the tapped item and shrinks back on pop ($w wide)', (tester) async {
      final nav = await app(tester, size);
      const origin = Rect.fromLTWH(24, 120, 220, 64);
      TapOrigin.debugSet(origin);
      nav.currentState!.push(fadeRoute(const Scaffold(key: Key('pushed'), body: Center(child: Text('PAGE')))));
      await tester.pump();
      final areas = <double>[];
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final r = ct(tester);
        if (r == null) break;
        final rect = r.containerRect;
        areas.add(rect.width * rect.height);
      }
      final full = size.width * size.height;
      expect(areas.first, lessThan(full * 0.25), reason: 'first frame must not be a big block');
      for (var i = 1; i < areas.length; i++) {
        expect(areas[i], greaterThanOrEqualTo(areas[i - 1] - 0.5), reason: 'container must grow monotonically');
      }
      await tester.pumpAndSettle();
      // 全屏页面不透明：下层离屏
      expect(find.text('ROOT'), findsNothing);
      expect(find.text('PAGE'), findsOneWidget);

      nav.currentState!.pop();
      await tester.pump();
      final back = <Rect>[];
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final r = ct(tester);
        if (r == null || !r.attached) break;
        back.add(r.containerRect);
      }
      expect(back.length, greaterThan(5));
      // 倒放：越来越小，最后回到原点附近
      final last = back[back.length - 1];
      expect(last.width * last.height, lessThan(full * 0.35));
      expect((last.center - origin.center).distance, lessThan(size.longestSide * 0.3));
      await tester.pumpAndSettle();
      expect(find.text('ROOT'), findsOneWidget);
    });
  }

  testWidgets('without a tap origin the page slides in from the trailing edge', (tester) async {
    final nav = await app(tester, const Size(400, 800));
    TapOrigin.debugSet(null);
    nav.currentState!.push(fadeRoute(const Scaffold(body: Text('PAGE'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final r = ct(tester)!;
    expect(r.containerRect.left, greaterThan(200));
    expect(r.containerRect.height, 800);
    await tester.pumpAndSettle();
  });

  testWidgets('dialog: content behind stays visible, light scrim, grows from origin, reverse on close', (tester) async {
    final nav = await app(tester, const Size(400, 800));
    TapOrigin.debugSet(const Rect.fromLTWH(300, 700, 48, 48));
    showCardDialog<void>(
      context: nav.currentContext!,
      builder: (_) => const Center(child: CardSurface(child: SizedBox(width: 280, height: 160, child: Text('DIALOG')))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final scale1 = tester.getRect(find.byKey(const Key('cardSurface'))).width / 280;
    final fade1 = tester.widget<FadeTransition>(find.byKey(const Key('overlayFade'))).opacity.value;
    expect(scale1, lessThan(0.95));
    expect(fade1, lessThan(0.85));
    await tester.pumpAndSettle();
    expect(find.text('ROOT'), findsOneWidget, reason: 'partial overlay keeps the page behind');
    expect(find.byType(BackdropFilter), findsNothing, reason: 'no heavy blur over content');
    final barrier = tester.widgetList<ModalBarrier>(find.byType(ModalBarrier)).last;
    expect(barrier.color!.a, lessThanOrEqualTo(0.45));
    final card = tester.getRect(find.byKey(const Key('cardSurface')));
    expect(card.left, greaterThanOrEqualTo(12));

    Navigator.of(tester.element(find.text('DIALOG'))).pop();
    await tester.pump();
    final scales = <double>[];
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final f = find.byKey(const Key('cardSurface'));
      if (f.evaluate().isEmpty) break;
      scales.add(tester.getRect(f).width / 280);
    }
    expect(scales.length, greaterThan(3), reason: 'dialog needs a real exit animation');
    for (var i = 1; i < scales.length; i++) {
      expect(scales[i], lessThanOrEqualTo(scales[i - 1] + 1e-6));
    }
    await tester.pumpAndSettle();
  });

  testWidgets('bottom sheet floats with safe margins and keeps content behind visible', (tester) async {
    final nav = await app(tester, const Size(400, 800));
    showCardSheet<void>(context: nav.currentContext!, builder: (_) => const SizedBox(height: 200, child: Text('SHEET')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // 从底边滑入：中间帧卡片顶部在终点下方
    final mid = tester.getRect(find.byKey(const Key('cardSurface')));
    await tester.pumpAndSettle();
    final end = tester.getRect(find.byKey(const Key('cardSurface')));
    expect(mid.top, greaterThan(end.top));
    expect(end.left, greaterThanOrEqualTo(12));
    expect(end.right, lessThanOrEqualTo(400 - 12));
    expect(end.bottom, lessThanOrEqualTo(800 - 12));
    expect(find.text('ROOT'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('context menu scales from its anchor without dimming the page', (tester) async {
    final nav = await app(tester, const Size(1200, 800));
    showGlassContextMenu(nav.currentContext!, anchor: const Offset(1150, 760), items: [
      ContextMenuItem(icon: Icons.copy, label: '复制', onTap: () {}),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final st = tester.widget<ScaleTransition>(find.byKey(const Key('menuScale')));
    expect(st.scale.value, lessThan(1));
    expect(st.alignment, const Alignment(1, 1), reason: 'flipped menu grows from bottom-right');
    await tester.pumpAndSettle();
    final menu = tester.getRect(find.byKey(const Key('cardSurface')));
    expect(menu.right, lessThanOrEqualTo(1200 - 12));
    expect(menu.bottom, lessThanOrEqualTo(800 - 12));
    expect(find.text('ROOT'), findsOneWidget);
  });
}
