import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/io_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/sync/models.dart';

String? resolveServerBin() {
  final env = Platform.environment['SYNCNOTES_SERVER_BIN'];
  if (env != null && env.isNotEmpty) {
    return File(env).existsSync() ? File(env).absolute.path : env;
  }
  for (final c in [
    '../server/target/debug/syncnotes-server',
    '../server/target/release/syncnotes-server',
    'server/target/debug/syncnotes-server',
    'server/target/release/syncnotes-server',
  ]) {
    final f = File(c);
    if (f.existsSync()) return f.absolute.path;
  }
  return null;
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final iterations = timeout.inMilliseconds ~/ 50;
  for (var i = 0; i < iterations; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

Future<void> _waitSynced(SyncController c) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline) &&
      (c.outbox.isNotEmpty || c.items.values.any((i) => i.pending))) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  final bin = resolveServerBin();
  final missing = bin == null || !File(bin).existsSync();
  final required =
      (Platform.environment['SYNCNOTES_SERVER_BIN'] ?? '').isNotEmpty;

  if (missing && required) {
    test('SYNCNOTES_SERVER_BIN must point at a built server', () {
      fail('SYNCNOTES_SERVER_BIN=$bin does not exist');
    });
    return;
  }
  if (missing) {
    test(
      'auth/sync e2e (skipped — build the server or set SYNCNOTES_SERVER_BIN)',
      () {},
      skip: 'no syncnotes-server binary on this machine',
    );
    return;
  }

  final serverBin = bin;
  late Process server;
  late Directory dataDir;
  late String baseUrl;
  late int port;
  late IOClient ioClient;

  setUpAll(() async {
    // flutter_test_config initializes TestWidgetsFlutterBinding, which stubs
    // HttpClient. Restore a real implementation before opening any sockets.
    HttpOverrides.global = _RealHttpOverrides();
    ioClient = IOClient(
      HttpClient()..idleTimeout = const Duration(milliseconds: 1),
    );
    port = await _freePort();
    dataDir = await Directory.systemTemp.createTemp('syncnotes9-e2e-');
    baseUrl = 'http://127.0.0.1:$port';
    server = await Process.start(
      serverBin,
      ['--bind', '127.0.0.1:$port', '--data-dir', dataDir.path],
      environment: {...Platform.environment, 'RUST_LOG': 'info'},
    );
    final errors = StringBuffer();
    server.stderr
        .transform(const SystemEncoding().decoder)
        .listen(errors.write);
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
      fail('server did not become ready on $baseUrl\n$errors');
    }
  });

  tearDownAll(() async {
    server.kill(ProcessSignal.sigkill);
    await server.exitCode;
    ioClient.close();
    if (dataDir.existsSync()) {
      await dataDir.delete(recursive: true);
    }
  });

  setUp(() {
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});
  });

  String uniqueUser() {
    final n = DateTime.now().microsecondsSinceEpoch + Random().nextInt(999);
    return 'u$n';
  }

  test(
    'register, refresh, offline queue, and first-class conflict copies',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final c = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'Test',
      );
      addTearDown(c.dispose);

      final user = uniqueUser();
      final recovery = await c.register(
        server: baseUrl,
        username: user,
        password: 'password1',
      );
      expect(recovery, isNotEmpty);
      expect(c.signedIn, isTrue);
      expect(c.session?.transportPin, isNotEmpty);

      await c.enqueueRecord(text: '第一条消息');
      // enqueueRecord kicks off syncNow; wait for it to land.
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (DateTime.now().isBefore(deadline) &&
          (c.items.values.isEmpty ||
              c.items.values.every((i) => i.pending) ||
              c.outbox.isNotEmpty)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        c.outbox,
        isEmpty,
        reason:
            'lastError=${c.lastError} status=${c.status} items=${c.items.length}',
      );
      final original = c.items.values.singleWhere(
        (i) => i.title.contains('第一条消息'),
      );
      expect(original.pending, isFalse);
      expect(original.revision, greaterThan(0));

      // Access token is expired: refresh should happen automatically on the next sync.
      c.session!.accessExpiresAt = 0;
      await c.syncNow();
      expect(c.session!.accessValid, isTrue);
      expect(c.status, SyncStatus.online);

      // Stale base revision → server conflict → a first-class conflict copy in the outbox/cache.
      c.outbox.add(
        Change(
          id: original.id,
          type: original.type,
          baseRevision: 0,
          clientMutationId: 'stale-mut',
          payload: {'text': '过期的客户端改动'},
        ),
      );
      await c.syncNow();
      final copies = c.items.values.where((i) => i.conflict).toList();
      expect(copies, isNotEmpty);
      expect(copies.first.title, contains('冲突副本'));
      expect(c.items[original.id]?.payload['text'], isNot('过期的客户端改动'));

      // A new controller restores the session (stay signed in across restart).
      final c2 = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'Test',
      );
      addTearDown(c2.dispose);
      await c2.restore();
      expect(c2.signedIn, isTrue);
      expect(c2.session!.username, user);
      expect(c2.items.values.any((i) => i.title.contains('第一条消息')), isTrue);

      await c2.logout();
      expect(c2.signedIn, isFalse);

      // Recovery code signs the same account back in with a new password.
      await c2.recover(
        server: baseUrl,
        username: user,
        recoveryCode: recovery,
        newPassword: 'password2',
      );
      expect(c2.signedIn, isTrue);
      expect(c2.session!.username, user);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'an edit queued before the create is acknowledged is not dropped',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final c = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'Test',
      );
      addTearDown(c.dispose);
      await c.register(
        server: baseUrl,
        username: uniqueUser(),
        password: 'password1',
      );

      final created = await c.enqueueRecord(text: '草稿', flush: false);
      await c.enqueueUpdate(created.id, payload: {'text': '定稿'}, flush: false);
      final result = await c.syncNow();
      expect(result.ok, isTrue, reason: '${result.message} ${c.lastError}');
      await _waitSynced(c);

      expect(c.outbox, isEmpty);
      expect(c.items[created.id]?.payload['text'], '定稿');
      expect(c.items[created.id]?.pending, isFalse);
      expect(c.items.values.where((i) => i.conflict), isEmpty);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test(
    'inbox notes, folders and files sync, move, search and trash with children',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final c = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'Test',
      );
      addTearDown(c.dispose);
      await c.register(
        server: baseUrl,
        username: uniqueUser(),
        password: 'password1',
      );

      final folder = await c.createFolder(name: '资料');
      final note = await c.createNote(title: '周报', body: '本周进度');
      final file = await c.createFile(
        name: '门票.pdf',
        size: 4096,
        parentId: folder.id,
      );
      await _waitSynced(c);

      expect(c.inboxItems(query: '周报').map((i) => i.id), contains(note.id));
      expect(
        c.inboxItems(kind: InboxKind.files).any((i) => i.id == folder.id),
        isTrue,
      );
      expect(
        c.inboxItems(kind: InboxKind.files).any((i) => i.id == file.id),
        isFalse,
      );
      expect(
        c.inboxItems(kind: InboxKind.files, folderId: folder.id).single.id,
        file.id,
      );

      await c.moveTo(note.id, folder.id);
      await _waitSynced(c);
      expect(c.items[note.id]!.parentId, folder.id);

      await c.enqueueRecord(
        type: 'future_widget',
        payload: {'title': '未来', 'extra': 7},
      );
      await _waitSynced(c);
      final weird = c.items.values.singleWhere(
        (i) => i.type == 'future_widget',
      );
      expect(weird.payload['extra'], 7);

      await c.trashItem(folder.id);
      await _waitSynced(c);
      expect(c.items[folder.id]?.lifecycle, Lifecycle.trashed);
      expect(c.items[file.id]?.lifecycle, Lifecycle.trashed);
      expect(c.items[note.id]?.lifecycle, Lifecycle.trashed);
      expect(c.inboxItems().map((i) => i.type).toSet(), {'future_widget'});
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'page and block items sync through the queue and stay out of the inbox list',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final user = uniqueUser();
      final c = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'TestA',
      );
      addTearDown(c.dispose);
      await c.register(server: baseUrl, username: user, password: 'password1');

      final page = await c.createNote(title: '实验页');
      expect(page.type, 'page');
      const blockId = '11111111-2222-3333-4444-555555555555';
      await c.enqueueRecord(
        id: blockId,
        type: 'block',
        parentId: page.id,
        payload: {
          'block_type': 'paragraph',
          'text': '你好块',
          'order': 1000,
          'spans': [
            {
              'start': 0,
              'end': 2,
              'marks': ['bold'],
            },
          ],
        },
      );
      await _waitSynced(c);
      expect(c.items[blockId]!.parentId, page.id);
      expect(c.items[blockId]!.payload['text'], '你好块');
      expect(c.inboxItems().any((i) => i.type == 'block'), isFalse);

      final c2 = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'TestB',
      );
      addTearDown(c2.dispose);
      await c2.login(server: baseUrl, username: user, password: 'password1');
      await _waitSynced(c2);
      final pulled = c2.items[blockId];
      expect(pulled, isNotNull);
      expect(pulled!.payload['text'], '你好块');
      expect(pulled.payload['spans'], isNotEmpty);
      expect(c2.items[page.id]!.type, 'page');
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'tasks, subtasks and linked to-do blocks sync through the queue',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final user = uniqueUser();
      final c = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'TestA',
      );
      addTearDown(c.dispose);
      await c.register(server: baseUrl, username: user, password: 'password1');

      final task = await c.createTask(title: '发布 0.9');
      final child = await c.createTask(title: '写文档', parentId: task.id);
      await _waitSynced(c);
      expect(c.items[task.id]!.type, 'task');
      expect(c.items[child.id]!.parentId, task.id);
      expect(c.inboxItems().any((i) => i.id == task.id), isTrue);

      await c.enqueueUpdate(
        child.id,
        payload: {
          ...c.items[child.id]!.payload,
          'status': 'done',
          'done': true,
          'completed': true,
          'completed_at': DateTime.now().millisecondsSinceEpoch,
        },
      );
      await _waitSynced(c);

      const blockId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
      await c.enqueueRecord(
        id: blockId,
        type: 'block',
        payload: {
          'block_type': 'todo',
          'text': '发布 0.9',
          'checked': false,
          'task_id': task.id,
          'order': 1000,
        },
      );
      await _waitSynced(c);

      final c2 = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'TestB',
      );
      addTearDown(c2.dispose);
      await c2.login(server: baseUrl, username: user, password: 'password1');
      await _waitSynced(c2);
      expect(c2.items[task.id]!.payload['title'], '发布 0.9');
      expect(c2.items[child.id]!.payload['status'], 'done');
      expect(c2.items[blockId]!.payload['task_id'], task.id);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'login shell can register and sync a message end-to-end',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final prefs = await SharedPreferences.getInstance();
      final user = uniqueUser();
      await tester.pumpWidget(
        SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
          themeMode: ThemeMode.light,
          prefs: prefs,
          httpClient: ioClient,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pump();
      await pumpUntil(tester, find.byKey(const Key('pageLogin')));
      expect(find.byKey(const Key('pageLogin')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('loginServer')), baseUrl);
      await tester.enterText(find.byKey(const Key('loginUsername')), user);
      await tester.enterText(
        find.byKey(const Key('loginPassword')),
        'password1',
      );
      await tester.tap(find.byKey(const Key('registerSubmit')));
      await tester.pump();

      await pumpUntil(tester, find.byKey(const Key('ackRecoveryCode')));
      if (find.byKey(const Key('ackRecoveryCode')).evaluate().isEmpty) {
        final err = find.byKey(const Key('loginError'));
        final errText = err.evaluate().isEmpty
            ? 'no loginError'
            : tester.widget<Text>(err).data;
        fail(
          'recovery dialog did not appear; loginError=$errText '
          'pageLogin=${find.byKey(const Key('pageLogin')).evaluate().length} '
          'pageInbox=${find.byKey(const Key('pageInbox')).evaluate().length}',
        );
      }
      await tester.tap(find.byKey(const Key('ackRecoveryCode')));
      await tester.pump();
      await pumpUntil(tester, find.byKey(const Key('pageInbox')));
      expect(find.byKey(const Key('pageInbox')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('inboxComposer')), '壳里发出的消息');
      await tester.tap(find.byKey(const Key('inboxSend')));
      await tester.pump();
      await pumpUntil(tester, find.textContaining('壳里发出的消息'));
      expect(find.textContaining('壳里发出的消息'), findsOneWidget);

      // Recreate the app with the same prefs: still signed in, record still there.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(
        SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
          themeMode: ThemeMode.light,
          prefs: prefs,
          httpClient: ioClient,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pump();
      await pumpUntil(
        tester,
        find.byKey(const Key('pageInbox')),
        timeout: const Duration(seconds: 20),
      );
      expect(find.byKey(const Key('pageLogin')), findsNothing);
      expect(find.byKey(const Key('pageInbox')), findsOneWidget);
      expect(find.textContaining('壳里发出的消息'), findsOneWidget);
      // Flush real HttpClient idle timers so FakeAsync does not fail the test.
      await tester.pump(const Duration(seconds: 1));
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  test(
    'calendar events sync through the queue and stay out of the inbox',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final user = uniqueUser();
      final c = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'TestA',
      );
      addTearDown(c.dispose);
      await c.register(server: baseUrl, username: user, password: 'password1');

      final event = await c.createCalendar(
        title: '评审会',
        role: CalendarRole.event,
        payload: {
          'start_date': '2026-12-11',
          'end_date': '2026-12-11',
          'all_day': false,
          'start_time': '14:00',
          'end_time': '15:00',
          'timezone': 'Asia/Shanghai',
          'reminders': [0, 1],
        },
      );
      final sub = await c.createCalendar(
        title: '流媒体',
        role: CalendarRole.subscription,
        payload: {
          'start_date': '2026-12-01',
          'billing': {
            'cycle': 'monthly',
            'interval': 1,
            'interval_unit': 'month',
            'auto_renew': true,
            'amount': 18,
            'currency': 'CNY',
            'status': 'active',
          },
        },
      );
      await _waitSynced(c);
      expect(c.items[event.id]!.type, calendarItemType);
      expect(c.items[event.id]!.payload['role'], 'event');
      expect(c.items[sub.id]!.payload['role'], 'subscription');
      expect(
        c.inboxItems().any((i) => i.id == event.id || i.id == sub.id),
        isFalse,
      );

      final c2 = SyncController(
        prefs: prefs,
        pollInterval: Duration.zero,
        deviceName: 'TestB',
      );
      addTearDown(c2.dispose);
      await c2.login(server: baseUrl, username: user, password: 'password1');
      await _waitSynced(c2);
      expect(c2.items[event.id]!.payload['title'], '评审会');
      expect(c2.items[event.id]!.payload['start_time'], '14:00');
      expect(c2.items[sub.id]!.payload['billing']['amount'], 18);
      expect(c2.inboxItems().any((i) => i.id == event.id), isFalse);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'changePassword updates credentials on real server using old_password',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final user = uniqueUser();
      final c = SyncController(prefs: prefs, pollInterval: Duration.zero, deviceName: 'PwdA');
      addTearDown(c.dispose);
      await c.register(server: baseUrl, username: user, password: 'password1');
      await c.changePassword(currentPassword: 'password1', newPassword: 'password2');

      final c2 = SyncController(prefs: prefs, pollInterval: Duration.zero, deviceName: 'PwdB');
      addTearDown(c2.dispose);
      await expectLater(
        c2.login(server: baseUrl, username: user, password: 'password1'),
        throwsA(isA<Exception>()),
      );
      await c2.login(server: baseUrl, username: user, password: 'password2');
      expect(c2.signedIn, isTrue);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}

class _RealHttpOverrides extends HttpOverrides {}
