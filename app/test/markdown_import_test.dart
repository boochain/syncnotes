import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/document.dart';
import 'package:syncnotes/editor/markdown.dart';
import 'package:syncnotes/editor/markdown_import.dart';

void main() {
  test('headings, lists, todos, quotes, code and dividers', () {
    final r = parseMarkdown('''
# 周计划

## 目标
- 买菜
  - 牛奶
1. 第一
2. 第二
- [x] 完成
- [ ] 未完成
> 引用

```dart
void main() {}
```

---
普通段落
第二行
''');
    expect(r.title, '周计划');
    final types = r.blocks.map((b) => b.block.type).toList();
    expect(types, [
      BlockType.heading2,
      BlockType.bulletedList,
      BlockType.bulletedList,
      BlockType.numberedList,
      BlockType.numberedList,
      BlockType.todo,
      BlockType.todo,
      BlockType.quote,
      BlockType.code,
      BlockType.divider,
      BlockType.paragraph,
    ]);
    final nested = r.blocks[2];
    expect(nested.block.text, '牛奶');
    expect(nested.parentIndex, 1);
    expect(nested.block.indent, 1);
    expect(r.blocks[5].block.checked, isTrue);
    expect(r.blocks[6].block.checked, isFalse);
    expect(r.blocks[8].block.language, 'dart');
    expect(r.blocks[8].block.text, 'void main() {}');
    expect(r.blocks[10].block.text, '普通段落\n第二行');
  });

  test('inline marks and escapes', () {
    final (text, spans) = parseInline(r'a **b** *c* ~~d~~ `e` [f](https://x.y) \*g\* 2 * 3');
    expect(text, 'a b c d e f *g* 2 * 3');
    String piece(int i) => text.substring(spans[i].start, spans[i].end);
    final byPiece = {for (var i = 0; i < spans.length; i++) piece(i): spans[i]};
    expect(byPiece['b']!.marks, contains('bold'));
    expect(byPiece['c']!.marks, contains('italic'));
    expect(byPiece['d']!.marks, contains('strikethrough'));
    expect(byPiece['e']!.marks, contains('code'));
    expect(byPiece['f']!.marks, contains('link'));
    expect(byPiece['f']!.href, 'https://x.y');
  });

  test('images on their own line keep https links only', () {
    final r = parseMarkdown('![a](https://e.com/a.png)\n\n![b](local/b.png)');
    expect(r.blocks[0].block.type, BlockType.image);
    expect(r.blocks[0].block.url, 'https://e.com/a.png');
    expect(r.blocks[1].block.url, '');
  });

  test('export then import keeps structure, and one undo reverts the import', () {
    final src = EditorDocument(pageId: 'p', pageType: 'page', title: '标题');
    src.blocks.addAll([
      EditorBlock(id: 'a', type: BlockType.heading2, text: '小节', order: 1000),
      EditorBlock(id: 'b', type: BlockType.bulletedList, text: '父', order: 2000),
      EditorBlock(id: 'c', type: BlockType.bulletedList, text: '子', order: 1000, indent: 1, parentBlockId: 'b'),
      EditorBlock(id: 'd', type: BlockType.todo, text: '做完', order: 3000, checked: true),
    ]);
    final md = exportPageMarkdown(src);
    final parsed = parseMarkdown(md);
    expect(parsed.title, '标题');

    final dst = EditorDocument(pageId: 'q', pageType: 'page');
    final n = appendImportedBlocks(dst, parsed.blocks);
    expect(n, 4);
    final top = dst.childrenOf(null);
    expect(top.map((b) => b.type), [BlockType.heading2, BlockType.bulletedList, BlockType.todo]);
    expect(dst.childrenOf(top[1].id).single.text, '子');
    expect(top[2].checked, isTrue);
    dst.undo();
    expect(dst.blocks.where((b) => b.text.isNotEmpty), isEmpty);
  });
}
