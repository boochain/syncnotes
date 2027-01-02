import 'dart:convert';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/markdown_import_dialog.dart';
import 'package:syncnotes/theme/theme.dart';

void main() {
  testWidgets('import dialog returns pasted text or a picked file', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showMarkdownImportDialog(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('markdownImportConfirm'))).onPressed, isNull);
    MarkdownImportHook.debugPick = () async => XFile.fromData(Uint8List.fromList(utf8.encode('# 来自文件\n- 一项')), name: 'a.md');
    await tester.tap(find.byKey(const Key('markdownImportFile')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('markdownImportText'))).controller!.text, '# 来自文件\n- 一项');
    MarkdownImportHook.debugPick = null;
    await tester.enterText(find.byKey(const Key('markdownImportText')), '# 粘贴');
    await tester.pump();
    await tester.tap(find.byKey(const Key('markdownImportConfirm')));
    await tester.pumpAndSettle();
    expect(result, '# 粘贴');
  });
}
