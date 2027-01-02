import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/theme/motion.dart';
import 'package:syncnotes/widgets/frost.dart';
import 'package:syncnotes/widgets/page_motion.dart';
import 'package:syncnotes/widgets/ui.dart';

void main() {
  test(
    'frosted blur is off on the web, during motion, and when glass is disabled',
    () {
      expect(
        frostUsesBlur(
          enableBlur: true,
          reduceMotion: false,
          envDisabled: false,
          web: false,
          windows: false,
          sigma: 16,
        ),
        isTrue,
      );
      expect(
        frostUsesBlur(
          enableBlur: true,
          reduceMotion: false,
          envDisabled: false,
          web: true,
          windows: false,
          sigma: 16,
        ),
        isFalse,
      );
      expect(
        frostUsesBlur(
          enableBlur: true,
          reduceMotion: false,
          envDisabled: false,
          web: false,
          windows: true,
          sigma: 16,
        ),
        isFalse,
        reason: 'Windows backdrop samples render as TV static',
      );
      expect(
        frostUsesBlur(
          enableBlur: false,
          reduceMotion: false,
          envDisabled: false,
          web: false,
          windows: false,
          sigma: 16,
        ),
        isFalse,
      );
      expect(
        frostUsesBlur(
          enableBlur: true,
          reduceMotion: true,
          envDisabled: false,
          web: false,
          windows: false,
          sigma: 16,
        ),
        isFalse,
      );
      expect(
        frostUsesBlur(
          enableBlur: true,
          reduceMotion: false,
          envDisabled: true,
          web: false,
          windows: false,
          sigma: 16,
        ),
        isFalse,
      );
    },
  );

  test(
    'shared-axis offset is 12 logical pixels, not a fraction of the child',
    () {
      final start = sharedAxisSlideOffset(
        axis: Axis.horizontal,
        incoming: true,
        t: 0,
      );
      expect(start.dx, Motion.sharedAxisSlide);
      expect(start.dy, 0);
      final mid = sharedAxisSlideOffset(
        axis: Axis.horizontal,
        incoming: true,
        t: 0.5,
      );
      expect(mid.dx, Motion.sharedAxisSlide / 2);
      final end = sharedAxisSlideOffset(
        axis: Axis.horizontal,
        incoming: true,
        t: 1,
      );
      expect(end, Offset.zero);
      final exit = sharedAxisSlideOffset(
        axis: Axis.horizontal,
        incoming: false,
        t: 0,
      );
      expect(exit.dx, -Motion.sharedAxisSlide);
      final vertical = sharedAxisSlideOffset(
        axis: Axis.vertical,
        incoming: true,
        t: 0,
      );
      expect(vertical.dy, Motion.sharedAxisSlide);
      expect(vertical.dx, 0);
    },
  );

  testWidgets('windows frost is an opaque matte and does not sample the backdrop', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: FrostSurface(child: Text('bar')),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      final box = tester.widget<DecoratedBox>(find.byType(DecoratedBox).first);
      final color = (box.decoration as BoxDecoration).color!;
      expect(color.a, 1);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('android frost uses one plain backdrop blur', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: FrostSurface(child: Text('bar')),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('FrostedBar floating capsule avoids BackdropFilter on Windows and blurs on Android', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: FrostedBar(child: Text('quick send'))),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: FrostedBar(child: Text('quick send'))),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('shared-axis switcher translates by pixels', (tester) async {
    late StateSetter setChild;
    var second = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 800,
          height: 200,
          child: StatefulBuilder(
            builder: (context, setState) {
              setChild = setState;
              return SharedAxisSwitcher(
                child: ColoredBox(
                  key: ValueKey(second),
                  color: second ? Colors.blue : Colors.red,
                  child: const SizedBox.expand(),
                ),
              );
            },
          ),
        ),
      ),
    );
    setChild(() => second = true);
    await tester.pump();
    final dxs = [
      for (final transform in tester.widgetList<Transform>(find.byType(Transform)))
        transform.transform.getTranslation().x,
    ];
    expect(
      dxs.any((dx) => (dx - Motion.sharedAxisSlide).abs() < 0.05),
      isTrue,
      reason: 'expected a 12px shared-axis slide, saw $dxs',
    );
  });
}
