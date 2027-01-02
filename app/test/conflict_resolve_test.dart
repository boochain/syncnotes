import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/block_tree.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';

Future<SyncController> _sync() async {
  SharedPreferences.setMockInitialValues({});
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
    );
  return sync;
}

void main() {
  test('keeping the copy writes its content onto the original and retires the copy', () async {
    final sync = await _sync();
    addTearDown(sync.dispose);
    sync.items['n1'] = Item(id: 'n1', type: 'message', revision: 3, payload: {'text': '服务器版本'});
    final copy = sync.takeConflict(
      Change(id: 'n1', type: 'message', baseRevision: 2, clientMutationId: 'm1', payload: {'text': '我的版本'}),
      sync.items['n1']!,
    );
    expect(sync.items[copy.id]!.payload['text'], '我的版本（冲突副本）');
    await sync.resolveConflict(copy.id, keepCopy: true);
    expect(sync.items['n1']!.payload['text'], '我的版本');
    expect(sync.items['n1']!.payload.containsKey('conflict'), isFalse);
    expect(sync.items[copy.id]!.lifecycle, Lifecycle.trashed);
  });

  test('keeping the original only retires the copy; page blocks follow the kept side', () async {
    final sync = await _sync();
    addTearDown(sync.dispose);
    sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 3, payload: {'title': '页面'});
    sync.items['ob'] = Item(id: 'ob', type: 'block', revision: 3, parentId: 'p1', payload: {'block_type': 'paragraph', 'text': '服务器正文'});
    sync.items['c1'] = Item(
      id: 'c1',
      type: 'page',
      revision: 0,
      payload: {'title': '页面（冲突副本）', 'conflict': true, 'conflict_of': 'p1'},
    );
    sync.items['cb'] = Item(id: 'cb', type: 'block', revision: 0, parentId: 'c1', payload: {'block_type': 'paragraph', 'text': '我的正文'});

    await sync.resolveConflict('c1', keepCopy: false);
    expect(sync.items['ob']!.lifecycle, Lifecycle.active);
    expect(sync.items['c1']!.lifecycle, Lifecycle.trashed);
    expect(sync.items['cb']!.lifecycle, Lifecycle.trashed);

    sync.items['c2'] = Item(
      id: 'c2',
      type: 'page',
      revision: 0,
      payload: {'title': '页面（冲突副本）', 'conflict': true, 'conflict_of': 'p1'},
    );
    sync.items['cb2'] = Item(id: 'cb2', type: 'block', revision: 0, parentId: 'c2', payload: {'block_type': 'paragraph', 'text': '我的第二版'});
    await sync.resolveConflict('c2', keepCopy: true);
    final live = blockIdsBelongingTo('p1', sync.items).map((id) => sync.items[id]!.payload['text']).toList();
    expect(live, ['我的第二版']);
    expect(sync.items['ob']!.lifecycle, Lifecycle.trashed);
  });
}
