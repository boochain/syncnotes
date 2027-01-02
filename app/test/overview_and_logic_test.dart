import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/calendar/countdown.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/natural.dart';
import 'package:syncnotes/calendar/occurrences.dart';
import 'package:syncnotes/pages/task_quick_add.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/tasks/lists.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/tasks/progress.dart';
import 'package:syncnotes/tasks/quick_add.dart';
import 'package:syncnotes/theme/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  SyncController makeSync(SharedPreferences prefs) {
    return SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ben',
        accessToken: 'tok',
        accessExpiresAt: 0,
        refreshToken: 'ref',
        deviceId: 'd1',
        deviceName: 'Test',
      )
      ..status = SyncStatus.offline;
  }

  test('all-day countdown on today reports 就是今天 instead of elapsed hours', () {
    final now = DateTime(2026, 12, 27, 9, 30, 0);
    final entry = CalendarEntry(
      id: 'today-allday',
      title: '发版评审',
      role: CalendarRole.event,
      allDay: true,
      startDate: DateTime(2026, 12, 27),
      count: const CountInfo(enabled: true, mode: CountMode.countdown),
    );
    final live = liveCountdown(entry, now)!;
    expect(live.isPast, isFalse);
    expect(live.isReached, isTrue);
    expect(live.statusLabel, '就是今天');
    expect(live.compactText, '就是今天');
  });

  testWidgets('Overview dashboard jumps directly to Countdowns with full filter sidebar and Subscriptions/Tasks', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    final sync = makeSync(prefs);
    addTearDown(sync.dispose);

    final today = dateOnly(DateTime.now());
    final nextWeek = addDays(today, 7);
    final nextMonth = addDays(today, 35);

    sync.items['t1'] = Item(
      id: 't1',
      type: 'task',
      revision: 1,
      createdAt: 1,
      payload: TaskRecord(
        id: 't1',
        title: '完成总览验收',
        importance: TaskImportance.high,
        dueAt: today.millisecondsSinceEpoch,
      ).toPayload(),
    );
    sync.items['c1'] = Item(
      id: 'c1',
      type: calendarItemType,
      revision: 1,
      createdAt: 2,
      payload: {
        'role': 'countdown',
        'title': '春节倒计时',
        'start_date': formatIsoDate(nextMonth),
        'end_date': formatIsoDate(nextMonth),
        'all_day': true,
        'pinned': true,
        'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
      },
    );
    sync.items['c2'] = Item(
      id: 'c2',
      type: calendarItemType,
      revision: 1,
      createdAt: 3,
      payload: {
        'role': 'event',
        'title': '产品评审会',
        'start_date': formatIsoDate(nextWeek),
        'end_date': formatIsoDate(nextWeek),
        'all_day': true,
        'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
      },
    );
    sync.items['s1'] = Item(
      id: 's1',
      type: calendarItemType,
      revision: 1,
      createdAt: 4,
      payload: {
        'role': 'subscription',
        'title': '云存储会员',
        'start_date': formatIsoDate(today),
        'all_day': true,
        'billing': const BillingInfo(amount: 25, currency: 'CNY', cycle: BillingCycle.monthly).toJson(),
      },
    );

    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();

    // Open Overview dashboard from sidebar
    await tester.tap(find.byKey(const Key('sidebarOverview')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageOverview')), findsOneWidget);
    expect(find.byKey(const Key('overviewKpi-countdowns')), findsOneWidget);
    expect(find.byKey(const Key('overviewKpi-subscriptions')), findsOneWidget);
    expect(find.byKey(const Key('overviewKpi-tasks')), findsOneWidget);
    expect(find.text('春节倒计时'), findsWidgets);
    expect(find.text('云存储会员'), findsWidgets);

    // Click Countdown KPI card -> lands directly on Countdown full page with always-visible filter sidebar!
    await tester.tap(find.byKey(const Key('overviewKpi-countdowns')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarCountdowns')), findsOneWidget);
    expect(find.byKey(const Key('countdownFilter-all')), findsOneWidget);
    expect(find.byKey(const Key('countdownFilter-upcoming')), findsOneWidget);
    expect(find.byKey(const Key('countdownFilter-past')), findsOneWidget);
    expect(find.byKey(const Key('countdownFilter-pinned')), findsOneWidget);
    expect(find.byKey(const Key('countdownRole-countdown')), findsOneWidget);
    expect(find.byKey(const Key('countdownRole-event')), findsOneWidget);
    expect(find.byKey(const Key('countdownCard-c1')), findsOneWidget);
    expect(find.byKey(const Key('countdownCard-c2')), findsOneWidget);

    // Filter by role = event -> only c2 remains
    await tester.tap(find.byKey(const Key('countdownRole-event')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('countdownCard-c1')), findsNothing);
    expect(find.byKey(const Key('countdownCard-c2')), findsOneWidget);

    // Filter by status = past -> shows honest empty state with reset button
    await tester.tap(find.byKey(const Key('countdownRole-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('countdownFilter-past')));
    await tester.pumpAndSettle();
    expect(find.text('当前筛选下没有倒计时'), findsOneWidget);

    // Go back to Overview -> jump to Subscriptions
    await tester.tap(find.byKey(const Key('sidebarOverview')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('overviewKpi-subscriptions')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarSubscriptions')), findsOneWidget);
  });

  testWidgets('TaskQuickAdd allows free visual date/priority selection and direct add without opening editor', (tester) async {
    QuickTask? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await promptQuickTask(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('taskTitleField')), '整理季度计划');
    await tester.tap(find.text('明天'));
    await tester.tap(find.text('高'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('taskCreateDirect')));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.title, '整理季度计划');
    expect(result!.importance, TaskImportance.high);
    expect(result!.dueAt, isNotNull);
    expect(result!.openEditor, isFalse);
  });

  testWidgets('CalendarEditor allows freely switching entry type from Event to Countdown', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    final sync = makeSync(prefs);
    addTearDown(sync.dispose);
    final today = dateOnly(DateTime.now());
    sync.items['e1'] = Item(
      id: 'e1',
      type: calendarItemType,
      revision: 1,
      payload: {
        'role': 'event',
        'title': '季度发布会',
        'start_date': formatIsoDate(addDays(today, 3)),
        'end_date': formatIsoDate(addDays(today, 3)),
        'all_day': true,
      },
    );

    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('季度发布会').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('calendarEditRole-countdown')));
    await tester.pumpAndSettle();
    expect(CalendarEntry.fromItem(sync.items['e1']!)?.role, CalendarRole.countdown);
    expect(CalendarEntry.fromItem(sync.items['e1']!)?.countdownEnabled, isTrue);
  });

  test('taskProgress handles cyclic subtask links without overflowing and caps depth at 5', () {
    final a = TaskRecord(id: 'a', title: 'A', parentId: 'b');
    final b = TaskRecord(id: 'b', title: 'B', parentId: 'a');
    expect(taskProgress('a', {'a': a, 'b': b}), 0.0);

    // 7-deep chain: depth > 5 terminates cleanly without stack overflow.
    final chain = <String, TaskRecord>{};
    for (var i = 0; i < 7; i++) {
      chain['n$i'] = TaskRecord(
        id: 'n$i',
        title: 'N$i',
        parentId: i == 0 ? null : 'n${i - 1}',
        status: i == 6 ? TaskStatus.done : TaskStatus.todo,
      );
    }
    expect(() => taskProgress('n0', chain), returnsNormally);
  });

  test('compareTasks uses multi-key tie breaking for importance, due date, and case-insensitive title', () {
    final t1 = TaskRecord(id: '1', title: 'beta', importance: TaskImportance.high, dueAt: 2000);
    final t2 = TaskRecord(id: '2', title: 'Alpha', importance: TaskImportance.high, dueAt: 1000);
    final t3 = TaskRecord(id: '3', title: 'gamma', importance: TaskImportance.low, dueAt: 1000);
    final byId = {'1': t1, '2': t2, '3': t3};

    final byImp = [t1, t2, t3]..sort((a, b) => compareTasks(a, b, sort: TaskSort.importance, byId: byId));
    expect(byImp.map((t) => t.id).toList(), ['2', '1', '3']);

    final byDue = [t3, t2, t1]..sort((a, b) => compareTasks(a, b, sort: TaskSort.due, byId: byId));
    expect(byDue.map((t) => t.id).toList(), ['2', '3', '1']);

    final byTitle = [t1, t3, t2]..sort((a, b) => compareTasks(a, b, sort: TaskSort.title, byId: byId));
    expect(byTitle.map((t) => t.id).toList(), ['2', '1', '3']);
  });

  test('parseNaturalEvent supports ISO dates, MM/DD, digital HH:MM, mid-sentence dates, and bounds checks', () {
    final now = DateTime(2026, 12, 27, 9, 0);
    final iso = parseNaturalEvent('2026-12-30 15:30 架构评审', today: now)!;
    expect(iso.date, DateTime(2026, 12, 30));
    expect(iso.time, '15:30');
    expect(iso.title, '架构评审');

    final mid = parseNaturalEvent('和设计团队开会 明天 14:15', today: now)!;
    expect(mid.date, DateTime(2026, 12, 28));
    expect(mid.time, '14:15');
    expect(mid.title, '和设计团队开会');

    final slash = parseNaturalEvent('12/31 下午3:30 年终总结', today: now)!;
    expect(slash.date, DateTime(2026, 12, 31));
    expect(slash.time, '15:30');

    final bad = parseNaturalEvent('明天 25点99分 测试', today: now)!;
    expect(bad.time, isNull);
  });

  test('occurrencesInRange excludes cancelled tasks and labels completed tasks', () {
    final today = DateTime(2026, 12, 27);
    final items = [
      Item(
        id: 't-cancel',
        type: 'task',
        revision: 1,
        payload: TaskRecord(
          id: 't-cancel',
          title: '已取消的任务',
          status: TaskStatus.cancelled,
          dueAt: today.millisecondsSinceEpoch,
        ).toPayload(),
      ),
      Item(
        id: 't-done',
        type: 'task',
        revision: 1,
        payload: TaskRecord(
          id: 't-done',
          title: '已完成的任务',
          status: TaskStatus.done,
          dueAt: today.millisecondsSinceEpoch,
        ).toPayload(),
      ),
    ];
    final occ = occurrencesInRange(items: items, start: today, end: today, today: today);
    expect(occ.map((o) => o.itemId), ['t-done']);
    expect(occ.single.subtitle, contains('已完成'));
  });

  test('occurrencesInRange computes countdown subtitles relative to today, not occurrence date', () {
    final today = DateTime(2026, 12, 27);
    final tomorrow = DateTime(2026, 12, 28);
    final items = [
      Item(
        id: 'cd-tomorrow',
        type: calendarItemType,
        revision: 1,
        payload: {
          'role': 'countdown',
          'title': '正式版发布',
          'start_date': formatIsoDate(tomorrow),
          'end_date': formatIsoDate(tomorrow),
          'all_day': true,
          'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
        },
      ),
    ];
    final occ = occurrencesInRange(items: items, start: today, end: tomorrow, today: today);
    expect(occ.single.subtitle, '还有 1 天');
  });
}
