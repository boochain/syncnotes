import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/tasks/model.dart';

Item calendarItem({
  required String id,
  required String title,
  required CalendarRole role,
  required DateTime start,
  bool pinned = false,
  BillingInfo? billing,
  CountInfo? count,
}) {
  final entry = CalendarEntry(
    id: id,
    title: title,
    role: role,
    startDate: dateOnly(start),
    endDate: dateOnly(start),
    pinned: pinned,
    billing: billing,
    count: count,
    recur: role == CalendarRole.important ? const RecurRule(freq: RecurFreq.yearly) : const RecurRule(),
  );
  return Item(
    id: id,
    type: calendarItemType,
    revision: 1,
    payload: {'title': title, ...entry.toPayload()},
  );
}

SyncController signedSync(SharedPreferences prefs) {
  return SyncController(prefs: prefs, pollInterval: Duration.zero)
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('unsigned calendar shows the month board and does not request calendar permission', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageCalendar')), findsOneWidget);
    expect(find.byKey(const Key('calendarMonthGrid')), findsOneWidget);
    expect(find.byKey(const Key('calendarToday')), findsOneWidget);
    // The permission note lives in the 视图选项 menu, not as loose body text.
    expect(find.textContaining('不申请日历权限'), findsNothing);
    await tester.tap(find.byKey(const Key('calendarViewMenu')));
    await tester.pumpAndSettle();
    expect(find.text('不申请日历权限 · 提醒使用应用内本地通知，不写入系统日历'), findsOneWidget);
    expect(find.byKey(const Key('calendarLunarToggle')), findsOneWidget);
    expect(find.textContaining('将在后续里程碑接入'), findsNothing);
  });

  testWidgets('narrow calendar keeps a usable toolbar and stacked day list', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openDrawer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageCalendar')), findsOneWidget);
    expect(find.byKey(const Key('calendarMonthGrid')), findsOneWidget);
    expect(find.byKey(const Key('calendarViewMenu')), findsOneWidget);
    expect(find.byKey(const Key('calendarSelectedAgenda')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed-in calendar overlays a task read-only and opens events in the editor', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    final sync = signedSync(prefs);
    addTearDown(sync.dispose);

    final today = DateTime.now();
    sync.items['meet'] = calendarItem(id: 'meet', title: '评审会', role: CalendarRole.event, start: today);
    sync.items['sub'] = calendarItem(
      id: 'sub',
      title: '流媒体',
      role: CalendarRole.subscription,
      start: today,
      billing: const BillingInfo(amount: 18, currency: 'CNY', cycle: BillingCycle.monthly),
    );
    sync.items['trip'] = calendarItem(
      id: 'trip',
      title: '出发',
      role: CalendarRole.countdown,
      start: today.add(const Duration(days: 5)),
      count: const CountInfo(),
    );
    sync.items['task-1'] = Item(
      id: 'task-1',
      type: 'task',
      revision: 1,
      payload: TaskRecord(
        id: 'task-1',
        title: '交报告',
        dueAt: DateTime(today.year, today.month, today.day, 18).millisecondsSinceEpoch,
        allDay: false,
      ).toPayload(),
    );

    await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
      themeMode: ThemeMode.light,
      prefs: prefs,
      controller: sync,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();

    expect(find.text('评审会'), findsWidgets);
    expect(find.text('交报告'), findsWidgets);
    expect(find.text('流媒体'), findsWidgets);
    expect(find.textContaining('任务'), findsWidgets);

    await tester.tap(find.text('交报告').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskEditor')), findsOneWidget);
    // TaskEditor opens as a standalone fullscreen/right-pane page while Calendar
    // stays mounted offstage behind it so Back returns cleanly to the month grid.
    expect(find.byKey(const Key('pageCalendar'), skipOffstage: false), findsOneWidget);

    await tester.tap(find.byKey(const Key('taskBack')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskEditor')), findsNothing);
    expect(find.byKey(const Key('calendarMonthGrid')), findsOneWidget);

    await tester.tap(find.text('评审会').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarTitleField')), findsOneWidget);
    expect(find.byKey(const Key('calendarEditorBack')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarEditorBack')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarTitleField')), findsNothing);
    expect(find.byKey(const Key('calendarMonthGrid')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarView-week')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarWeekView')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarView-year')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarYearView')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarView-agenda')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarAgenda')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarView-subscriptions')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarSubscriptions')), findsOneWidget);
    expect(find.textContaining('本月应付'), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarView-countdowns')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarCountdowns')), findsOneWidget);
    expect(find.text('出发'), findsOneWidget);
  });

  testWidgets('新建 opens a role picker then the editor for a calendar item', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    final sync = signedSync(prefs);
    addTearDown(sync.dispose);

    await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
      themeMode: ThemeMode.light,
      prefs: prefs,
      controller: sync,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('calendarCreate')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarRole-event')), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendarRole-event')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarTitleField')), findsOneWidget);
    final created = sync.items.values.where((i) => i.type == calendarItemType).toList();
    expect(created, isNotEmpty);

    // Enable countdown on the ordinary schedule and verify it appears both on
    // the Calendar home page and the dedicated Countdown view.
    await tester.ensureVisible(find.byKey(const Key('calendarCountdownToggle')));
    await tester.tap(find.byKey(const Key('calendarCountdownToggle')));
    await tester.pump();
    expect(find.byKey(const Key('calendarCountdownPreview')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarEditorBack')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarHomeCountdowns')), findsOneWidget);
    expect(find.byKey(Key('homeCountdown-${created.first.id}')), findsOneWidget);

    await tester.tap(find.byKey(const Key('calendarHomeCountdownsAll')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarCountdowns')), findsOneWidget);
    expect(find.byKey(Key('countdownCard-${created.first.id}')), findsOneWidget);
    // Non-date views hide the inactive "< 今天 >" date stepper.
    expect(find.text('今天'), findsNothing);
    expect(CalendarEntry.fromItem(created.first)?.notes, isNull);
  });

  testWidgets('760px desktop keeps selected day agenda visible and +N never overlaps date', (tester) async {
    tester.view.physicalSize = const Size(760, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final todayIso = formatIsoDate(now);
    final extraEvents = [
      for (var i = 1; i <= 5; i++)
        Item(
          id: 'ev-crowd-$i',
          type: calendarItemType,
          revision: 1,
          payload: {
            'role': 'event',
            'title': '会议 $i',
            'start_date': todayIso,
            'end_date': todayIso,
            'all_day': true,
            'color': 'blue',
          },
        ),
    ];
    final sync = signedSync(prefs);
    for (final ev in extraEvents) {
      sync.items[ev.id] = ev;
    }
    addTearDown(sync.dispose);

    await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
      themeMode: ThemeMode.light,
      prefs: prefs,
      controller: sync,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('calendarSelectedAgenda')), findsOneWidget);
    final moreFinder = find.byKey(Key('calendarMore-$todayIso'));
    expect(moreFinder, findsOneWidget);
    final badgeRect = tester.getRect(find.byKey(const Key('calendarTodayBadge')));
    final moreRect = tester.getRect(moreFinder);
    expect(moreRect.top, greaterThanOrEqualTo(badgeRect.bottom - 1));
  });
}
