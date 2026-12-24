import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/find.dart';
import 'package:syncnotes/editor/spans.dart';

void main() {
  final blocks = [
    EditorBlock(id: 'a', type: BlockType.paragraph, text: 'Hello hello world', spans: [
      InlineSpanMark(start: 12, end: 17, marks: {'bold'}),
    ]),
    EditorBlock(id: 'b', type: BlockType.todo, text: '买牛奶 和 面包'),
    EditorBlock(id: 'd', type: BlockType.divider),
  ];

  test('find is case-insensitive and ordered', () {
    final hits = findInBlocks(blocks, 'HELLO');
    expect(hits.map((h) => (h.blockId, h.start)), [('a', 0), ('a', 6)]);
    expect(findInBlocks(blocks, ''), isEmpty);
  });

  test('replace hits in one block from the end', () {
    final hits = findInBlocks(blocks, 'hello');
    final out = replaceHits(blocks, hits, 'hi');
    expect(out['a'], 'hi hi world');
  });

  test('stats count CJK characters and Latin words', () {
    final stats = textStats(blocks, title: 'Plan');
    expect(stats.words, 4 + 6);
    expect(stats.chars, 4 + 15 + 6);
  });
}
