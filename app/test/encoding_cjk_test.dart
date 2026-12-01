import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/services/data_export.dart';
import 'package:syncnotes/ui/tokens.dart';

void main() {
  test('UI font is the bundled Noto Sans SC with CJK system fallbacks', () {
    expect(FontTokens.family, 'Noto Sans SC');
    expect(FontTokens.bundled, 'Noto Sans SC');
    expect(FontTokens.cjkFallback, contains('Microsoft YaHei UI'));
    expect(FontTokens.cjkFallback, contains('Microsoft JhengHei UI'));
    expect(FontTokens.cjkFallback, contains('PingFang SC'));
    // 不再用会缺字形且回退失败的 Variable 字体做主字体
    expect(FontTokens.family, isNot(contains('Variable')));
  });

  test('exportSafeName keeps Chinese and does not strip or GBK-escape it', () {
    expect(exportSafeName('工作笔记'), '工作笔记');
    expect(exportSafeName('设置 / 日历'), '设置 _ 日历');
    expect(exportSafeName('任务：春节安排'), '任务：春节安排');
  });

  test('backup/export zip stores Chinese titles and paths as UTF-8', () async {
    const title = '工作计划';
    const body = '这是一段中文正文，含「标点」和 English mix。';
    final result = await buildLocalExport(
      cache: {
        'blocks': [
          {
            'id': 'p1',
            'kind': 'page',
            'title': title,
            'payload': {'markdown': body},
            'parent_id': null,
            'created_at': 1,
            'updated_at': 1,
            'deleted': false,
          },
        ],
        'last_seq': 1,
      },
      username: '测试用户',
      server: 'https://例子.example',
      now: DateTime.utc(2026, 12, 1),
    );
    final zip = ZipDecoder().decodeBytes(result.bytes);
    // ZIP 文件名本身是 Unicode
    expect(zip.files.any((f) => f.name == 'markdown/工作计划.md'), isTrue);
    final md = utf8.decode(zip.findFile('markdown/工作计划.md')!.content as List<int>);
    expect(md, contains(title));
    expect(md, contains(body));
    final manifest = jsonDecode(utf8.decode(zip.findFile('manifest.json')!.content as List<int>)) as Map;
    expect(manifest['username'], '测试用户');
    final blocks = jsonDecode(utf8.decode(zip.findFile('blocks.json')!.content as List<int>)) as List;
    expect(blocks.single['title'], title);
  });

  test('UTF-8 file round-trip does not depend on the system ANSI code page', () async {
    final dir = await Directory.systemTemp.createTemp('sn-cjk-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/笔记-设置.txt');
    const text = 'SyncNotes 中文往返：日历、任务、设置。';
    await file.writeAsString(text, encoding: utf8);
    final read = await file.readAsString(encoding: utf8);
    expect(read, text);
    // 裸字节也必须是 UTF-8，而不是 GBK（GBK 下「中」是 D6 D0）
    final bytes = await file.readAsBytes();
    expect(bytes, utf8.encode(text));
    expect(bytes, isNot(containsAll([0xD6, 0xD0])));
  });
}
