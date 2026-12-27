import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/calendar/billing.dart';
import 'package:syncnotes/calendar/ics.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/editor/attributed.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/document.dart';
import 'package:syncnotes/editor/page_session.dart';
import 'package:syncnotes/editor/page_tree.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/transfers.dart';
import 'package:syncnotes/theme/colors.dart';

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
}
