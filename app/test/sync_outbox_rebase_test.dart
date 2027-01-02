import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<SyncController> controller() async {
    final prefs = await SharedPreferences.getInstance();
    final c = SyncController(prefs: prefs, pollInterval: Duration.zero);
    addTearDown(c.dispose);
    return c;
  }

  test('edits before the first ack collapse into one change', () async {
    final c = await controller();
    c.items['a'] = Item(
      id: 'a',
      type: 'message',
      revision: 0,
      payload: const {'text': '草稿'},
      pending: true,
    );
    c.outbox.add(
      Change(
        id: 'a',
        type: 'message',
        baseRevision: 0,
        clientMutationId: 'm-create',
        payload: const {'text': '草稿'},
      ),
    );

    await c.enqueueUpdate('a', payload: const {'text': '定稿'}, flush: false);

    expect(c.outbox, hasLength(1));
    expect(c.outbox.single.clientMutationId, 'm-create');
    expect(c.outbox.single.baseRevision, 0);
    expect(c.outbox.single.payload['text'], '定稿');
    expect(c.items['a']!.payload['text'], '定稿');
  });

  test('an ack rebases a follow-up edit instead of dropping it', () async {
    final c = await controller();
    c.items['a'] = Item(
      id: 'a',
      type: 'message',
      revision: 4,
      payload: const {'text': '旧'},
      pending: true,
    );
    c.outbox.add(
      Change(
        id: 'a',
        type: 'message',
        baseRevision: 4,
        clientMutationId: 'm-inflight',
        payload: const {'text': '第一稿'},
      ),
    );
    c.debugSetInFlight(['m-inflight']);

    await c.enqueueUpdate('a', payload: const {'text': '第二稿'}, flush: false);
    expect(c.outbox, hasLength(2));

    c.debugApplyServerItem(
      Item(
        id: 'a',
        type: 'message',
        revision: 5,
        payload: const {'text': '第一稿'},
        lastMutationId: 'm-inflight',
      ),
    );

    expect(c.outbox, hasLength(1));
    expect(c.outbox.single.baseRevision, 5);
    expect(c.outbox.single.payload['text'], '第二稿');
    expect(c.items['a']!.payload['text'], '第二稿');
    expect(c.items['a']!.revision, 5);
    expect(c.items['a']!.pending, isTrue);
  });

  test('a foreign snapshot does not clobber a queued local edit', () async {
    final c = await controller();
    c.items['a'] = Item(
      id: 'a',
      type: 'message',
      revision: 3,
      payload: const {'text': '本地'},
      pending: true,
    );
    c.outbox.add(
      Change(
        id: 'a',
        type: 'message',
        baseRevision: 2,
        clientMutationId: 'm-local',
        payload: const {'text': '本地'},
      ),
    );

    c.debugApplyServerItem(
      Item(
        id: 'a',
        type: 'message',
        revision: 4,
        payload: const {'text': '别人的'},
        lastMutationId: 'm-other',
      ),
    );

    expect(c.items['a']!.payload['text'], '本地');
    expect(c.outbox.single.clientMutationId, 'm-local');
    expect(c.outbox.single.payload['text'], '本地');
  });

  test('titles clip on grapheme boundaries', () {
    final emoji = '😀';
    expect(emoji.length, greaterThan(emoji.characters.length));
    // A leading BMP character makes a code-unit cut of 80 land inside a surrogate.
    final line = 'A${emoji * 90}';
    expect(
      line.substring(0, 80).codeUnits.last,
      inInclusiveRange(0xD800, 0xDBFF),
    );
    final item = Item(
      id: 'a',
      type: 'message',
      revision: 1,
      payload: {'text': line},
    );
    final title = item.displayTitle;
    expect(title.endsWith('…'), isTrue);
    final body = title.substring(0, title.length - 1);
    expect(body.characters.length, 80);
    final units = body.codeUnits;
    for (var i = 0; i < units.length; i++) {
      final unit = units[i];
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        expect(i + 1, lessThan(units.length));
        expect(units[i + 1], inInclusiveRange(0xDC00, 0xDFFF));
        i++;
      } else {
        expect(unit, isNot(inInclusiveRange(0xDC00, 0xDFFF)));
      }
    }
  });
}
