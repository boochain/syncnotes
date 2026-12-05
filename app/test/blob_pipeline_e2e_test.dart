import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/platform/open_path.dart';
import 'package:syncnotes/sync/controller.dart';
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
    final downDeadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(downDeadline)) {
      final jobs = receiver.transfers.jobs.where((j) => j.direction == TransferDirection.download);
      if (jobs.isNotEmpty && jobs.every((j) => j.phase == TransferPhase.done)) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final download = receiver.transfers.jobs.singleWhere((j) => j.direction == TransferDirection.download);
    expect(download.phase, TransferPhase.done, reason: download.error);
    final blobId = uploaded.payload['blob_id'] as String;
    final bytes = await receiver.debugFiles!.readRange(blobId, 0, disk.lengthSync());
    expect(String.fromCharCodes(bytes), 'pipeline-bytes');
    var opened = '';
    OpenPathHook.debugOpen = (path, {mime}) async {
      opened = path;
      return true;
    };
    addTearDown(() => OpenPathHook.debugOpen = null);
    final message = await receiver.openSavedFile(receiver.items.values.firstWhere((i) => i.payload['blob_id'] == blobId));
    expect(message, isNull);
    expect(opened, isNotEmpty);
    expect(File(opened).readAsStringSync(), 'pipeline-bytes');
  });
}

class _RealHttp extends HttpOverrides {}
