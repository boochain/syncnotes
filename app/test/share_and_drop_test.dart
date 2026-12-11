import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncnotes/platform/share_out.dart';
import 'package:syncnotes/platform/share_receive.dart';
import 'package:syncnotes/sync/blob_store.dart';
import 'package:syncnotes/sync/disk_blob_store.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/transfers.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/widgets/file_drop.dart';


SyncController testSync(SharedPreferences prefs, {BlobStore? files}) {
  return SyncController(prefs: prefs, pollInterval: Duration.zero, files: files ?? MemoryBlobStore())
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
}

void main() {
  test('SharedPayload.fromMap ignores empty payloads and keeps text plus files', () {
    expect(SharedPayload.fromMap(null), isNull);
    expect(SharedPayload.fromMap({'text': '  '}), isNull);
    final p = SharedPayload.fromMap({
      'text': 'hello body',
      'subject': 'Title',
      'files': [
        {'name': 'a.txt', 'path': '/tmp/a.txt', 'size': 4, 'mime': 'text/plain'},
      ],
    });
    expect(p, isNotNull);
    expect(p!.combinedText, 'Title\nhello body');
    expect(p.files, hasLength(1));
    expect(p.files.first.name, 'a.txt');
    expect(p.files.first.size, 4);
  });

  test('saveShared stores message text and queues real file bytes', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = DiskBlobStore(Directory.systemTemp.createTempSync('sn-share-'));
    final sync = testSync(prefs, files: store);
    addTearDown(sync.dispose);
    final disk = File('${Directory.systemTemp.path}${Platform.pathSeparator}syncnotes-share-${DateTime.now().microsecondsSinceEpoch}.txt')
      ..writeAsStringSync('shared-bytes');
    addTearDown(() {
      if (disk.existsSync()) disk.deleteSync();
    });
    final count = await saveShared(
      sync,
      SharedPayload(
        text: '从其它应用分享的一段话',
        subject: '主题',
        files: [(name: 'photo.jpg', path: disk.path, size: disk.lengthSync(), mime: 'image/jpeg')],
      ),
    );
    expect(count, 2);
    final items = sync.items.values.toList();
    expect(items.any((i) => i.type == 'message' && i.bodyText.contains('从其它应用分享的一段话')), isTrue);
    final file = items.firstWhere((i) => i.type == 'file');
    expect(file.payload['filename'], 'photo.jpg');
    expect(file.payload['size'], disk.lengthSync());
    expect(file.payload['local_only_bytes'], isNot(true));
    expect(sync.transfers.jobs, hasLength(1));
    expect(sync.transfers.jobs.single.direction, TransferDirection.upload);
    expect(sync.transfers.jobs.single.total, disk.lengthSync());
    final stored = await sync.debugFiles!.readRange(sync.transfers.jobs.single.blobId, 0, disk.lengthSync());
    expect(String.fromCharCodes(stored), 'shared-bytes');
  });

  testWidgets('saveShared keeps metadata when the shared path is missing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = testSync(prefs);
    addTearDown(sync.dispose);
    final count = await saveShared(
      sync,
      const SharedPayload(
        files: [(name: 'missing.jpg', path: '/no/such/syncnotes-share.jpg', size: 4, mime: 'image/jpeg')],
      ),
    );
    expect(count, 1);
    final file = sync.items.values.single;
    expect(file.payload['local_only_bytes'], isTrue);
    expect(sync.transfers.jobs, isEmpty);
  });

  test('dropped files become metadata-only file items', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = testSync(prefs);
    addTearDown(sync.dispose);
    final item = await sync.createFile(name: 'note.txt', size: 2, mime: 'text/plain');
    expect(item.type, 'file');
    expect(item.payload['filename'], 'note.txt');
    expect(item.payload['size'], 2);
    expect(item.payload['local_only_bytes'], isTrue);
  });

  testWidgets('file drop zone reports files through the test hook', (tester) async {
    final received = <XFile>[];
    final key = GlobalKey<FileDropZoneState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FileDropZone(
            key: key,
            enabled: true,
            onDropped: (files) async {
              received.addAll(files);
              return files.length;
            },
            child: const SizedBox(width: 200, height: 200),
          ),
        ),
      ),
    );
    final disk = File('${Directory.systemTemp.path}${Platform.pathSeparator}syncnotes-drop-note.txt')..writeAsStringSync('hi');
    addTearDown(() {
      if (disk.existsSync()) disk.deleteSync();
    });
    final file = XFile(disk.path, name: 'note.txt', mimeType: 'text/plain');
    final added = await key.currentState!.handleFiles([file]);
    expect(added, 1);
    expect(received, hasLength(1));
    expect(received.single.name, 'syncnotes-drop-note.txt');
    await tester.pump(); // no snackbar / poll timers
  });

  testWidgets('ShareOut.text uses the debug hook instead of the system sheet', (tester) async {
    ShareParams? captured;
    ShareOut.debugShare = (p) async => captured = p;
    addTearDown(() => ShareOut.debugShare = null);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox(width: 100, height: 100))),
    );
    final context = tester.element(find.byType(SizedBox));
    await ShareOut.text(context, '可分享的正文', subject: '标题');
    expect(captured?.text, '可分享的正文');
    expect(captured?.subject, '标题');
  });
}
