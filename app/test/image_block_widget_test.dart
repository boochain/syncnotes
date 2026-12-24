import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/page_editor.dart';
import 'package:syncnotes/sync/blob_store.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/theme/theme.dart';

final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

void main() {
  testWidgets('picking an image stores it as an attachment on the image block', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero, files: MemoryBlobStore())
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
    sync.items['b1'] = Item(
      id: 'b1',
      type: 'block',
      revision: 1,
      parentId: 'p1',
      payload: {'block_type': 'image', 'order': 1000},
    );
    ImagePickHook.debugPick = () async => XFile.fromData(_png, name: 'dot.png', mimeType: 'image/png');
    addTearDown(() => ImagePickHook.debugPick = null);

    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(body: PageEditor(sync: sync, item: sync.items['p1']!, onClose: () {})),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('imagePick-b1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('imagePick-b1')));
    await tester.pumpAndSettle();

    final payload = sync.items['b1']!.payload;
    expect(payload['blob_id'], isA<String>());
    expect(payload['mime'], 'image/png');
    expect(find.byKey(const Key('imageBlob-b1')), findsOneWidget);
    final store = sync.debugFiles!;
    expect(await store.lengthOf(payload['blob_id'] as String), _png.length);

    await tester.ensureVisible(find.byKey(const Key('imageRemove-b1')));
    await tester.tap(find.byKey(const Key('imageRemove-b1')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(sync.items['b1']!.payload.containsKey('blob_id'), isFalse);
    expect(find.byKey(const Key('imagePick-b1')), findsOneWidget);
  });
}
