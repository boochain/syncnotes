import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/page_editor.dart';
import 'package:syncnotes/pages/calendar_editor.dart';
import 'package:syncnotes/pages/task_editor.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/theme/app_icons.dart';
import 'package:syncnotes/theme/motion.dart';
import 'package:syncnotes/theme/theme.dart';
import 'package:syncnotes/theme/typography.dart';
import 'package:syncnotes/widgets/item_card.dart';

void main() {
  test('Bug 1: restoreLocal loads session synchronously without blocking on network', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SessionStore(prefs);
    await store.save(
      Session(
        serverUrl: 'https://192.0.2.1', // unreachable TEST-NET
        userId: 'u1',
        username: 'ben',
        accessToken: 'tok',
        accessExpiresAt: 0,
        refreshToken: 'ref',
        deviceId: 'd1',
        deviceName: 'Win',
      ),
    );
    final c = SyncController(prefs: prefs, pollInterval: Duration.zero);
    addTearDown(c.dispose);
    final hasSession = c.restoreLocal();
    expect(hasSession, isTrue);
    expect(c.ready, isTrue);
    expect(c.signedIn, isTrue);
  });

  test('Bug 6: resolvePageIcon maps v0.8.5 ASCII keys and emojis to vector IconData', () {
    expect(AppIcons.isDefaultPageIcon(null), isTrue);
    expect(AppIcons.isDefaultPageIcon(''), isTrue);
    expect(AppIcons.isDefaultPageIcon('doc'), isTrue);
    expect(AppIcons.isDefaultPageIcon('📄'), isTrue);
    expect(AppIcons.isDefaultPageIcon('bulb'), isFalse);
    expect(AppIcons.resolvePageIcon('doc'), AppIcons.page);
    expect(AppIcons.resolvePageIcon('folder'), AppIcons.folder);
    expect(AppIcons.resolvePageIcon('bulb'), isNotNull);
    expect(AppIcons.resolvePageIcon('arbitrary_word'), AppIcons.page);
  });

  testWidgets('Bug 6: PageEditor never renders raw "doc" text as a 44px page logo', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)..ready = true;
    addTearDown(sync.dispose);
    final item = Item(
      id: 'p1',
      type: 'page',
      revision: 1,
      payload: {'title': '我的笔记', 'icon': 'doc', 'body': 'hello'},
    );
    sync.items['p1'] = item;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: PageEditor(sync: sync, item: item, onClose: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('doc'), findsNothing);
  });

  testWidgets('Bug 3: CalendarEditor and TaskEditor keep >= 16px horizontal margin on phone', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)..ready = true;
    addTearDown(sync.dispose);

    final cal = Item(
      id: 'c1',
      type: 'event',
      revision: 1,
      payload: {'title': '团队会议', 'start_date': '2026-12-13', 'all_day': true},
    );
    sync.items['c1'] = cal;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: CalendarEditor(sync: sync, item: cal, onClose: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final calTitle = tester.getRect(find.byKey(const Key('calendarTitleField')));
    expect(calTitle.left, greaterThanOrEqualTo(16));
    expect(412 - calTitle.right, greaterThanOrEqualTo(16));

    final task = Item(
      id: 't1',
      type: 'task',
      revision: 1,
      payload: {'title': '修复白屏', 'status': 'todo'},
    );
    sync.items['t1'] = task;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: TaskEditor(sync: sync, item: task, onClose: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final taskTitle = tester.getRect(find.byKey(const Key('taskTitle')));
    expect(taskTitle.left, greaterThanOrEqualTo(16));
    expect(412 - taskTitle.right, greaterThanOrEqualTo(16));
  });

  testWidgets('Bug 5: mobile showItemMenu uses DraggableScrollableSheet and reveals all items', (tester) async {
    tester.view.physicalSize = const Size(412, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final entries = [
      for (var i = 0; i < 10; i++)
        ItemMenuEntry(
          key: 'menuItem-$i',
          label: '操作项 $i',
          icon: AppIcons.check,
          onSelected: () {},
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                key: const Key('openSheet'),
                onPressed: () => showItemMenu(ctx, entries: entries, title: '长按菜单'),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('openSheet')));
    await tester.pumpAndSettle();
    expect(find.byType(DraggableScrollableSheet), findsOneWidget);
    // Drag upward on the sheet and scroll to bottom item cleanly.
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menuItem-9')), findsOneWidget);
  });

  test('Bug 8: button text styles use even leading distribution and balanced 1.2 height', () {
    expect(AppText.body.style.leadingDistribution, TextLeadingDistribution.even);
    expect(AppText.bodyStrong.buttonStyle.leadingDistribution, TextLeadingDistribution.even);
    expect(AppText.bodyStrong.buttonStyle.height, 1.2);
    expect(FontTokens.buttonTextHeightBehavior.applyHeightToFirstAscent, isTrue);
    expect(FontTokens.buttonTextHeightBehavior.applyHeightToLastDescent, isTrue);
  });

  test('Motion uses Flutter official presets with faster exits than entrances', () {
    expect(MotionCurves.emphasizedDecelerate, Curves.easeOutCubic);
    expect(MotionCurves.emphasizedAccelerate, Curves.easeInCubic);
    expect(MotionCurves.emphasized, Curves.easeInOutCubic);
    expect(MotionCurves.standard, Curves.fastOutSlowIn);
    expect(MotionCurves.easyEase, Curves.easeInOut);
    expect(Motion.pageExit, lessThan(Motion.pageEnter));
    expect(Motion.dialogExit, lessThan(Motion.dialogEnter));
    expect(Motion.menuExit, lessThan(Motion.menuEnter));
  });
}
