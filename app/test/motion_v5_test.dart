import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/theme/motion.dart';
import 'package:syncnotes/widgets/list_motion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<SyncController> boot(WidgetTester tester, {bool reduce = false, String dest = 'sidebarTasks'}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ada',
        accessToken: 'a',
        accessExpiresAt: 0,
        refreshToken: 'r',
        deviceId: 'd1',
        deviceName: 'Test',
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);
    for (final (id, title, imp) in [
      ('t1', '写周报', TaskImportance.urgent),
      ('t2', '订酒店', TaskImportance.high),
      ('t3', '买书', TaskImportance.low),
    ]) {
      sync.items[id] = Item(
        id: id,
        type: 'task',
        revision: 1,
        createdAt: 1,
        payload: TaskRecord(id: id, title: title, importance: imp).toPayload(),
      );
    }
    Widget app = SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero);
    if (reduce) {
      app = MediaQuery(
        data: const MediaQueryData(size: Size(1280, 800), disableAnimations: true),
        child: app,
      );
    }
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(dest)));
    await tester.pumpAndSettle();
    return sync;
  }

  Finder rows(String id) => find.byKey(Key('taskRow-$id'));

  testWidgets('a completed task leaves its slot and enters the completed position (no pop)', (tester) async {
    await boot(tester);
    // t1 sorts first (urgent). Complete it from the context menu.
    await tester.tap(rows('t1'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('taskActionDone')));
    await tester.pump(); // menu closed, status applied
    await tester.pump(const Duration(milliseconds: 16));
    // Mid-transition: a collapsing ghost at the old index and the entering row.
    expect(rows('t1'), findsNWidgets(2));
    final ghost = find.ancestor(of: rows('t1').first, matching: find.byType(MotionRow)).first;
    expect(tester.widget<MotionRow>(ghost).leaving, isTrue);
    await tester.pump(Motion.listRemove ~/ 2);
    final mid = tester.getSize(find.ancestor(of: rows('t1').first, matching: find.byType(SizeTransition)).first);
    expect(mid.height, greaterThan(0));
    await tester.pumpAndSettle();
    expect(rows('t1'), findsOneWidget);
    // It now sits below the open tasks.
    expect(tester.getRect(rows('t1')).top, greaterThan(tester.getRect(rows('t3')).top));
  });

  testWidgets('reduced motion: no ghost, no size animation', (tester) async {
    await boot(tester, reduce: true);
    await tester.tap(rows('t1'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('taskActionDone')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(rows('t1'), findsOneWidget);
    expect(Motion.of(tester.element(rows('t1')), Motion.listInsert), Duration.zero);
  });

  testWidgets('month change slides along X from the side it comes from', (tester) async {
    await boot(tester, dest: 'sidebarCalendar');
    double incomingDx() {
      final grids = find.byKey(const Key('calendarMonthGrid'));
      expect(grids, findsNWidgets(2), reason: 'outgoing and incoming overlap; nothing pops in');
      final ts = find.ancestor(of: grids.last, matching: find.byType(Transform));
      return tester.widget<Transform>(ts.first).transform.getTranslation().x;
    }

    await tester.tap(find.byTooltip('下一段'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(incomingDx(), greaterThan(0));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('上一段'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(incomingDx(), lessThan(0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarMonthGrid')), findsOneWidget);
  });

  testWidgets('opening an inbox note transitions smoothly in and reverses cleanly on close', (tester) async {
    final sync = await boot(tester, dest: 'sidebarInbox');
    sync.items['n1'] = Item(
      id: 'n1',
      type: 'note',
      revision: 1,
      createdAt: 1,
      payload: {'title': '设计笔记', 'body': '正文'},
    );
    sync.notifyListeners();
    await tester.pumpAndSettle();
    final card = find.byKey(const Key('inboxItem-n1'));
    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    // Mid-transition: note editor is already mounted inside OpenFromOrigin without cropping distortion.
    expect(find.byKey(const Key('pageNoteEditor')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageNoteEditor')), findsOneWidget);
    // Close: reverse smoothly, then the list is interactive again.
    await tester.tap(find.byKey(const Key('noteBack')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('pageNoteEditor')), findsOneWidget, reason: 'exit plays in reverse, no abrupt cut');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageNoteEditor')), findsNothing);
    expect(find.byKey(const Key('inboxItem-n1')), findsOneWidget);
  });
}
