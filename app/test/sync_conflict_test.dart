import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/sync/models.dart';

void main() {
  test('conflictCopy keeps the original type and tags a new item', () {
    final rejected = Change(
      id: 'item-1',
      type: 'message',
      baseRevision: 1,
      clientMutationId: 'mut-a',
      payload: {'title': '周报', 'text': '客户端改动', 'extra': 1},
    );
    final server = Item(
      id: 'item-1',
      type: 'message',
      revision: 2,
      payload: {'text': '服务器版本'},
    );
    final copy = conflictCopy(
      rejected,
      server,
      newId: 'item-copy',
      mutationId: 'mut-b',
    );
    expect(copy.id, 'item-copy');
    expect(copy.type, 'message');
    expect(copy.baseRevision, 0);
    expect(copy.payload['conflict'], isTrue);
    expect(copy.payload['conflict_of'], 'item-1');
    expect(copy.payload['conflict_revision'], 2);
    expect(copy.payload['text'], '客户端改动（冲突副本）');
    expect(copy.payload['title'], '周报（冲突副本）');
    expect(copy.payload['extra'], 1);
    expect(server.id, 'item-1');
    expect(server.payload['text'], '服务器版本');
  });
}
