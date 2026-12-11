import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/document.dart';
import 'package:syncnotes/editor/markdown.dart';
import 'package:syncnotes/editor/spans.dart';

void main() {
  test('page exports as Markdown with nested lists, marks, todos and code', () {
    final doc = EditorDocument(pageId: 'p', pageType: 'page', title: '周计划');
    var order = 0;
    EditorBlock add(BlockType type, String text, {String? parent, bool checked = false}) {
      order += 1000;
      final b = EditorBlock(id: 'b$order', type: type, text: text, order: order, parentBlockId: parent, checked: checked);
      doc.blocks.add(b);
      return b;
    }

    final h = add(BlockType.heading2, '目标');
    h.spans.add(InlineSpanMark(start: 0, end: 2, marks: {'bold'}));
    final todo = add(BlockType.todo, '写文档', checked: true);
    add(BlockType.todo, '子项', parent: todo.id);
    final link = add(BlockType.paragraph, '看这里');
    link.spans.add(InlineSpanMark(start: 0, end: 3, marks: {'link'}, href: 'https://example.com'));
    final code = add(BlockType.code, 'print(1)\nprint(2)');
    code.language = 'dart';
    add(BlockType.bulletedList, r'带 * 号');

    final md = exportPageMarkdown(doc);
    expect(md, startsWith('# 周计划\n'));
    expect(md, contains('## **目标**'));
    expect(md, contains('- [x] 写文档\n  - [ ] 子项'));
    expect(md, contains('[看这里](https://example.com)'));
    expect(md, contains('```dart\nprint(1)\nprint(2)\n```'));
    expect(md, contains(r'- 带 \* 号'));
  });
}
