import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/document.dart';

void main() {
  test('markdown shortcuts at the start of a line become block types', () {
    expect(markdownShortcut('# 标题')?.$1, BlockType.heading1);
    expect(markdownShortcut('## 中')?.$1, BlockType.heading2);
    expect(markdownShortcut('### 小')?.$1, BlockType.heading3);
    expect(markdownShortcut('- 项')?.$1, BlockType.bulletedList);
    expect(markdownShortcut('1. 一')?.$1, BlockType.numberedList);
    expect(markdownShortcut('[] 做')?.$1, BlockType.todo);
    expect(markdownShortcut('> 引')?.$1, BlockType.quote);
    expect(markdownShortcut('```dart')?.$1, BlockType.code);
    expect(markdownShortcut('---')?.$1, BlockType.divider);
    expect(markdownShortcut('#hello'), isNull);
  });

  test('split, merge, indent, undo and numbered lists', () {
    final doc = EditorDocument(pageId: 'p');
    doc.ensureMinimum();
    final first = doc.childrenOf(null).single;
    doc.setText(first.id, '你好世界');
    final right = doc.split(first.id, 2);
    expect(doc.byId(first.id)!.text, '你好');
    expect(right.text, '世界');

    final merged = doc.mergeWithPrevious(right.id)!;
    expect(merged.$1.text, '你好世界');
    expect(merged.$2, 2);
    expect(doc.childrenOf(null).length, 1);

    doc.setType(first.id, BlockType.numberedList);
    final second = doc.insert(afterId: first.id, type: BlockType.numberedList, text: '二');
    expect(doc.numberFor(doc.byId(first.id)!), 1);
    expect(doc.numberFor(second), 2);

    doc.setIndent(second.id, 1);
    expect(second.indent, 1);

    expect(doc.canUndo, isTrue);
    doc.undo();
    expect(doc.byId(second.id)!.indent, 0);
    doc.redo();
    expect(doc.byId(second.id)!.indent, 1);
  });

  test('fromItems migrates a legacy body and keeps first-class block items', () {
    final migrated = EditorDocument.fromItems(
      pageId: 'n1',
      pageType: 'note',
      pagePayload: {'title': '旅行计划', 'body': '先订车票'},
      blockItems: const [],
    );
    expect(migrated.title, '旅行计划');
    expect(migrated.childrenOf(null).single.text, '先订车票');

    final withBlocks = EditorDocument.fromItems(
      pageId: 'p1',
      pageType: 'page',
      pagePayload: {'title': '页', 'icon': '⭐'},
      blockItems: [
        ('b1', 'p1', 1, {'block_type': 'heading1', 'text': '一', 'order': 1000}),
        ('b2', 'p1', 1, {'block_type': 'paragraph', 'text': '二', 'order': 2000}),
      ],
    );
    expect(withBlocks.icon, '⭐');
    expect(withBlocks.visibleBlocks().map((b) => b.text).toList(), ['一', '二']);
  });

  test('collapsed toggle hides children', () {
    final doc = EditorDocument(pageId: 'p');
    final toggle = doc.insert(type: BlockType.toggle, text: '折叠');
    doc.insert(parentId: toggle.id, text: '隐藏');
    expect(doc.visibleBlocks().length, 2);
    doc.setCollapsed(toggle.id, true);
    expect(doc.visibleBlocks().single.id, toggle.id);
  });

  test('unknown block types keep their wire name in the payload', () {
    final block = EditorBlock.fromPayload('x', {'block_type': 'future_embed', 'foo': 1, 'text': ''});
    expect(block.type, BlockType.unknown);
    expect(block.toPayload()['block_type'], 'future_embed');
    expect(block.toPayload()['foo'], 1);
  });
}
