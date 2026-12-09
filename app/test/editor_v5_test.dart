import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/page_editor.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/theme/theme.dart';
import 'package:syncnotes/widgets/wallpaper.dart';

void main() {
  testWidgets('editor over a wallpaper is opaque paper; title and blocks have no field chrome', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)..ready = true;
    addTearDown(sync.dispose);
    sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, payload: {'title': '页面'});
    sync.items['b1'] = Item(
      id: 'b1',
      type: 'block',
      revision: 1,
      parentId: 'p1',
      payload: {'block_type': 'paragraph', 'text': '正文', 'order': 1000},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(
          backgroundColor: Colors.transparent,
          body: WallpaperScope(
            active: true,
            child: PageEditor(sync: sync, item: sync.items['p1']!, onClose: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final paper = tester.widget<Container>(find.byKey(const Key('editorPaper')));
    final color = (paper.decoration as BoxDecoration?)?.color ?? paper.color;
    expect(color, isNotNull);
    expect(color!.a, 1.0, reason: 'full-screen document surface must be opaque over a wallpaper');

    await tester.tap(find.byKey(const Key('noteTitle')));
    await tester.pumpAndSettle();
    final decorators = tester.widgetList<InputDecorator>(find.byType(InputDecorator)).toList();
    expect(decorators.length, greaterThanOrEqualTo(2)); // title + body block
    for (final deco in decorators) {
      expect(deco.decoration.filled, isFalse);
      expect(deco.decoration.focusedBorder, InputBorder.none);
      expect(deco.decoration.enabledBorder, InputBorder.none);
    }
  });
}
