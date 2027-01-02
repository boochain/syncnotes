import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/disk_blob_store.dart';
import 'package:syncnotes/sync/transfers.dart';

import 'support/test_server.dart';

void main() {
  group('DiskBlobStore.writeAt', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('syncnotes-writeat-'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('patches in place, appends, and leaves later bytes alone', () async {
      final store = DiskBlobStore(dir);
      await store.writeAt('a', 0, utf8.encode('hello world'));
      await store.writeAt('a', 6, utf8.encode('WORLD'));
      await store.writeAt('a', 0, utf8.encode('J'));
      expect(utf8.decode(await store.readRange('a', 0, 11)), 'Jello WORLD');
      await store.writeAt('a', 11, utf8.encode('!'));
      expect(await store.lengthOf('a'), 12);
      expect(store.hasComplete('a', 12), isTrue);
    });
  });

  final bin = TestServer.binaryOrSkip();
  if (bin == null) {
    test('blob resume e2e', () {}, skip: 'no syncnotes-server binary');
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

  test('a staged upload survives sign-out and resumes, and a finished blob re-attaches', () async {
    final prefs = await SharedPreferences.getInstance();
    final filesDir = Directory.systemTemp.createTempSync('syncnotes-resume-files-');
    addTearDown(() => filesDir.deleteSync(recursive: true));
    final files = DiskBlobStore(filesDir);
    final c = SyncController(prefs: prefs, httpClient: ioClient, pollInterval: Duration.zero, files: files);
    addTearDown(c.dispose);
    await c.register(server: server.baseUrl, username: 'resumeuser', password: 'password1');

    final first = await c.createFile(name: 'a.txt', size: 5, mime: 'text/plain');
    final second = await c.createFile(name: 'b.txt', size: 5, mime: 'text/plain');
    await waitFor(() => c.outbox.isEmpty);
    final ns = c.local!.namespace;

    // What an app killed mid-upload leaves behind: staged bytes plus the
    // persisted queue row, but nothing attached to the item yet.
    await files.stage(id: 'blob-resume-1', bytes: utf8.encode('hello'));
    await c.logout();
    await prefs.setString(
      'syncnotes9.$ns.uploads',
      jsonEncode([
        {'id': 'job-1', 'blob_id': 'blob-resume-1', 'item_id': first.id, 'name': 'a.txt', 'total': 5},
      ]),
    );

    await c.login(server: server.baseUrl, username: 'resumeuser', password: 'password1');
    await waitFor(() => c.items[first.id]?.payload['blob_id'] == 'blob-resume-1' && c.outbox.isEmpty);
    expect(c.items[first.id]!.payload['blob_id'], 'blob-resume-1',
        reason: c.transfers.jobs.map((j) => '${j.phase} ${j.error}').join(';'));
    expect(prefs.getString('syncnotes9.$ns.uploads'), isNull, reason: 'finished uploads leave the queue');

    // The server already holds the blob (only the `complete` reply was lost):
    // the retry must attach it instead of failing with "already complete".
    await c.logout();
    await prefs.setString(
      'syncnotes9.$ns.uploads',
      jsonEncode([
        {'id': 'job-2', 'blob_id': 'blob-resume-1', 'item_id': second.id, 'name': 'b.txt', 'total': 5},
      ]),
    );
    await c.login(server: server.baseUrl, username: 'resumeuser', password: 'password1');
    await waitFor(() => c.items[second.id]?.payload['blob_id'] == 'blob-resume-1' && c.outbox.isEmpty);
    final job = c.transfers.jobs.singleWhere((j) => j.direction == TransferDirection.upload);
    expect(job.phase, TransferPhase.done, reason: job.error);
    expect(c.items[second.id]!.payload['blob_id'], 'blob-resume-1');
  });

  test('a partial download resumes from the bytes already on disk', () async {
    final prefs = await SharedPreferences.getInstance();
    final sender = SyncController(prefs: prefs, httpClient: ioClient, pollInterval: Duration.zero);
    addTearDown(sender.dispose);
    await sender.register(server: server.baseUrl, username: 'partialuser', password: 'password1');
    await sender.ingestLocalFile(name: 'p.txt', bytes: utf8.encode('0123456789abcdef'), mime: 'text/plain');
    await waitFor(() =>
        sender.items.values.any((i) => i.type == 'file' && i.payload['blob_id'] != null) && sender.outbox.isEmpty);
    final blobId = sender.items.values.singleWhere((i) => i.type == 'file').payload['blob_id'] as String;

    SharedPreferences.setMockInitialValues({});
    final otherPrefs = await SharedPreferences.getInstance();
    final dir = Directory.systemTemp.createTempSync('syncnotes-partial-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final local = DiskBlobStore(dir);
    // First 6 bytes arrived before the previous run stopped.
    await local.writeAt(blobId, 0, utf8.encode('012345'));
    final receiver =
        SyncController(prefs: otherPrefs, httpClient: ioClient, pollInterval: Duration.zero, files: local);
    addTearDown(receiver.dispose);
    await receiver.login(server: server.baseUrl, username: 'partialuser', password: 'password1');
    final item = receiver.items.values.singleWhere((i) => i.type == 'file');
    await receiver.openSavedFile(item);
    await waitFor(() => receiver.transfers.jobs.any((j) => j.phase == TransferPhase.done || j.phase == TransferPhase.error));
    final job = receiver.transfers.jobs.single;
    expect(job.phase, TransferPhase.done, reason: job.error);
    expect(utf8.decode(await local.readRange(blobId, 0, 16)), '0123456789abcdef');
    expect(await local.lengthOf(blobId), 16);
  });
}
