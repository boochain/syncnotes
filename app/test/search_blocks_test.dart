import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';

void main() {
  test('searching the inbox finds a page by the text of its blocks', () {
    final items = <String, Item>{
      'p1': Item(id: 'p1', type: 'page', revision: 1, payload: {'title': '会议记录'}),
      'b1': Item(id: 'b1', type: 'block', revision: 1, parentId: 'p1', payload: {'block_type': 'paragraph', 'text': '预算需要再核对'}),
      'b2': Item(id: 'b2', type: 'block', revision: 1, parentId: 'b1', payload: {'block_type': 'toggle', 'text': '嵌套里的关键词'}),
      'p2': Item(id: 'p2', type: 'page', revision: 1, payload: {'title': '别的页面'}),
      'gone': Item(id: 'gone', type: 'block', revision: 1, parentId: 'p2', lifecycle: Lifecycle.trashed, payload: {'text': '预算'}),
    };
    final hits = selectInboxItems(items: items, kindMatches: (_) => true, query: '预算');
    expect(hits.map((i) => i.id), ['p1']);
    final nested = selectInboxItems(items: items, kindMatches: (_) => true, query: '关键词');
    expect(nested.map((i) => i.id), ['p1']);
  });
}
