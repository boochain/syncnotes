import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/page_tree.dart';
import 'package:syncnotes/sync/models.dart';

void main() {
  test('page tree nests child pages and ignores blocks', () {
    final items = <String, Item>{
      'root': Item(id: 'root', type: 'page', revision: 1, payload: {'title': 'A根'}),
      'child': Item(id: 'child', type: 'page', parentId: 'root', revision: 1, payload: {'title': 'A子'}),
      'block': Item(id: 'block', type: 'block', parentId: 'root', revision: 1, payload: {'text': '块'}),
      'note': Item(id: 'note', type: 'note', revision: 1, payload: {'title': 'B笔记'}),
    };
    final collapsed = buildPageTree(items, expanded: {});
    expect(collapsed.map((e) => e.item.id).toList(), ['root', 'note']);
    final open = buildPageTree(items, expanded: {'root'});
    expect(open.map((e) => e.item.id).toList(), ['root', 'child', 'note']);
    expect(open[1].depth, 1);
  });
}
