import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/editor/page_editor.dart';
import 'package:syncnotes/pages/calendar_editor.dart';
import 'package:syncnotes/pages/task_editor.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/theme/app_icons.dart';
import 'package:syncnotes/theme/motion.dart';
import 'package:syncnotes/theme/theme.dart';
import 'package:syncnotes/theme/typography.dart';
import 'package:syncnotes/widgets/app_shell.dart';
import 'package:syncnotes/widgets/destination.dart';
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

  testWidgets('Standalone editors occupy 100% fullscreen on phone and entire right pane on desktop', (tester) async {
    Future<SyncController> mountShell(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
        ..ready = true
        ..session = Session(
          serverUrl: 'http://127.0.0.1:7700',
          userId: 'u1',
          username: 'ben',
          accessToken: 'a',
          accessExpiresAt: 0,
          refreshToken: 'r',
          deviceId: 'd1',
          deviceName: 'Test',
        )
        ..status = SyncStatus.offline;
      addTearDown(sync.dispose);
      sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, createdAt: 1, payload: {'title': '笔记甲', 'body': '甲正文'});
      sync.items['p2'] = Item(id: 'p2', type: 'page', revision: 1, createdAt: 2, payload: {'title': '笔记乙', 'body': '乙正文'});
      sync.items['t1'] = Item(
        id: 't1',
        type: 'task',
        revision: 1,
        createdAt: 3,
        payload: TaskRecord(id: 't1', title: '独立任务').toPayload(),
      );
      await tester.pumpWidget(
        SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
          key: ValueKey('noteAlign-$size'),
          themeMode: ThemeMode.light,
          prefs: prefs,
          controller: sync,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      return sync;
    }

    // 1. Phone: Note editor & Task editor occupy full 412x915 viewport (no _narrowBar above!).
    await mountShell(const Size(412, 915));
    await tester.tap(find.byKey(const Key('inboxItem-p1')));
    await tester.pumpAndSettle();
    final phoneNoteRect = tester.getRect(find.byKey(const Key('pageNoteEditor')));
    expect(phoneNoteRect.top, 0);
    expect(phoneNoteRect.left, 0);
    expect(phoneNoteRect.width, 412);
    expect(phoneNoteRect.height, 915);
    expect(find.byKey(const Key('narrowTitle')), findsNothing);
    await tester.tap(find.byKey(const Key('noteBack')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('narrowTitle')), findsOneWidget);

    // 2. Desktop: Sidebar switches Note A -> Note B directly across entire right pane (260..1280, height 800),
    // and clicking 收件箱 closes the open note.
    await mountShell(const Size(1280, 800));
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();
    // Open Note A directly from Calendar via left sidebar.
    await tester.tap(find.byKey(const Key('pageTree-p1')));
    await tester.pumpAndSettle();
    final deskNoteRect = tester.getRect(find.byKey(const Key('pageNoteEditor')));
    expect(deskNoteRect.left, closeTo(260, 1));
    expect(deskNoteRect.top, 0);
    expect(deskNoteRect.width, closeTo(1020, 1));
    expect(deskNoteRect.height, 800);
    expect(tester.widget<TextField>(find.byKey(const Key('noteTitle'))).controller?.text, '笔记甲');

    // Switch directly to Note B from left sidebar — must load Note B cleanly, not stay stuck on Note A!
    await tester.tap(find.byKey(const Key('pageTree-p2')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('noteTitle'))).controller?.text, '笔记乙');

    // Clicking 收件箱 in left sidebar exits the open note cleanly.
    await tester.tap(find.byKey(const Key('sidebarInbox')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageNoteEditor')), findsNothing);
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);
  });

  testWidgets('Note editor and Task editor maintain unified alignment axes on desktop and mobile', (tester) async {
    Future<void> checkNoteAlignment(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
        ..ready = true
        ..session = Session(
          serverUrl: 'http://127.0.0.1:7700',
          userId: 'u1',
          username: 'ben',
          accessToken: 'a',
          accessExpiresAt: 0,
          refreshToken: 'r',
          deviceId: 'd1',
          deviceName: 'Test',
        )
        ..status = SyncStatus.offline;
      addTearDown(sync.dispose);
      sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, createdAt: 1, payload: {'title': '对齐验收笔记'});
      sync.items['b1'] = Item(
        id: 'b1',
        type: 'block',
        parentId: 'p1',
        revision: 1,
        createdAt: 2,
        payload: {'block_type': 'paragraph', 'text': '普通正文', 'order': 1000},
      );
      sync.items['b2'] = Item(
        id: 'b2',
        type: 'block',
        parentId: 'p1',
        revision: 1,
        createdAt: 3,
        payload: {'block_type': 'bulleted_list', 'text': '无序列表', 'order': 2000},
      );
      sync.items['b3'] = Item(
        id: 'b3',
        type: 'block',
        parentId: 'p1',
        revision: 1,
        createdAt: 4,
        payload: {'block_type': 'todo', 'text': '待办事项', 'checked': false, 'order': 3000},
      );
      sync.items['b4'] = Item(
        id: 'b4',
        type: 'block',
        parentId: 'p1',
        revision: 1,
        createdAt: 5,
        payload: {'block_type': 'toggle', 'text': '折叠块', 'collapsed': true, 'order': 4000},
      );
      await tester.pumpWidget(
        SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
          key: ValueKey('noteAlign-$size'),
          themeMode: ThemeMode.light,
          prefs: prefs,
          controller: sync,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('inboxItem-p1')));
      await tester.pumpAndSettle();

      final editorRect = tester.getRect(find.byKey(const Key('pageNoteEditor')));
      final titleRect = tester.getRect(find.byKey(const Key('noteTitle')));
      final bodyRect = tester.getRect(find.byKey(const Key('noteBody')));
      expect(bodyRect.left, closeTo(titleRect.left, 0.5), reason: 'Body must share left axis with Title at $size');
      expect(bodyRect.right, closeTo(titleRect.right, 0.5), reason: 'Body must share right axis with Title at $size');
      expect(
        (bodyRect.left + bodyRect.right) / 2,
        closeTo(editorRect.center.dx, 0.5),
        reason: 'Note text column must be horizontally centered inside editor pane at $size',
      );

      final bulletRect = tester.getRect(find.byKey(const Key('blockText-b2')));
      final todoRect = tester.getRect(find.byKey(const Key('blockText-b3')));
      final toggleRect = tester.getRect(find.byKey(const Key('blockText-b4')));
      expect(todoRect.left, closeTo(bulletRect.left, 0.5), reason: 'To-do text must align with bullet text at $size');
      expect(toggleRect.left, closeTo(bulletRect.left, 0.5), reason: 'Toggle text must align with bullet text at $size');

      final quickRect = tester.getRect(find.byKey(const Key('noteQuickSwitch')));
      final moreRect = tester.getRect(find.byKey(const Key('noteMore')));
      expect(moreRect.height, closeTo(quickRect.height, 0.5));
      expect(moreRect.center.dy, closeTo(quickRect.center.dy, 0.5));
    }

    await checkNoteAlignment(const Size(1280, 800));
    await checkNoteAlignment(const Size(390, 844));
  });

  testWidgets('TaskEditor top bar and flush-left action controls align cleanly', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ben',
        accessToken: 'a',
        accessExpiresAt: 0,
        refreshToken: 'r',
        deviceId: 'd1',
        deviceName: 'Test',
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);
    sync.items['t1'] = Item(
      id: 't1',
      type: 'task',
      revision: 1,
      createdAt: 1,
      payload: TaskRecord(id: 't1', title: '对齐验收任务').toPayload(),
    );
    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.dark, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('taskRow-t1')));
    await tester.pumpAndSettle();

    final backRect = tester.getRect(find.byKey(const Key('taskBack')));
    final delRect = tester.getRect(find.byKey(const Key('taskDelete')));
    expect(backRect.center.dy, closeTo(delRect.center.dy, 0.5));
    expect(backRect.height, closeTo(delRect.height, 0.5));

    final titleRect = tester.getRect(find.byKey(const Key('taskTitle')));
    final planRect = tester.getRect(find.byKey(const Key('taskPlan')));
    expect(planRect.left, closeTo(titleRect.left, 0.5));
  });

  testWidgets('Settings hot-update row keeps readable width after narrow->wide resize', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ben',
        accessToken: 'a',
        accessExpiresAt: 0,
        refreshToken: 'r',
        deviceId: 'd1',
        deviceName: 'Test',
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);
    await tester.pumpWidget(
      SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
        key: const ValueKey('settingsResize'),
        themeMode: ThemeMode.dark,
        prefs: prefs,
        controller: sync,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
    tester.state<AppShellState>(find.byType(AppShell)).select(ShellDestination.settings);
    await tester.pumpAndSettle();

    // Resize narrow -> wide and verify title text inside settingsHotUpdateRow is never squished.
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('settingsHotUpdateRow'));
    expect(row, findsOneWidget);
    final titleFinder = find.descendant(of: row, matching: find.byType(Text)).first;
    final titleRect = tester.getRect(titleFinder);
    expect(titleRect.width, greaterThanOrEqualTo(100));
    expect(titleRect.height, lessThanOrEqualTo(30));
  });
}
