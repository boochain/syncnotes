import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/pages/inbox_page.dart';
import 'package:syncnotes/pages/transfers_page.dart';
import 'package:syncnotes/platform/share_out.dart';
import 'package:syncnotes/platform/share_receive.dart';
import 'package:syncnotes/sync/blob_store.dart';
import 'package:syncnotes/sync/disk_blob_store.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/transfers.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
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
    // Upload-first: no half-baked metadata-only file record is created before upload finishes.
    expect(items.where((i) => i.type == 'file'), isEmpty);
    expect(sync.transfers.jobs, hasLength(1));
    expect(sync.transfers.jobs.single.direction, TransferDirection.upload);
    expect(sync.transfers.jobs.single.name, 'photo.jpg');
    expect(sync.transfers.jobs.single.total, disk.lengthSync());
    final stored = await sync.debugFiles!.readRange(sync.transfers.jobs.single.blobId, 0, disk.lengthSync());
    expect(String.fromCharCodes(stored), 'shared-bytes');
  });

  testWidgets('saveShared skips missing paths instead of creating metadata-only shells', (tester) async {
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
    expect(count, 0);
    expect(sync.items, isEmpty);
    expect(sync.transfers.jobs, isEmpty);
  });

  test('Android content:// XFile streams into DiskBlobStore with zero metadata-only shells', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dir = Directory.systemTemp.createTempSync('sn-content-uri-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = DiskBlobStore(dir);
    final sync = testSync(prefs, files: store);
    addTearDown(sync.dispose);

    final payload = Uint8List.fromList(utf8.encode('android-content-stream-bytes'));
    final xfile = _FakeContentXFile(
      bytes: payload,
      name: 'invoice.pdf',
      mimeType: 'application/pdf',
      path: 'content://com.android.providers.downloads.documents/document/42',
    );
    final job = await sync.ingestXFile(xfile);
    expect(job.name, 'invoice.pdf');
    expect(job.total, payload.length);
    expect(job.itemId, isNull);
    expect(sync.items.values.where((i) => i.type == 'file'), isEmpty);
    expect(store.hasComplete(job.blobId, payload.length), isTrue);
    expect(
      utf8.decode(await store.readRange(job.blobId, 0, payload.length)),
      'android-content-stream-bytes',
    );

    // Cancelling cleans up staged bytes and leaves zero ghost items.
    sync.cancelTransfer(job.id);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sync.transfers.jobs, isEmpty);
    expect(store.hasComplete(job.blobId, payload.length), isFalse);
  });

  testWidgets('pending upload renders cleanly in TransfersPage and InboxPage without metadata-only warnings', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = testSync(prefs)..status = SyncStatus.online;
    addTearDown(sync.dispose);

    final job = await sync.ingestLocalFile(
      name: 'slides.pptx',
      bytes: utf8.encode('deck-bytes'),
      mime: 'application/vnd.ms-powerpoint',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          controller: sync,
          child: const Scaffold(body: TransfersPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(Key('transfer-job-${job.id}')), findsOneWidget);
    expect(find.text('slides.pptx'), findsOneWidget);
    expect(find.textContaining('仅元数据'), findsNothing);
    expect(find.textContaining('补充文件'), findsNothing);
    expect(find.byKey(const Key('transferIssueBanner')), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          controller: sync,
          child: const Scaffold(body: InboxPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(Key('inboxUploading-${job.id}')), findsOneWidget);
    expect(find.text('slides.pptx'), findsOneWidget);
  });

  test('pulling inbox items with files never auto-downloads active or trashed blobs', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dir = Directory.systemTemp.createTempSync('sn-pull-no-auto-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = DiskBlobStore(dir);
    final sync = testSync(prefs, files: store);
    addTearDown(sync.dispose);

    // Simulate pulling both an active 100 MB file and a trashed file from server.
    sync.debugApplyServerItem(
      Item(
        id: 'f-active',
        type: 'file',
        revision: 10,
        lifecycle: Lifecycle.active,
        payload: {'title': 'movie.mp4', 'filename': 'movie.mp4', 'blob_id': 'blob-movie', 'size': 100 * 1024 * 1024},
      ),
    );
    sync.debugApplyServerItem(
      Item(
        id: 'f-trashed',
        type: 'file',
        revision: 11,
        lifecycle: Lifecycle.trashed,
        payload: {'title': 'old.zip', 'filename': 'old.zip', 'blob_id': 'blob-old', 'size': 50 * 1024 * 1024},
      ),
    );
    // Subsequent metadata update (pin/read) must also never trigger background downloads.
    sync.debugApplyServerItem(
      Item(
        id: 'f-active',
        type: 'file',
        revision: 12,
        lifecycle: Lifecycle.active,
        payload: {
          'title': 'movie.mp4',
          'filename': 'movie.mp4',
          'blob_id': 'blob-movie',
          'size': 100 * 1024 * 1024,
          'pinned': true,
        },
      ),
    );

    expect(sync.items.containsKey('f-active'), isTrue);
    expect(sync.transfers.jobs, isEmpty);
  });

  test('blobBytes never returns truncated partial disk cache as complete', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dir = Directory.systemTemp.createTempSync('sn-partial-check-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = DiskBlobStore(dir);
    // Write only 4 bytes of a 12-byte file (simulating an interrupted download).
    await store.writeAt('blob-part', 0, utf8.encode('part'));
    final sync = testSync(prefs, files: store);
    addTearDown(sync.dispose);

    // Offline + partial bytes: must return null instead of corrupted 4-byte file!
    expect(await sync.blobBytes('blob-part', expectedSize: 12), isNull);
    // Once all 12 bytes are present, expectedSize matches and returns full content.
    await store.writeAt('blob-part', 4, utf8.encode('ial-done'));
    final full = await sync.blobBytes('blob-part', expectedSize: 12);
    expect(full, isNotNull);
    expect(utf8.decode(full!), 'partial-done');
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

/// Mirrors `file_selector_android` XFile: non-existent `content://` path paired
/// with real display [name] and readable [openRead] byte stream.
class _FakeContentXFile extends XFile {
  _FakeContentXFile({
    required Uint8List bytes,
    required String name,
    required String path,
    String? mimeType,
  }) : _bytes = bytes,
       _name = name,
       _path = path,
       _mimeType = mimeType,
       super(path, name: name, mimeType: mimeType, bytes: bytes, length: bytes.length);

  final Uint8List _bytes;
  final String _name;
  final String _path;
  final String? _mimeType;

  @override
  String get name => _name;

  @override
  String get path => _path;

  @override
  String? get mimeType => _mimeType;

  @override
  Future<int> length() async => _bytes.length;

  @override
  Stream<Uint8List> openRead([int? start, int? end]) {
    final s = start ?? 0;
    final e = end ?? _bytes.length;
    return Stream<Uint8List>.value(Uint8List.sublistView(_bytes, s, e));
  }
}
