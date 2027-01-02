import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/page_editor.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/theme/theme.dart';

void main() {
  testWidgets('find bar counts matches and replace all rewrites blocks', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ada',
        accessToken: 'a',
        accessExpiresAt: 0,
        refreshToken: 'r',
        deviceId: 'd1',
        deviceName: 'Test',
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);
    sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, payload: {'title': '页面'});
    sync.items['b1'] = Item(id: 'b1', type: 'block', revision: 1, parentId: 'p1', payload: {'block_type': 'paragraph', 'text': '苹果 苹果', 'order': 1000});
    sync.items['b2'] = Item(id: 'b2', type: 'block', revision: 1, parentId: 'p1', payload: {'block_type': 'paragraph', 'text': '香蕉 苹果', 'order': 2000});

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(body: PageEditor(sync: sync, item: sync.items['p1']!, onClose: () {})),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('editorStats')), findsOneWidget);

    await tester.tap(find.byKey(const Key('noteMore')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('在本页查找'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('editorFindField')), '苹果');
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('editorFindCount'))).data, '1/3');

    await tester.tap(find.byTooltip('替换'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('editorReplaceField')), '橙子');
    await tester.tap(find.byKey(const Key('editorReplaceAll')));
    await tester.pumpAndSettle();
    expect(sync.items['b1']!.payload['text'], '橙子 橙子');
    expect(sync.items['b2']!.payload['text'], '香蕉 橙子');
  });
}
