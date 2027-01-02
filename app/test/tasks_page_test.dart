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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('unsigned tasks page shows the dashboard shell and smart lists', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageTasks')), findsOneWidget);
    expect(find.byKey(const Key('taskList-today')), findsOneWidget);
    expect(find.byKey(const Key('taskList-atRisk')), findsNothing);
    expect(find.textContaining('任务仪表盘将在后续里程碑接入'), findsNothing);
    expect(find.byKey(const Key('taskEmpty')), findsOneWidget);
  });

  testWidgets('signed-in dashboard lists a task, opens the editor, and checks it off', (tester) async {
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

    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1)).millisecondsSinceEpoch;
    sync.items['t1'] = Item(
      id: 't1',
      type: 'task',
      revision: 1,
      createdAt: 1,
      payload: TaskRecord(
        id: 't1',
        title: '写周报',
        importance: TaskImportance.urgent,
        dueAt: yesterday,
        allDay: true,
      ).toPayload(),
    );

    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tasksOverdueBadge')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('taskOverview')), findsOneWidget);
    expect(find.byKey(const Key('taskRow-t1')), findsOneWidget);
    expect(find.text('写周报'), findsOneWidget);
    expect(find.textContaining('逾期'), findsWidgets);

    await tester.tap(find.byKey(const Key('taskRow-t1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskEditor')), findsOneWidget);
    expect(find.byKey(const Key('taskTitle')), findsOneWidget);

    await tester.tap(find.byKey(const Key('taskBack')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskEditor')), findsNothing);
    expect(find.byKey(const Key('taskOverview')), findsOneWidget);

    // No leading checkbox: completion is in the item menu (right-click here).
    expect(find.byKey(const Key('taskDone-t1')), findsNothing);
    await tester.tap(find.byKey(const Key('taskRow-t1')), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('taskActionDone')));
    await tester.pumpAndSettle();
    expect(sync.items['t1']!.payload['status'], 'done');
    expect(sync.items['t1']!.payload['done'], isTrue);
  });

  testWidgets('tasks page filters by neutral tag rows in the rail without FilterChips', (tester) async {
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

    sync.items['t1'] = Item(
      id: 't1',
      type: 'task',
      revision: 1,
      createdAt: 1,
      payload: {...TaskRecord(id: 't1', title: '准备发布').toPayload(), 'tags': ['发布', '高优']},
    );
    sync.items['t2'] = Item(
      id: 't2',
      type: 'task',
      revision: 1,
      createdAt: 2,
      payload: {...TaskRecord(id: 't2', title: '买牛奶').toPayload(), 'tags': ['生活']},
    );

    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await tester.pumpAndSettle();

    expect(find.byType(FilterChip), findsNothing);
    expect(find.byKey(const Key('taskTag-发布')), findsOneWidget);
    expect(find.byKey(const Key('taskTag-生活')), findsOneWidget);
    expect(find.byKey(const Key('taskRow-t1')), findsOneWidget);
    expect(find.byKey(const Key('taskRow-t2')), findsOneWidget);

    await tester.tap(find.byKey(const Key('taskTag-发布')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskRow-t1')), findsOneWidget);
    expect(find.byKey(const Key('taskRow-t2')), findsNothing);

    // Tapping the active tag again clears the filter.
    await tester.tap(find.byKey(const Key('taskTag-发布')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskRow-t1')), findsOneWidget);
    expect(find.byKey(const Key('taskRow-t2')), findsOneWidget);
  });
}
