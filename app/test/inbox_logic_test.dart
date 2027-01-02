import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';

Item item({
  required String id,
  String type = 'message',
  String? parentId,
  int createdAt = 0,
  Map<String, dynamic> payload = const {},
  Lifecycle lifecycle = Lifecycle.active,
}) =>
    Item(id: id, type: type, parentId: parentId, revision: 1, createdAt: createdAt, payload: payload, lifecycle: lifecycle);

void main() {
  test('sorts unfinished first, then priority, then created time', () {
    final urgentDone = item(id: 'a', payload: {'priority': 'urgent', 'done': true, 'text': 'a'}, createdAt: 1);
    final memo = item(id: 'b', payload: {'priority': 'memo', 'text': 'b'}, createdAt: 1);
    final urgentOpen = item(id: 'c', payload: {'priority': 'urgent', 'text': 'c'}, createdAt: 3);
    final urgentOlder = item(id: 'd', payload: {'priority': 'urgent', 'text': 'd'}, createdAt: 2);
    final list = [urgentDone, memo, urgentOpen, urgentOlder]..sort(compareInboxItems);
    expect(list.map((i) => i.id).toList(), ['d', 'c', 'b', 'a']);
  });

  test('search matches title, body and unknown payload keys', () {
    final note = item(id: 'n', type: 'note', payload: {'title': '周报', 'body': '进度', 'custom_tag': 'alpha-zulu'});
    expect(matchesQuery(note, '周报'), isTrue);
    expect(matchesQuery(note, '进度'), isTrue);
    expect(matchesQuery(note, 'alpha'), isTrue);
    expect(matchesQuery(note, '不存在'), isFalse);
  });

  test('inbox selection hides calendar, respects folders and type filters', () {
    final map = {
      'cal': item(id: 'cal', type: 'calendar', payload: {'title': '会议'}),
      'msg': item(id: 'msg', type: 'message', payload: {'text': '你好'}),
      'note': item(id: 'note', type: 'note', payload: {'title': '草稿'}),
      'folder': item(id: 'folder', type: 'folder', payload: {'title': '资料'}),
      'file': item(id: 'file', type: 'file', parentId: 'folder', payload: {'filename': 'a.pdf', 'size': 2048}),
      'orphan': item(id: 'orphan', type: 'file', parentId: 'gone', payload: {'filename': 'lost.bin'}),
      'weird': item(id: 'weird', type: 'future_widget', payload: {'n': 1, 'title': '未来'}),
    };
    final root = selectInboxItems(items: map, kindMatches: (type) => !isCalendarType(type));
    expect(root.map((i) => i.id).toSet(), {'msg', 'note', 'folder', 'orphan', 'weird'});

    final files = selectInboxItems(items: map, kindMatches: isFileType);
    expect(files.map((i) => i.id).toSet(), {'folder', 'orphan'});

    final inside = selectInboxItems(items: map, kindMatches: isFileType, folderId: 'folder');
    expect(inside.map((i) => i.id).toList(), ['file']);

    final found = selectInboxItems(items: map, kindMatches: isFileType, query: 'a.pdf');
    expect(found.map((i) => i.id).toList(), ['file']);
  });

  test('folder cycle detection and descendants', () {
    final map = {
      'a': item(id: 'a', type: 'folder', payload: {'title': 'A'}),
      'b': item(id: 'b', type: 'folder', parentId: 'a', payload: {'title': 'B'}),
      'c': item(id: 'c', type: 'note', parentId: 'b', payload: {'title': 'C'}),
    };
    expect(wouldCycle(id: 'a', newParent: 'b', all: map), isTrue);
    expect(wouldCycle(id: 'b', newParent: 'a', all: map), isFalse);
    expect(wouldCycle(id: 'c', newParent: null, all: map), isFalse);
    expect(descendantIds('a', map).toSet(), {'b', 'c'});
  });

  test('priority and type labels stay in Chinese', () {
    expect(priorityLabel(ItemPriority.urgent), '紧急');
    expect(typeLabel('folder'), '文件夹');
    expect(formatFileSize(2048), contains('KB'));
  });
}
