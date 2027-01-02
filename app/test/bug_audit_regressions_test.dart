import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/calendar/billing.dart';
import 'package:syncnotes/calendar/countdown.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/natural.dart';
import 'package:syncnotes/calendar/occurrences.dart';
import 'package:syncnotes/calendar/reminders.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/document.dart';
import 'package:syncnotes/editor/find.dart';
import 'package:syncnotes/editor/markdown.dart';
import 'package:syncnotes/editor/markdown_import.dart';
import 'package:syncnotes/editor/page_session.dart';
import 'package:syncnotes/editor/spans.dart';
import 'package:flutter/cupertino.dart';
import 'package:syncnotes/studio/studio_auth.dart';
import 'package:syncnotes/studio/studio_theme.dart';
import 'package:syncnotes/studio/views/studio_schedule_editor.dart';
import 'package:syncnotes/platform/open_path_io.dart';
import 'package:syncnotes/sync/app_lock.dart';
import 'package:syncnotes/sync/backup.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/sync/transport.dart';
import 'package:syncnotes/sync/url.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/tasks/quick_add.dart';

Future<(SharedPreferences, SyncController)> _mockSync() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final sync = SyncController(prefs: prefs, pollInterval: Duration.zero, liveUpdates: false)
    ..ready = true
    ..session = Session(
      serverUrl: 'http://127.0.0.1:7700',
      userId: 'u_reg',
      username: 'ben',
      deviceId: 'dev_reg',
      deviceName: 'Test',
      accessToken: 'tok_a',
      accessExpiresAt: DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch,
      refreshToken: 'tok_r',
      cursor: 'r:42',
    )
    ..status = SyncStatus.online;
  return (prefs, sync);
}

void main() {
  group('Batch 1: Sync, Transport, Crypto & Platform Regressions', () {
    test('P0-02: Transport.open rejects both forged health pin and MITM pubkey swap against pinnedPin', () async {
      final goodPub = List<int>.filled(32, 7);
      final spoofPub = List<int>.filled(32, 9);
      final goodPin = await Transport.pinFor(goodPub);
      final spoofPin = await Transport.pinFor(spoofPub);

      // Case A: Server claims goodPin in JSON, but supplies mismatched spoofPub!
      final forgedClient = MockClient((req) async {
        if (req.url.path == '/health') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'protocol': 'syncnotes-9',
              'version': '0.9.10',
              'transport': {'pub': base64Encode(spoofPub), 'pin': goodPin},
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });
      final t1 = Transport(baseUrl: 'http://127.0.0.1:7700', httpClient: forgedClient, pinnedPin: goodPin);
      await expectLater(t1.open(), throwsA(isA<StateError>()));
      t1.close();

      // Case B: MITM supplies self-consistent spoofPub + spoofPin, must trip TOFU PinMismatch!
      final mitmClient = MockClient((req) async {
        if (req.url.path == '/health') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'protocol': 'syncnotes-9',
              'version': '0.9.10',
              'transport': {'pub': base64Encode(spoofPub), 'pin': spoofPin},
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });
      final t2 = Transport(baseUrl: 'http://127.0.0.1:7700', httpClient: mitmClient, pinnedPin: goodPin);
      await expectLater(t2.open(), throwsA(isA<PinMismatch>()));
      t2.close();
    });

    test('P0-03: descendantIds with trashed lifecycles restores and purges child blocks and folder files', () {
      final items = <String, Item>{
        'page1': Item(id: 'page1', type: 'page', revision: 1, lifecycle: Lifecycle.trashed),
        'blk1': Item(id: 'blk1', type: 'block', revision: 1, parentId: 'page1', lifecycle: Lifecycle.trashed),
        'blk2': Item(id: 'blk2', type: 'block', revision: 1, parentId: 'blk1', lifecycle: Lifecycle.trashed),
        'activeOther': Item(id: 'activeOther', type: 'block', revision: 1, parentId: 'page1', lifecycle: Lifecycle.active),
      };

      expect(descendantIds('page1', items), equals(['activeOther']));
      expect(
        descendantIds('page1', items, lifecycles: const {Lifecycle.trashed}),
        unorderedEquals(['blk1', 'blk2']),
      );
      expect(
        descendantIds('page1', items, lifecycles: const {Lifecycle.active, Lifecycle.trashed}),
        unorderedEquals(['blk1', 'blk2', 'activeOther']),
      );
    });

    test('P0-04: resolveConflict(keepCopy: true) preserves original page blocks when copy has none', () async {
      final (_, sync) = await _mockSync();
      final now = DateTime.now().millisecondsSinceEpoch;
      sync.items['orig'] = Item(
        id: 'orig',
        type: 'page',
        revision: 2,
        payload: const {'title': 'Doc', 'body': 'Server version'},
        updatedAt: now,
        createdAt: now,
      );
      sync.items['b1'] = Item(
        id: 'b1',
        type: 'block',
        revision: 1,
        parentId: 'orig',
        payload: const {'kind': 'paragraph', 'text': 'Important paragraph'},
        updatedAt: now,
        createdAt: now,
      );
      sync.items['copy'] = Item(
        id: 'copy',
        type: 'page',
        revision: 1,
        payload: const {'title': 'Doc (Local)', 'body': 'Local edit', 'conflict_of': 'orig'},
        updatedAt: now,
        createdAt: now,
      );

      await sync.resolveConflict('copy', keepCopy: true);

      // Original block must remain active so keeping a body-only conflict copy never wipes blocks.
      expect(sync.items['b1']?.lifecycle, Lifecycle.active);
      expect(sync.items['copy']?.lifecycle, Lifecycle.trashed);
      expect(sync.items['orig']?.payload['body'], 'Local edit');
    });

    test('P1-05: sanitizeOpenFileName neutralizes Windows reserved names and trailing dots', () {
      expect(sanitizeOpenFileName('CON'), '_CON');
      expect(sanitizeOpenFileName('nul.txt'), '_nul.txt');
      expect(sanitizeOpenFileName('COM1.pdf'), '_COM1.pdf');
      expect(sanitizeOpenFileName('report...  '), 'report');
      expect(sanitizeOpenFileName('a/b:c*d?e.png'), 'a_b_c_d_e.png');
      expect(sanitizeOpenFileName('...'), 'file');
    });

    test('P1-06: normalizeServer handles IPv6 loopback and bracketed addresses', () {
      expect(normalizeServer('[::1]:7700'), 'http://[::1]:7700');
      expect(normalizeServer('::1'), 'http://::1');
      expect(normalizeServer('127.0.0.1:7700/'), 'http://127.0.0.1:7700');
      expect(normalizeServer('notes.example.com/'), 'https://notes.example.com');
    });

    test('P1-06: AppSettings.globalRead short-circuits local unread override', () async {
      final (_, sync) = await _mockSync();
      await sync.appSettings.setGlobalRead(false);
      final item = Item(
        id: 'm_read',
        type: 'message',
        revision: 1,
        payload: const {'text': 'hello', 'unread': true},
      );
      await sync.markItemRead(item, unread: false);
      expect(sync.itemAppearsUnread(item), isFalse);

      // Enabling globalRead must honor the server payload's unread flag directly.
      await sync.appSettings.setGlobalRead(true);
      expect(sync.itemAppearsUnread(item), isTrue);
    });

    test('Live-soak polish: typeLabel localizes calendar and selectTrashItems excludes internal blocks', () {
      expect(typeLabel('calendar'), '日程');
      final trashed = selectTrashItems(items: [
        Item(id: 'ev1', type: 'calendar', revision: 1, lifecycle: Lifecycle.trashed, payload: const {'title': '会议'}),
        Item(id: 'blk1', type: 'block', revision: 1, lifecycle: Lifecycle.trashed, payload: const {'text': ''}),
      ]);
      expect(trashed.map((i) => i.id), ['ev1']);
    });
  });

  group('Batch 2: Calendar, Countdowns, Subscriptions, Reminders & Tasks Regressions', () {
    test('P0-08: Lunar yearly birthday generates Gregorian occurrences and live countdown', () {
      final lunarBirthday = Item(
        id: 'cal_lunar',
        type: calendarItemType,
        revision: 1,
        payload: CalendarEntry(
          id: 'cal_lunar',
          title: '农历生日',
          role: CalendarRole.important,
          startDate: DateTime(2025, 1, 29), // 2025 正月初一
          allDay: true,
          recur: const RecurRule(freq: RecurFreq.yearly, lunar: true),
          count: const CountInfo(enabled: true, mode: CountMode.countdown, repeatYearly: true),
        ).toPayload(),
      );

      // 2026 正月初一 is 2026-02-17
      final occ = occurrencesInRange(
        items: [lunarBirthday],
        start: DateTime(2026, 2, 1),
        end: DateTime(2026, 2, 28),
        today: DateTime(2026, 2, 1),
      );
      expect(occ.map((o) => formatIsoDate(o.date)), contains('2026-02-17'));

      final entry = CalendarEntry.fromItem(lunarBirthday)!;
      final live = liveCountdown(entry, DateTime(2026, 2, 10, 12));
      expect(live, isNotNull);
      expect(formatIsoDate(live!.target), '2026-02-17');
      expect(live.isPast, isFalse);
    });

    test('P1-07: Silent & expired subscriptions do not render occurrences; non-auto-renew marks pending', () {
      final pausedSub = Item(
        id: 'sub_paused',
        type: calendarItemType,
        revision: 1,
        payload: CalendarEntry(
          id: 'sub_paused',
          title: 'Paused',
          role: CalendarRole.subscription,
          startDate: DateTime(2026, 1, 10),
          billing: const BillingInfo(cycle: BillingCycle.monthly, status: BillingStatus.paused),
        ).toPayload(),
      );
      final manualSub = CalendarEntry(
        id: 'sub_manual',
        title: 'Manual',
        role: CalendarRole.subscription,
        startDate: DateTime(2026, 1, 10),
        billing: const BillingInfo(cycle: BillingCycle.monthly, autoRenew: false, status: BillingStatus.active),
      );
      final paidToday = CalendarEntry(
        id: 'sub_paid',
        title: 'PaidToday',
        role: CalendarRole.subscription,
        startDate: DateTime(2026, 1, 10),
        billing: BillingInfo(
          cycle: BillingCycle.monthly,
          autoRenew: true,
          status: BillingStatus.active,
          lastPaid: DateTime(2026, 2, 10),
        ),
      );

      final occ = occurrencesInRange(
        items: [pausedSub],
        start: DateTime(2026, 1, 1),
        end: DateTime(2026, 6, 30),
        today: DateTime(2026, 2, 1),
      );
      expect(occ, isEmpty);

      // Past anchor without lastPaid on non-auto-renew -> pending.
      expect(subscriptionStatus(manualSub, DateTime(2026, 2, 15)), BillingStatus.pending);
      // Paid today -> next charge advances to next month, not today!
      expect(formatIsoDate(subscriptionNextCharge(paidToday, DateTime(2026, 2, 10))!), '2026-03-10');
    });

    test('P1-08: Explicit empty reminders [] produces zero reminders; CountMode.countup future date is safe', () {
      final silentEvent = Item(
        id: 'ev_silent',
        type: calendarItemType,
        revision: 1,
        payload: {
          'title': '无提醒会议',
          'role': 'event',
          'start_date': '2026-05-20',
          'all_day': true,
          'reminders': <int>[],
        },
      );
      final plan = planReminders(items: [silentEvent], now: DateTime(2026, 5, 1, 8));
      expect(plan, isEmpty);

      final futureCountup = CalendarEntry(
        id: 'cu1',
        title: '纪念日',
        role: CalendarRole.countdown,
        startDate: DateTime(2026, 6, 10),
        count: const CountInfo(enabled: true, mode: CountMode.countup),
      );
      final readout = countDisplay(futureCountup, DateTime(2026, 6, 1));
      expect(readout, isNotNull);
      expect(readout!.days, -9);
      expect(readout.label, '还有 9 天');
      expect(readout.label, isNot(contains('-9')));
    });

    test('P1-09: Bare weekday looks forward and parseQuickTask supports time-before-date', () {
      // 2026-05-14 is Thursday; "周一" should resolve forward to 2026-05-18 (not past Monday 05-11).
      final parsed = parseNaturalEvent('周一 团队例会', today: DateTime(2026, 5, 14, 10));
      expect(parsed, isNotNull);
      expect(formatIsoDate(parsed!.date), '2026-05-18');

      final qt = parseQuickTask('14:30 明天 提交上线清单', now: DateTime(2026, 5, 14, 10));
      expect(qt.dueAt, isNotNull);
      final dt = DateTime.fromMillisecondsSinceEpoch(qt.dueAt!);
      expect(dt.year, 2026);
      expect(dt.month, 5);
      expect(dt.day, 15);
      expect(dt.hour, 14);
      expect(dt.minute, 30);
    });
  });

  group('Batch 3: Block Editor & Markdown Regressions', () {
    test('P0-06: PageSession.close() flushes edits made while previous flush is in-flight', () async {
      final (_, sync) = await _mockSync();
      final page = await sync.createNote(title: 'Draft');
      final session = PageSession(sync: sync, pageId: page.id);
      await session.load();

      final firstId = session.doc.blocks.first.id;
      session.doc.setText(firstId, 'First version');
      session.markBlockDirty(firstId);
      final firstFlush = session.flush(awaitSync: false);
      // Edit again immediately before firstFlush completes.
      session.doc.setText(firstId, 'Final version');
      session.markBlockDirty(firstId);
      await Future.wait([firstFlush, session.close()]);

      final savedBlocks = sync.items.values
          .where((i) => i.type == 'block' && i.parentId == page.id && i.lifecycle == Lifecycle.active)
          .toList();
      expect(savedBlocks.any((b) => (b.payload['text'] ?? '') == 'Final version'), isTrue);
    });

    test('P1-11: Splitting expanded toggle creates paragraph child instead of infinite nested toggle', () {
      final doc = EditorDocument(
        pageId: 'p1',
        title: 'Test',
        blocks: [
          EditorBlock(id: 't1', type: BlockType.toggle, text: 'Header', collapsed: false),
        ],
      );
      final created = doc.split('t1', 6);
      expect(created.type, BlockType.paragraph);
      expect(created.parentBlockId, 't1');
    });

    test('P1-12: toggleMarks yields canonical non-overlapping spans and inline code roundtrips safely', () {
      var spans = toggleMarks(const [], start: 0, end: 6, mark: 'bold');
      spans = toggleMarks(spans, start: 3, end: 9, mark: 'italic');
      // Verify strictly sorted, non-overlapping spans
      for (var i = 1; i < spans.length; i++) {
        expect(spans[i].start, greaterThanOrEqualTo(spans[i - 1].end));
      }

      final b = EditorBlock(
        id: 'c1',
        type: BlockType.paragraph,
        text: r'Run a*b_c\d now',
        spans: [InlineSpanMark(start: 4, end: 11, marks: const {'code'})],
      );
      final doc = EditorDocument(pageId: 'p_md', title: 'Title', blocks: [b]);
      final md = exportPageMarkdown(doc);
      expect(md, contains(r'`a*b_c\d`'));
      final (parsedText, parsedSpans) = parseInline(r'Run `a*b_c\d` now');
      expect(parsedText, r'Run a*b_c\d now');
      expect(parsedSpans.single.marks, contains('code'));
    });

    test('P1-13: findInBlocks handles Unicode case folding (Turkish İ) without out-of-range offsets', () {
      final blocks = [
        EditorBlock(id: 'u1', type: BlockType.paragraph, text: 'İstanbul is great'),
      ];
      final hits = findInBlocks(blocks, 'great');
      expect(hits.length, 1);
      expect(blocks[0].text.substring(hits.first.start, hits.first.end), 'great');
    });
  });

  group('Batch 4: Studio UI, Shell & Theme Isolation Regressions', () {
    testWidgets('P0-15: Legacy UI does NOT receive StudioConfigScope overrides', (tester) async {
      final (prefs, sync) = await _mockSync();
      await prefs.setString(AppSettings.uiModeKey, 'legacy');
      await tester.binding.setSurfaceSize(const Size(1280, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        SyncNotesApp(
          themeMode: ThemeMode.dark,
          prefs: prefs,
          controller: sync,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();

      // Legacy shell should render without StudioConfigScope in ancestor tree.
      expect(find.byKey(const Key('studioWorkspaceShell')), findsNothing);
      final ctx = tester.element(find.byType(Navigator).first);
      expect(StudioConfigScope.maybeOf(ctx), isNull);
    });

    testWidgets('P0-09: Trashing active task in StudioTaskInspector exits cleanly with zero RangeError', (tester) async {
      final (prefs, sync) = await _mockSync();
      final now = DateTime.now().millisecondsSinceEpoch;
      sync.items['t_del'] = Item(
        id: 't_del',
        type: 'task',
        revision: 1,
        payload: TaskRecord(id: 't_del', title: '待删除任务').toPayload(),
        updatedAt: now,
        createdAt: now,
      );

      await tester.binding.setSurfaceSize(const Size(1280, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        SyncNotesApp(
          themeMode: ThemeMode.light,
          prefs: prefs,
          controller: sync,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();

      // Navigate to Tasks and verify right-pane live inspector is open.
      await tester.tap(find.byKey(const Key('studioNav-tasks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('studioTaskRow-t_del')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('studioTaskInspector')), findsOneWidget);

      // Tap Trash icon inside the live inspector -> must trash cleanly with zero RangeError!
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('studioTaskInspector')),
          matching: find.byIcon(CupertinoIcons.trash),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('studioTaskInspector')), findsNothing);
      expect(sync.items['t_del']?.lifecycle, Lifecycle.trashed);
    });

    testWidgets('P0-12: StudioScheduleEditor preserves multi-day endDate, BillingInfo, and JPY currency', (tester) async {
      final (_, sync) = await _mockSync();
      final subItem = Item(
        id: 'sub_jpy',
        type: calendarItemType,
        revision: 1,
        payload: CalendarEntry(
          id: 'sub_jpy',
          title: 'Tokyo VPS',
          role: CalendarRole.subscription,
          startDate: DateTime(2026, 3, 1),
          billing: BillingInfo(
            cycle: BillingCycle.yearly,
            interval: 2,
            autoRenew: false,
            amount: 5500,
            currency: 'JPY',
            status: BillingStatus.trial,
            trialEnds: DateTime(2026, 3, 15),
            url: 'https://example.jp',
          ),
        ).toPayload(),
      );
      sync.items['sub_jpy'] = subItem;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildStudioTheme(Brightness.light),
          home: StudioScheduleEditor(sync: sync, item: subItem, onClose: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Edit title and save -> verify non-edited billing metadata stays intact.
      await tester.enterText(find.byType(TextField).first, 'Tokyo VPS Renewed');
      await tester.tap(find.byKey(const Key('studioScheduleEditorDone')));
      await tester.pumpAndSettle();

      final saved = CalendarEntry.fromItem(sync.items['sub_jpy']!)!;
      expect(saved.title, 'Tokyo VPS Renewed');
      expect(saved.billing?.currency, 'JPY');
      expect(saved.billing?.interval, 2);
      expect(saved.billing?.autoRenew, isFalse);
      expect(saved.billing?.url, 'https://example.jp');
      expect(formatIsoDate(saved.billing!.trialEnds!), '2026-03-15');
    });

    testWidgets('P0-11: StudioAppLockGate keeps child state alive while locked in Stack overlay', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final lock = AppLock(prefs, derive: (pin, salt) async => 'test:$pin:${salt.length}');
      await lock.setPin('1234');

      final childKey = GlobalKey<_CounterProbeState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildStudioTheme(Brightness.light),
          home: StudioAppLockGate(
            lock: lock,
            initiallyLocked: false,
            child: _CounterProbe(key: childKey),
          ),
        ),
      );
      await tester.pumpAndSettle();
      childKey.currentState!.increment();
      expect(childKey.currentState!.count, 1);

      // Simulate app background -> lock gate covers child without unmounting it.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(find.byKey(const Key('studioAppLockScreen')), findsOneWidget);
      expect(childKey.currentState!.count, 1);

      // Resume foreground -> lock screen remains up; unlock with PIN -> child state is still 1!
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.enterText(find.byType(TextField), '1234');
      await tester.pump();
      await tester.tap(find.text('解锁'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('studioAppLockScreen')), findsNothing);
      expect(childKey.currentState!.count, 1);
    });
  });
}

class _CounterProbe extends StatefulWidget {
  const _CounterProbe({super.key});
  @override
  State<_CounterProbe> createState() => _CounterProbeState();
}

class _CounterProbeState extends State<_CounterProbe> {
  int count = 0;
  void increment() => setState(() => count++);
  @override
  Widget build(BuildContext context) => Scaffold(body: Text('count=$count'));
}
