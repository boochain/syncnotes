import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/slash.dart';

void main() {
  test('slash catalog matches Chinese, English and pinyin initials', () {
    expect(filterSlash('/h1').single.type, BlockType.heading1);
    expect(filterSlash('bt2').single.type, BlockType.heading2);
    expect(filterSlash('待办').single.type, BlockType.todo);
    expect(filterSlash('fgx').single.type, BlockType.divider);
    expect(filterSlash('zym').single.type, BlockType.childPage);
    expect(filterSlash('').length, slashCatalog.length);
  });

  test('slashQuery only accepts a short leading slash without a newline', () {
    expect(slashQuery('/h1'), '/h1');
    expect(slashQuery('hello'), isNull);
    expect(slashQuery('/a\nb'), isNull);
    expect(slashQuery('/${'x' * 30}'), isNull);
  });
}
