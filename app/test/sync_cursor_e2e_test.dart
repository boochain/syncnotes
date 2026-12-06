import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/sync/controller.dart';

import 'support/test_server.dart';

void main() {
  final bin = TestServer.binaryOrSkip();
  if (bin == null) {
    test('sync cursor e2e', () {}, skip: 'no syncnotes-server binary');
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
  setUp(() => HttpOverrides.global = RealHttp());

  test('a push reply does not skip a lower revision from another device', () async {
    SharedPreferences.setMockInitialValues({});
    final a = SyncController(
      prefs: await SharedPreferences.getInstance(),
      httpClient: ioClient,
      pollInterval: Duration.zero,
      liveUpdates: false,
    );
    addTearDown(a.dispose);
    await a.register(server: server.baseUrl, username: 'cursoruser', password: 'password1');

    SharedPreferences.setMockInitialValues({});
    final b = SyncController(
      prefs: await SharedPreferences.getInstance(),
      httpClient: ioClient,
      pollInterval: Duration.zero,
      liveUpdates: false,
    );
    addTearDown(b.dispose);
    await b.login(server: server.baseUrl, username: 'cursoruser', password: 'password1');
    final fromB = await b.enqueueRecord(text: 'from B');
    await waitFor(() => b.outbox.isEmpty);

    // A pushes next. Its reply carries a higher revision than B's item, which
    // A has not pulled yet; the pull that follows must still deliver it.
    await a.enqueueRecord(text: 'from A');
    await waitFor(() => a.outbox.isEmpty);
    await a.syncNow();
    expect(a.items.containsKey(fromB.id), isTrue, reason: 'cursor=${a.session?.cursor}');
  });

  test('a refused push still lets the device pull', () async {
    SharedPreferences.setMockInitialValues({});
    final a = SyncController(
      prefs: await SharedPreferences.getInstance(),
      httpClient: ioClient,
      pollInterval: Duration.zero,
      liveUpdates: false,
    );
    addTearDown(a.dispose);
    await a.register(server: server.baseUrl, username: 'refuseduser', password: 'password1');
    SharedPreferences.setMockInitialValues({});
    final b = SyncController(
      prefs: await SharedPreferences.getInstance(),
      httpClient: ioClient,
      pollInterval: Duration.zero,
      liveUpdates: false,
    );
    addTearDown(b.dispose);
    await b.login(server: server.baseUrl, username: 'refuseduser', password: 'password1');
    final fromB = await b.enqueueRecord(text: 'from B');
    await waitFor(() => b.outbox.isEmpty);

    // An empty type is refused with 400 by the server.
    await a.enqueueRecord(text: 'bad', type: '', flush: false);
    final result = await a.syncNow();
    expect(result.ok, isFalse);
    expect(a.outbox, hasLength(1), reason: 'the refused change stays queued');
    expect(a.items.containsKey(fromB.id), isTrue, reason: 'pull still ran');
  });
}
