import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/calendar/billing.dart';
import 'package:syncnotes/calendar/countdown.dart';
import 'package:syncnotes/calendar/ics.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/reminders.dart';
import 'package:syncnotes/editor/attributed.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/document.dart';
import 'package:syncnotes/editor/page_session.dart';
import 'package:syncnotes/editor/page_tree.dart';
import 'package:syncnotes/sync/backup.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/transfers.dart';
import 'package:syncnotes/tasks/actions.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/tasks/plan.dart';
import 'package:syncnotes/tasks/quick_add.dart';
import 'package:syncnotes/theme/colors.dart';
import 'package:syncnotes/update/updater.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('PageSession resurrects trashed block lifecycle on undo after flush', () async {
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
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
    addTearDown(sync.dispose);

    sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, payload: {'title': 'Doc'});
    sync.items['b1'] = Item(id: 'b1', type: 'block', parentId: 'p1', revision: 1, payload: {'type': 'paragraph', 'text': 'first', 'order': 1000});
    sync.items['b2'] = Item(id: 'b2', type: 'block', parentId: 'p1', revision: 1, payload: {'type': 'paragraph', 'text': 'second', 'order': 2000});

    final session = PageSession(sync: sync, pageId: 'p1');
    addTearDown(session.dispose);
    await session.load();

    // Delete b2 and flush -> b2 becomes trashed in sync.items
    session.doc.deleteBlock('b2');
    session.markRemoved('b2');
    await session.flush(awaitSync: false);
    expect(sync.items['b2']!.lifecycle, Lifecycle.trashed);

    // Undo deletion and flush -> b2 MUST resurrect to Lifecycle.active!
    session.doc.undo();
    session.markBlockDirty('b2');
    await session.flush(awaitSync: false);
    expect(sync.items['b2']!.lifecycle, Lifecycle.active);
    expect(sync.items['b2']!.payload['text'], 'second');
  });

  test('EditorDocument refuses cyclic toggle reorder and guards cyclic visibleBlocks', () {
    final doc = EditorDocument(
      pageId: 'p1',
      blocks: [
        EditorBlock(id: 't1', type: BlockType.toggle, text: 'Parent', order: 1000),
        EditorBlock(id: 'c1', type: BlockType.paragraph, text: 'Child', order: 1000, parentBlockId: 't1'),
      ],
    );
    doc.reorderVisible(0, 1);
    expect(doc.byId('t1')!.parentBlockId, isNull);
    expect(doc.visibleBlocks().map((b) => b.id).toList(), ['t1', 'c1']);

    // Malformed cyclic parent links do not crash visibleBlocks.
    final cyclic = EditorDocument(
      pageId: 'p2',
      blocks: [
        EditorBlock(id: 'x', type: BlockType.toggle, text: 'X', order: 1000, parentBlockId: 'y'),
        EditorBlock(id: 'y', type: BlockType.toggle, text: 'Y', order: 2000, parentBlockId: 'x'),
        EditorBlock(id: 'root', type: BlockType.paragraph, text: 'Root', order: 3000),
      ],
    );
    expect(() => cyclic.visibleBlocks(), returnsNormally);
    expect(cyclic.visibleBlocks().map((b) => b.id), contains('root'));
  });

  testWidgets('AttributedController preserves active IME composition and underlines composing range', (tester) async {
    final block = EditorBlock(id: 'b1', type: BlockType.paragraph, text: '你好');
    final ctl = AttributedController(text: '你好');
    addTearDown(ctl.dispose);
    ctl.value = const TextEditingValue(
      text: '你好sh',
      selection: TextSelection.collapsed(offset: 4),
      composing: TextRange(start: 2, end: 4),
    );
    // Re-binding with stale block.text must NOT clobber active IME composition.
    ctl.bind(block, baseStyle: const TextStyle(fontSize: 15), colors: AppColors.light);
    expect(ctl.text, '你好sh');
    expect(ctl.value.composing, const TextRange(start: 2, end: 4));

    late TextSpan built;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            built = ctl.buildTextSpan(context: context, style: const TextStyle(fontSize: 15), withComposing: true);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(built.children, isNotNull);
    final composingSpan = built.children!.whereType<TextSpan>().firstWhere((s) => s.text == 'sh');
    expect(composingSpan.style?.decoration, TextDecoration.underline);
  });

  test('buildPageTree and descendantIds survive cyclic parent links safely', () {
    final items = {
      'a': Item(id: 'a', type: 'page', parentId: 'b', revision: 1, payload: {'title': 'Page A'}),
      'b': Item(id: 'b', type: 'page', parentId: 'a', revision: 1, payload: {'title': 'Page B'}),
      'f1': Item(id: 'f1', type: 'folder', parentId: 'f2', revision: 1, payload: {'title': 'F1'}),
      'f2': Item(id: 'f2', type: 'folder', parentId: 'f1', revision: 1, payload: {'title': 'F2'}),
    };
    final tree = buildPageTree(items, expanded: {'a', 'b'});
    expect(tree.map((e) => e.item.id).toSet(), {'a', 'b'});
    expect(descendantIds('f1', items), ['f2']);
  });

  test('TransferJob handles negative chunk-retry offsets and resets speed on retry', () {
    final queue = TransferQueue();
    final job = queue.add(TransferJob(id: 'j1', direction: TransferDirection.upload, name: 'a.bin', blobId: 'b1', total: 10000));
    final t0 = DateTime(2026, 12, 27, 12, 0, 0);
    job.note(0, t0);
    job.note(2048, t0.add(const Duration(seconds: 1)));
    expect(job.bytesPerSecond, greaterThan(0));

    // Chunk retry lowers doneBytes -> speed must never go negative.
    job.note(1024, t0.add(const Duration(seconds: 2)));
    expect(job.bytesPerSecond, 0);

    queue.fail(job, 'network error');
    expect(queue.retry('j1'), isTrue);
    expect(job.bytesPerSecond, 0);
  });

  test('subscriptionNextCharge respects cancelled/ended state and subscriptionTotals caps at endDate', () {
    final today = DateTime(2026, 12, 5);
    final cancelled = CalendarEntry(
      id: 's1',
      title: 'Cancelled Sub',
      role: CalendarRole.subscription,
      startDate: DateTime(2026, 1, 1),
      billing: const BillingInfo(amount: 50, currency: 'CNY', cycle: BillingCycle.monthly, status: BillingStatus.cancelled),
    );
    expect(subscriptionNextCharge(cancelled, today), isNull);

    final endingSoon = CalendarEntry(
      id: 's2',
      title: 'Weekly Ending Dec 10',
      role: CalendarRole.subscription,
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 10),
      billing: const BillingInfo(amount: 10, currency: 'CNY', cycle: BillingCycle.weekly),
    );
    // Weekly charges in Dec up to Dec 10 are Dec 1 and Dec 8 -> 20 CNY (not 50 CNY).
    final totals = subscriptionTotals([endingSoon], today);
    expect(totals.single.thisMonthDue, 20);
    expect(subscriptionNextCharge(endingSoon, DateTime(2026, 12, 9)), isNull);
  });

  test('importIcs ignores nested VALARM DESCRIPTION and SUMMARY properties', () {
    const ics = '''BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:alarm-test@example.com
DTSTART;VALUE=DATE:20261228
DTEND;VALUE=DATE:20261229
BEGIN:VALARM
ACTION:DISPLAY
SUMMARY:Alarm Title
DESCRIPTION:This is an event reminder
TRIGGER:-PT15M
END:VALARM
SUMMARY:Real Meeting
END:VEVENT
END:VCALENDAR''';
    final drafts = importIcs(ics);
    expect(drafts, hasLength(1));
    expect(drafts.single.title, 'Real Meeting');
    expect(drafts.single.notes, isEmpty);
  });

  test('yearly all-day anniversary on today shows 就是今天 and 25y future ranks before past', () {
    final now = DateTime(2026, 12, 27, 20, 15, 0);
    final birthday = CalendarEntry(
      id: 'bday',
      title: '生日',
      role: CalendarRole.important,
      allDay: true,
      startDate: DateTime(1996, 12, 27),
      recur: const RecurRule(freq: RecurFreq.yearly),
      count: const CountInfo(enabled: true, mode: CountMode.countdown, repeatYearly: true, showAge: true),
    );
    final live = liveCountdown(birthday, now)!;
    expect(live.isReached, isTrue);
    expect(live.isPast, isFalse);
    expect(live.statusLabel, '就是今天');
    expect(live.age, 30);

    // 25-year future (> 1<<29 sec) MUST rank ahead of yesterday's elapsed countdown.
    final items = [
      Item(
        id: 'past',
        type: calendarItemType,
        revision: 1,
        payload: {
          'role': 'countdown',
          'title': '已过期',
          'start_date': '2026-12-26',
          'all_day': true,
          'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
        },
      ),
      Item(
        id: 'far-future',
        type: calendarItemType,
        revision: 1,
        payload: {
          'role': 'countdown',
          'title': '25年后目标',
          'start_date': '2051-12-27',
          'all_day': true,
          'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
        },
      ),
    ];
    final sorted = activeCountdownEntries(items, now: now);
    expect(sorted.map((e) => e.id).toList(), ['far-future', 'past']);
  });

  test('planReminders caps subscription reminders at endDate and deduplicates/filters offsets', () {
    final now = DateTime(2026, 12, 1, 8, 0);
    final items = [
      Item(
        id: 'sub-end',
        type: calendarItemType,
        revision: 1,
        payload: {
          'role': 'subscription',
          'title': '短期会员',
          'start_date': '2026-12-01',
          'end_date': '2026-12-10',
          'all_day': true,
          'reminders': [0, 0, -2],
          'billing': const BillingInfo(amount: 10, currency: 'CNY', cycle: BillingCycle.weekly).toJson(),
        },
      ),
    ];
    final planned = planReminders(items: items, now: now, horizon: 60);
    // Only Dec 1 and Dec 8 fall on or before end_date Dec 10; duplicate 0 & negative -2 ignored.
    expect(planned.map((r) => r.date).toList(), [DateTime(2026, 12, 1), DateTime(2026, 12, 8)]);
  });

  test('rollRecurringTask resets checklist items and trackBlockAsTask ignores trashed task', () async {
    final now = DateTime(2026, 12, 27, 10, 0);
    final task = TaskRecord(
      id: 't-rec',
      title: '每周巡检',
      dueAt: DateTime(2026, 12, 27, 15, 30).millisecondsSinceEpoch,
      allDay: false,
      progressMode: ProgressMode.manual,
      manualProgress: 1.0,
      items: [ProgressItem(id: 'i1', title: '检查日志', done: true)],
      extra: {'recur': const RecurRule(freq: RecurFreq.weekly).toJson()},
    );
    expect(rollRecurringTask(task, now), isTrue);
    expect(task.items.single.done, isFalse);
    expect(task.manualProgress, 0);
    expect(DateTime.fromMillisecondsSinceEpoch(task.dueAt!), DateTime(2027, 1, 3, 15, 30));

    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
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
    addTearDown(sync.dispose);
    sync.items['old-task'] = Item(id: 'old-task', type: 'task', revision: 1, lifecycle: Lifecycle.trashed, payload: {'title': 'Old'});
    sync.items['blk1'] = Item(id: 'blk1', type: 'block', revision: 1, payload: {'type': 'todo', 'text': '跟进事项', 'task_id': 'old-task'});

    final tracked = await trackBlockAsTask(sync, blockId: 'blk1', title: '跟进事项');
    expect(tracked.id, isNot('old-task'));
    expect(tracked.lifecycle, Lifecycle.active);
    expect(sync.items['blk1']!.payload['task_id'], tracked.id);
  });

  test('parseQuickTask parses ISO YYYY-MM-DD and MM/DD dates cleanly', () {
    final now = DateTime(2026, 12, 27, 9, 0);
    final iso = parseQuickTask('2026-12-30 15:30 交周报 p1', now: now);
    expect(iso.title, '交周报');
    expect(iso.importance, TaskImportance.urgent);
    expect(iso.allDay, isFalse);
    expect(DateTime.fromMillisecondsSinceEpoch(iso.dueAt!), DateTime(2026, 12, 30, 15, 30));

    final slash = parseQuickTask('年终总结 12/31 18:00', now: now);
    expect(slash.title, '年终总结');
    expect(DateTime.fromMillisecondsSinceEpoch(slash.dueAt!), DateTime(2026, 12, 31, 18, 0));
  });

  test('decodeBackupZip supports Windows backslashes, rejects corrupt JSON cleanly, and selectTrashItems searches body/filename', () {
    final archive = Archive();
    final manifestBytes = utf8.encode(jsonEncode({
      'format': backupFormat,
      'format_version': backupFormatVersion,
      'protocol': 'syncnotes-9',
      'exported_at': 1,
    }));
    final itemsBytes = utf8.encode(jsonEncode([
      Item(id: 'i1', type: 'note', revision: 1, payload: {'title': 'Win'}).toJson(),
    ]));
    archive.addFile(ArchiveFile(r'syncnotes-backup-9\manifest.json', manifestBytes.length, manifestBytes));
    archive.addFile(ArchiveFile(r'syncnotes-backup-9\items.json', itemsBytes.length, itemsBytes));
    final zipBytes = ZipEncoder().encode(archive);

    expect(zipManifestFormat(zipBytes), backupFormat);
    final pack = decodeBackupZip(zipBytes);
    expect(pack.items.single.id, 'i1');

    // Corrupt items.json throws BackupException instead of raw FormatException.
    final badArchive = Archive();
    badArchive.addFile(ArchiveFile('syncnotes-backup-9/manifest.json', manifestBytes.length, manifestBytes));
    final corrupt = utf8.encode('{bad json');
    badArchive.addFile(ArchiveFile('syncnotes-backup-9/items.json', corrupt.length, corrupt));
    expect(() => decodeBackupZip(ZipEncoder().encode(badArchive)), throwsA(isA<BackupException>()));

    final trashedFile = Item(
      id: 'f1',
      type: 'file',
      revision: 1,
      lifecycle: Lifecycle.trashed,
      payload: {'title': '文档', 'filename': '年度合同.pdf', 'body': '法务审批件'},
    );
    expect(selectTrashItems(items: [trashedFile], query: '年度合同'), hasLength(1));
    expect(selectTrashItems(items: [trashedFile], query: '法务审批'), hasLength(1));
  });

  test('compareSemver orders stable above pre-release and handles double-digit minor/patch', () {
    expect(compareSemver('0.9.10', '0.9.9'), greaterThan(0));
    expect(compareSemver('1.0.0', '1.0.0-beta.1'), greaterThan(0));
    expect(compareSemver('1.0.0-rc.1', '1.0.0-beta.2'), greaterThan(0));
    expect(compareSemver('1.0.0-beta.10', '1.0.0-beta.2'), greaterThan(0));
    expect(compareSemver('v1.0.0', '1.0.0'), 0);
  });
}
