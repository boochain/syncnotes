// Month grid: subscriptions and multi-day events are drawn as continuous bars.
// Set SUBCAL_SHOTS=/some/dir to also write PNG screenshots of the grid.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/spans.dart';
import 'package:syncnotes/pages/calendar_bars.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';

Item sub(String id, DateTime start, {DateTime? end, String? color, double amount = 15, BillingStatus status = BillingStatus.active}) {
  final entry = CalendarEntry(
    id: id,
    title: id,
    role: CalendarRole.subscription,
    startDate: start,
    endDate: end,
    color: color,
    billing: BillingInfo(amount: amount, currency: 'CNY', status: status),
  );
  return Item(id: id, type: calendarItemType, revision: 1, payload: {'title': id, ...entry.toPayload()});
}

Item trip(String id, DateTime start, DateTime end) {
  final entry = CalendarEntry(id: id, title: id, role: CalendarRole.event, startDate: start, endDate: end);
  return Item(id: id, type: calendarItemType, revision: 1, payload: {'title': id, ...entry.toPayload()});
}

SyncController signed(SharedPreferences prefs) {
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

Finder barsOf(String itemId) => find.byWidgetPredicate((w) => w is MonthBarSegment && w.segment.span.itemId == itemId);

Future<void> openMonth(
  WidgetTester tester,
  SyncController sync,
  SharedPreferences prefs, {
  required Size size,
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: mode, prefs: prefs, controller: sync, pollInterval: Duration.zero));
  await tester.pumpAndSettle();
  if (size.width < 700) {
    await tester.tap(find.byKey(const Key('openDrawer')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(const Key('sidebarCalendar')));
  await tester.pumpAndSettle();
}

Future<void> shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SUBCAL_SHOTS'];
  if (dir == null || dir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.ancestor(of: find.byKey(const Key('pageCalendar')), matching: find.byType(RepaintBoundary)).first,
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// A Monday near the start of the current month, so a 10-day span is two rows.
DateTime mondayInMonth() {
  final now = DateTime.now();
  var d = DateTime(now.year, now.month, 6);
  while (d.weekday != DateTime.monday) {
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return d;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a 10-day subscription is two bars, not ten dots under the days', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signed(prefs);
    addTearDown(sync.dispose);
    final start = mondayInMonth(); // Monday .. Wednesday next week = 10 days
    sync.items['影视会员'] = sub('影视会员', start, end: addDays(start, 9));
    await openMonth(tester, sync, prefs, size: const Size(1280, 800));

    final segs = tester.widgetList<MonthBarSegment>(barsOf('影视会员')).toList();
    expect(segs, hasLength(2));
    // The first piece is cut flat on the right, the second flat on the left;
    // together they cover exactly ten days.
    expect(segs[0].segment.continuesAfter, isTrue);
    expect(segs[1].segment.continuesBefore, isTrue);
    expect(segs[0].segment.length + segs[1].segment.length, 10);
    // One label per row piece, no per-day chips.
    expect(find.textContaining('影视会员 · CNY 15'), findsNWidgets(2));
    // Same lane in both rows: same height inside their rows.
    expect(segs[0].segment.lane, segs[1].segment.lane);
    expect(tester.takeException(), isNull);
    await shot(tester, 'month-desktop-light');
  });

  testWidgets('tapping a bar opens the subscription editor', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signed(prefs);
    addTearDown(sync.dispose);
    final start = mondayInMonth();
    sync.items['影视会员'] = sub('影视会员', start, end: addDays(start, 9));
    await openMonth(tester, sync, prefs, size: const Size(1280, 800));

    await tester.tap(barsOf('影视会员').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calendarTitleField')), findsOneWidget);
  });

  testWidgets('bars line up edge to edge and keep a lane across rows', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signed(prefs);
    addTearDown(sync.dispose);
    final start = mondayInMonth();
    sync.items['a'] = sub('a', addDays(start, -8));
    sync.items['b'] = sub('b', addDays(start, 2), end: addDays(start, 16), color: 'green');
    await openMonth(tester, sync, prefs, size: const Size(1280, 800));

    final b = barsOf('b');
    expect(b, findsNWidgets(3));
    final grid = tester.getRect(find.byKey(const Key('calendarMonthGrid')));
    // The middle piece is cut flat at both ends and runs the full grid width.
    final middle = tester.getRect(b.at(1));
    expect(middle.left, closeTo(grid.left, 0.5));
    expect(middle.right, closeTo(grid.right, 0.5));
    // Each bar keeps one lane through every row, and the two bars differ.
    final laneA = tester.widgetList<MonthBarSegment>(barsOf('a')).map((s) => s.segment.lane).toSet();
    final laneB = tester.widgetList<MonthBarSegment>(b).map((s) => s.segment.lane).toSet();
    expect(laneA, hasLength(1));
    expect(laneB, hasLength(1));
    expect(laneA.single, isNot(laneB.single));
    // Pieces of one bar sit at the same offset inside their rows.
    final rowH = tester.getRect(b.at(1)).top - tester.getRect(b.at(0)).top;
    expect(tester.getRect(b.at(2)).top - tester.getRect(b.at(1)).top, closeTo(rowH, 0.5));
  });

  testWidgets('a cancelled subscription ends where its paid cycle ends', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signed(prefs);
    addTearDown(sync.dispose);
    final start = mondayInMonth();
    // Use -55 days so the single paid cycle always ends strictly before the
    // leading days of any 42-cell month grid (e.g. Jan 2027 starting Dec 28).
    sync.items['old'] = sub('old', addDays(start, -55), status: BillingStatus.cancelled);
    await openMonth(tester, sync, prefs, size: const Size(1280, 800));
    // Cancelled with nothing paid recorded: only the first cycle was ever paid for.
    expect(barsOf('old'), findsNothing);
  });

  testWidgets('too many bars fold into +N and tapping +N selects that day', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signed(prefs);
    addTearDown(sync.dispose);
    final start = mondayInMonth();
    for (var i = 0; i < 8; i++) {
      sync.items['s$i'] = sub('s$i', addDays(start, i % 2), end: addDays(start, 8));
    }
    await openMonth(tester, sync, prefs, size: const Size(1280, 800));

    final more = find.byKey(Key('calendarMore-${formatIsoDate(start)}'));
    expect(more, findsOneWidget);
    expect((tester.widget(more) as Text).data, startsWith('+'));
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.textContaining(formatIsoDate(start)), findsWidgets);
    expect(find.textContaining('当天'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shot(tester, 'month-desktop-overflow');
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('phone width with ${scale}x text has no overflow and still draws bars', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final sync = signed(prefs);
      addTearDown(sync.dispose);
      final start = mondayInMonth();
      sync.items['影视会员'] = sub('影视会员', start, end: addDays(start, 9));
      sync.items['trip'] = trip('出差', addDays(start, 3), addDays(start, 6));
      sync.items['音乐'] = sub('音乐', addDays(start, -20), amount: 11, color: 'purple');
      await openMonth(tester, sync, prefs, size: const Size(390, 844), textScale: scale);
      expect(barsOf('影视会员'), findsWidgets);
      expect(tester.takeException(), isNull);
      if (scale == 1.0) await shot(tester, 'month-phone-light');
    });
  }

  testWidgets('dark theme desktop renders without errors', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signed(prefs);
    addTearDown(sync.dispose);
    final start = mondayInMonth();
    sync.items['影视会员'] = sub('影视会员', start, end: addDays(start, 9));
    sync.items['trip'] = trip('出差', addDays(start, 3), addDays(start, 11));
    sync.items['音乐'] = sub('音乐', addDays(start, -20), amount: 11);
    sync.items['云盘'] = sub('云盘', addDays(start, 5), amount: 6, status: BillingStatus.paused);
    await openMonth(tester, sync, prefs, size: const Size(1280, 800), mode: ThemeMode.dark);
    expect(tester.takeException(), isNull);
    await shot(tester, 'month-desktop-dark');
  });

  test('only a true start or end leaves a gap at the cell edge', () {
    final placed = packLanes([
      BarSpan(key: 'k', itemId: 'k', title: 'k', role: CalendarRole.event, start: DateTime(2026, 2, 4), end: DateTime(2026, 2, 13)),
    ], gridStart: DateTime(2026, 1, 26), dayCount: 42);
    final segs = splitRows(placed, gridStart: DateTime(2026, 1, 26));
    final first = barSegmentRect(segs[0], 100);
    final second = barSegmentRect(segs[1], 100);
    expect(first.left, 200 + barEndInset);
    expect(first.left + first.width, 700, reason: 'flat at the week break');
    expect(second.left, 0, reason: 'continues from the row above');
    expect(second.left + second.width, 500 - barEndInset);
  });
}
