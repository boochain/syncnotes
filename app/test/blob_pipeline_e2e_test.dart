import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/platform/open_path.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/disk_blob_store.dart';
import 'package:syncnotes/sync/transfers.dart';

import 'auth_sync_e2e_test.dart' show resolveServerBin;

void main() {
  final bin = resolveServerBin();
  final missing = bin == null || !File(bin).existsSync();
  final required = (Platform.environment['SYNCNOTES_SERVER_BIN'] ?? '').isNotEmpty;
  if (missing && required) {
    test('SYNCNOTES_SERVER_BIN must point at a built server', () {
      fail('SYNCNOTES_SERVER_BIN=$bin does not exist');
    });
    return;
  }
  if (missing) {
    test('blob pipeline e2e', () {}, skip: 'no syncnotes-server binary');
    return;
  }

  late Process server;
  late Directory dataDir;
  late String baseUrl;
  late IOClient ioClient;

  setUpAll(() async {
    HttpOverrides.global = _RealHttp();
    ioClient = IOClient(HttpClient()..idleTimeout = const Duration(milliseconds: 1));
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    dataDir = await Directory.systemTemp.createTemp('syncnotes9-blobs-');
    baseUrl = 'http://127.0.0.1:$port';
    server = await Process.start(
      bin,
      ['--bind', '127.0.0.1:$port', '--data-dir', dataDir.path, '--mdns', 'false'],
      environment: {...Platform.environment, 'RUST_LOG': 'error'},
    );
    final client = HttpClient();
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    var ready = false;
    while (DateTime.now().isBefore(deadline)) {
      try {
        final req = await client.getUrl(Uri.parse('$baseUrl/health'));
        final res = await req.close();
        if (res.statusCode == 200) {
          ready = true;
          break;
        }
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    client.close(force: true);
    if (!ready) {
      server.kill(ProcessSignal.sigkill);
      fail('server did not become ready');
    }
  });

  tearDownAll(() async {
    server.kill(ProcessSignal.sigkill);
    await server.exitCode;
    ioClient.close();
    if (dataDir.existsSync()) await dataDir.delete(recursive: true);
  });

  setUp(() {
    HttpOverrides.global = _RealHttp();
    SharedPreferences.setMockInitialValues({});
  });

  test('upload, download and open use the sealed blob pipeline', () async {
    final prefs = await SharedPreferences.getInstance();
    final sender = SyncController(prefs: prefs, httpClient: ioClient, pollInterval: Duration.zero, deviceName: 'Sender');
    addTearDown(sender.dispose);
    await sender.register(server: baseUrl, username: 'blobuser', password: 'password1');
    final disk = File('${Directory.systemTemp.path}/syncnotes-blob-${DateTime.now().microsecondsSinceEpoch}.txt')
      ..writeAsStringSync('pipeline-bytes');
    addTearDown(() {
      if (disk.existsSync()) disk.deleteSync();
    });
    await sender.ingestLocalFile(name: 'note.txt', path: disk.path, mime: 'text/plain');
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(deadline)) {
      final file = sender.items.values.where((i) => i.type == 'file');
      final job = sender.transfers.jobs.where((j) => j.direction == TransferDirection.upload);
      final ready = file.any((i) => i.payload['blob_id'] != null && i.pending == false) &&
          job.every((j) => j.phase == TransferPhase.done);
      if (ready && sender.outbox.isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final uploaded = sender.items.values.singleWhere((i) => i.type == 'file');
    expect(uploaded.payload['blob_id'], isNotNull, reason: 'lastError=${sender.lastError} jobs=${sender.transfers.jobs.map((j) => '${j.phase} ${j.error}')}');
    expect(sender.transfers.jobs.single.phase, TransferPhase.done);
    expect(sender.transfers.jobs.single.done, disk.lengthSync());

    SharedPreferences.setMockInitialValues({});
    final otherPrefs = await SharedPreferences.getInstance();
    final receiver = SyncController(prefs: otherPrefs, httpClient: ioClient, pollInterval: Duration.zero, deviceName: 'Receiver');
    addTearDown(receiver.dispose);
    await receiver.login(server: baseUrl, username: 'blobuser', password: 'password1');
    // Pulling the inbox must NEVER auto-download file bytes eagerly.
    expect(receiver.transfers.jobs, isEmpty);
    final blobId = uploaded.payload['blob_id'] as String;
    final receivedItem = receiver.items.values.firstWhere((i) => i.payload['blob_id'] == blobId);
    var opened = '';
    OpenPathHook.debugOpen = (path, {mime}) async {
      opened = path;
      return true;
    };
    addTearDown(() => OpenPathHook.debugOpen = null);
    // Opening the file triggers one visible on-demand download, verifies bytes, and opens it.
    final message = await receiver.openSavedFile(receivedItem);
    expect(message, isNull);
    final download = receiver.transfers.jobs.singleWhere((j) => j.direction == TransferDirection.download);
    expect(download.phase, TransferPhase.done, reason: download.error);
    final bytes = await receiver.debugFiles!.readRange(blobId, 0, disk.lengthSync());
    expect(String.fromCharCodes(bytes), 'pipeline-bytes');
    expect(opened, isNotEmpty);
    expect(opened.endsWith('note.txt'), isTrue, reason: 'openSavedFile must preserve original filename & extension: $opened');
    expect(File(opened).readAsStringSync(), 'pipeline-bytes');
  });

  test('multi-chunk >8MB file downloads via 2-way pipelined Range with streaming progress and exact integrity', () async {
    HttpOverrides.global = _RealHttp();
    SharedPreferences.setMockInitialValues({});
    final prefsA = await SharedPreferences.getInstance();
    final a = SyncController(
      prefs: prefsA,
      httpClient: ioClient,
      pollInterval: Duration.zero,
      files: DiskBlobStore(await Directory.systemTemp.createTemp('sn9-pipe-a-')),
    )..restoreLocal();
    addTearDown(a.dispose);
    await a.register(server: baseUrl, username: 'pipe_big', password: 'Password123!');

    // 9 MB file spans 3 chunks (4MB + 4MB + 1MB) to exercise 2-way pipelined Range download.
    const totalSize = 9 * 1024 * 1024;
    final expected = Uint8List(totalSize);
    for (var i = 0; i < totalSize; i++) {
      expected[i] = (i * 31 + 17) & 0xFF;
    }
    final srcDir = await Directory.systemTemp.createTemp('sn9-pipe-src-');
    addTearDown(() => srcDir.delete(recursive: true));
    final srcFile = File('${srcDir.path}/big-video.bin')..writeAsBytesSync(expected);

    await a.ingestLocalFile(path: srcFile.path, name: 'big-video.bin', mime: 'application/octet-stream');
    final upDeadline = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(upDeadline)) {
      if (a.transfers.jobs.any((j) => j.direction == TransferDirection.upload && j.phase == TransferPhase.done) &&
          a.outbox.isEmpty &&
          a.items.values.any((i) => i.type == 'file' && i.payload['blob_id'] != null)) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    SharedPreferences.setMockInitialValues({});
    final prefsB = await SharedPreferences.getInstance();
    final storeB = DiskBlobStore(await Directory.systemTemp.createTemp('sn9-pipe-b-'));
    final b = SyncController(
      prefs: prefsB,
      httpClient: ioClient,
      pollInterval: Duration.zero,
      files: storeB,
    )..restoreLocal();
    addTearDown(b.dispose);
    await b.login(server: baseUrl, username: 'pipe_big', password: 'Password123!');

    final item = b.items.values.singleWhere((i) => i.type == 'file');
    final blobId = item.payload['blob_id'] as String;
    expect(b.isBlobCached(blobId, expectedSize: totalSize), isFalse);

    final progressSamples = <int>[];
    void track() {
      final job = b.transfers.activeDownloadForBlob(blobId);
      if (job != null && job.done > 0) progressSamples.add(job.done);
    }
    b.addListener(track);
    addTearDown(() => b.removeListener(track));

    final ok = await b.ensureBlobDownloaded(
      blobId: blobId,
      name: 'big-video.bin',
      itemId: item.id,
      expectedSize: totalSize,
    );
    expect(ok, isTrue);
    expect(b.isBlobCached(blobId, expectedSize: totalSize), isTrue);
    expect(progressSamples, isNotEmpty);

    final got = File(storeB.filesystemPath(blobId)!).readAsBytesSync();
    expect(got.length, totalSize);
    expect(got, equals(expected));
  });
}

class _RealHttp extends HttpOverrides {}
