import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/block.dart';
import 'package:syncnotes/editor/page_session.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/disk_blob_store.dart';

import 'support/test_server.dart';

/// 1x1 transparent PNG.
final _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

void main() {
  final bin = TestServer.binaryOrSkip();
  if (bin == null) {
    test('image block blob e2e', () {}, skip: 'no syncnotes-server binary');
    return;
  }

  late TestServer server;
  late IOClient ioClient;

  setUpAll(() async {
    HttpOverrides.global = RealHttp();
    ioClient = IOClient(HttpClient()..idleTimeout = const Duration(milliseconds: 1));
    server = await TestServer.start(bin);
  });

  tearDownAll(() async {
    await server.stop();
    ioClient.close();
  });

  setUp(() {
    HttpOverrides.global = RealHttp();
    SharedPreferences.setMockInitialValues({});
  });

  Future<SyncController> client(String user) async {
    final prefs = await SharedPreferences.getInstance();
    final dir = Directory.systemTemp.createTempSync('syncnotes-img-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final c = SyncController(
      prefs: prefs,
      httpClient: ioClient,
      pollInterval: Duration.zero,
      files: DiskBlobStore(dir),
      liveUpdates: false,
    );
    addTearDown(c.dispose);
    await c.register(server: server.baseUrl, username: user, password: 'password1');
    return c;
  }

  test('an image block stores its bytes as an attachment that another device can fetch', () async {
    final a = await client('imguser');
    final page = await a.createNote(title: '带图的页面');
    await waitFor(() => a.outbox.isEmpty);
    final session = PageSession(sync: a, pageId: page.id);
    await session.load();
    final block = session.doc.insert(type: session.doc.blocks.first.type);
    session.doc.setType(block.id, BlockType.image);
    final ok = await session.attachImageBytes(block.id, _png, name: 'dot.png', mime: 'image/png');
    expect(ok, isTrue);
    await session.flush();
    await waitFor(() => a.outbox.isEmpty);
    await waitFor(() => a.transfers.jobs.every((j) => j.phase.name == 'done'));
    final blobId = a.items[block.id]!.payload['blob_id'];
    expect(blobId, isA<String>());
    expect(a.items[block.id]!.type, 'block');

    final b = await client('imguser2');
    // Same account, second device.
    await b.logout();
    await b.login(server: server.baseUrl, username: 'imguser', password: 'password1');
    await b.syncNow();
    final remote = b.items[block.id];
    expect(remote?.payload['blob_id'], blobId);
    final bytes = await b.blobBytes(blobId as String);
    expect(bytes, isNotNull);
    expect(bytes, equals(Uint8List.fromList(_png)));
    session.dispose();
  });
}
