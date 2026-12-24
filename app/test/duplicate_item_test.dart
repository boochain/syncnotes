import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/block_tree.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';

void main() {
  test('duplicating a page copies its blocks with nesting and without the pin', () async {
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
    addTearDown(sync.dispose);
    sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, payload: {'title': '计划', 'pinned': true});
    sync.items['b1'] = Item(id: 'b1', type: 'block', revision: 1, parentId: 'p1', payload: {'block_type': 'toggle', 'text': '父', 'order': 1000});
    sync.items['b2'] = Item(id: 'b2', type: 'block', revision: 1, parentId: 'b1', payload: {'block_type': 'paragraph', 'text': '子', 'order': 2000});

    final copy = await sync.duplicateItem('p1');
    expect(copy, isNotNull);
    expect(copy!.payload['title'], '计划 副本');
    expect(copy.payload.containsKey('pinned'), isFalse);
    final blocks = blockIdsBelongingTo(copy.id, sync.items).map((id) => sync.items[id]!).toList();
    expect(blocks, hasLength(2));
    final parent = blocks.firstWhere((b) => b.payload['text'] == '父');
    final child = blocks.firstWhere((b) => b.payload['text'] == '子');
    expect(parent.parentId, copy.id);
    expect(child.parentId, parent.id);
    expect(sync.outbox.length, 3);
  });
}
