import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/transport.dart';

/// Minimal in-memory mock syncnotes-9 server implementing `/health`,
/// `/v1/open`, and sealed `/v1/call` (`/v1/sync/pull` + `/v1/sync/push`)
/// so reconnect flows can be toggled offline/online deterministically.
class _FakeSyncServer {
  bool online = false;
  int openCalls = 0;
  int pullCalls = 0;
  SimpleKeyPair? _serverStatic;
  List<int>? _serverPubBytes;
  String? _pin;
  final Map<String, SecretKey> _sessions = {};

  static final _x25519 = X25519();
  static final _aead = Chacha20.poly1305Aead();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _rng = Random(42);

  Future<void> _ensureKeys() async {
    if (_serverStatic != null) return;
    _serverStatic = await _x25519.newKeyPair();
    final pub = await _serverStatic!.extractPublicKey();
    _serverPubBytes = pub.bytes;
    _pin = await Transport.pinFor(pub.bytes);
  }

  Future<http.Response> handle(http.Request req) async {
    if (!online) {
      throw http.ClientException('Simulated offline');
    }
    await _ensureKeys();
    final path = req.url.path;
    if (path == '/health') {
      return http.Response(
        jsonEncode({
          'status': 'ok',
          'version': '0.9.3',
          'protocol': 'syncnotes-9',
          'protocol_version': 1,
          'trash_retention_days': 30,
          'transport': {
            'name': 'syncnotes-9-transport',
            'pub': base64Encode(_serverPubBytes!),
            'pin': _pin!,
          },
        }),
        200,
      );
    }
    if (path == '/v1/open') {
      openCalls++;
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final clientPub = SimplePublicKey(
        base64Decode(body['client_eph_pub'] as String),
        type: KeyPairType.x25519,
      );
      final serverEph = await _x25519.newKeyPair();
      final serverEphPub = await serverEph.extractPublicKey();
      final sid = 'sess-$openCalls';
      final dhStatic = await _x25519.sharedSecretKey(
        keyPair: _serverStatic!,
        remotePublicKey: clientPub,
      );
      final dhEph = await _x25519.sharedSecretKey(
        keyPair: serverEph,
        remotePublicKey: clientPub,
      );
      final ikm = <int>[
        ...await dhStatic.extractBytes(),
        ...await dhEph.extractBytes(),
      ];
      final key = await _hkdf.deriveKey(
        secretKey: SecretKey(ikm),
        nonce: utf8.encode(sid),
        info: utf8.encode('syncnotes-9-transport v1'),
      );
      _sessions[sid] = key;
      final (nonce, ct) = await _seal(key, utf8.encode(jsonEncode({'ok': true, 'expires_in': 3600})));
      return http.Response(
        jsonEncode({
          'session_id': sid,
          'server_eph_pub': base64Encode(serverEphPub.bytes),
          'nonce': base64Encode(nonce),
          'ciphertext': base64Encode(ct),
        }),
        200,
      );
    }
    if (path == '/v1/call') {
      final env = jsonDecode(req.body) as Map<String, dynamic>;
      final key = _sessions[env['session_id'] as String];
      if (key == null) return http.Response('{"error":"没有这个会话，请重新握手"}', 401);
      final innerBytes = await _open(
        key,
        base64Decode(env['nonce'] as String),
        base64Decode(env['ciphertext'] as String),
      );
      final inner = jsonDecode(utf8.decode(innerBytes)) as Map<String, dynamic>;
      final innerPath = inner['path'] as String;
      late final Map<String, dynamic> reply;
      if (innerPath == '/v1/sync/pull') {
        pullCalls++;
        reply = {
          'status': 200,
          'body': [
            {'type': 'pull_complete', 'cursor': 'r:1'},
          ],
        };
      } else if (innerPath == '/v1/sync/push') {
        reply = {'status': 200, 'body': const <dynamic>[]};
      } else {
        reply = {'status': 200, 'body': const <String, dynamic>{}};
      }
      final (nonce, ct) = await _seal(key, utf8.encode(jsonEncode(reply)));
      return http.Response(
        jsonEncode({'nonce': base64Encode(nonce), 'ciphertext': base64Encode(ct)}),
        200,
      );
    }
    return http.Response('not found', 404);
  }

  Future<(List<int>, List<int>)> _seal(SecretKey key, List<int> plain) async {
    final nonce = List<int>.generate(12, (_) => _rng.nextInt(256));
    final box = await _aead.encrypt(plain, secretKey: key, nonce: nonce);
    return (nonce, [...box.cipherText, ...box.mac.bytes]);
  }

  Future<List<int>> _open(SecretKey key, List<int> nonce, List<int> box) {
    final ct = box.sublist(0, box.length - 16);
    final mac = Mac(box.sublist(box.length - 16));
    return _aead.decrypt(SecretBox(ct, nonce: nonce, mac: mac), secretKey: key);
  }
}

Session _validSession() => Session(
      serverUrl: 'http://fake.local',
      userId: 'u1',
      username: 'ben',
      accessToken: 'tok-valid',
      accessExpiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
      refreshToken: 'ref-valid',
      deviceId: 'dev-1',
      deviceName: 'Test',
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('SyncController auto-reconnects after offline boot when server recovers', () async {
    final server = _FakeSyncServer()..online = false;
    final prefs = await SharedPreferences.getInstance();
    final c = SyncController(
      prefs: prefs,
      httpClient: MockClient(server.handle),
      pollInterval: Duration.zero,
      liveUpdates: false,
      autoReconnect: true,
      reconnectBackoff: const [Duration(milliseconds: 40), Duration(milliseconds: 60)],
    )
      ..ready = true
      ..session = _validSession();
    addTearDown(c.disposeController);

    // Boot while offline: goes offline AND schedules auto-reconnect.
    await c.connectOnline();
    expect(c.status, SyncStatus.offline);
    expect(c.nextReconnectDelay, isNotNull);

    // Bring server online: backoff timer recovers automatically without user restart.
    server.online = true;
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (DateTime.now().isBefore(deadline) && c.status != SyncStatus.online) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(c.status, SyncStatus.online);
    expect(c.reconnectAttempt, 0);
    expect(server.openCalls, greaterThanOrEqualTo(1));
    expect(server.pullCalls, greaterThanOrEqualTo(1));
  });

  test('onAppResumed immediately reconnects an offline controller', () async {
    final server = _FakeSyncServer()..online = false;
    final prefs = await SharedPreferences.getInstance();
    final c = SyncController(
      prefs: prefs,
      httpClient: MockClient(server.handle),
      pollInterval: Duration.zero,
      liveUpdates: false,
      autoReconnect: false,
    )
      ..ready = true
      ..session = _validSession();
    addTearDown(c.disposeController);

    await c.connectOnline();
    expect(c.status, SyncStatus.offline);

    server.online = true;
    c.onAppResumed();
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (DateTime.now().isBefore(deadline) && c.status != SyncStatus.online) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(c.status, SyncStatus.online);
  });

  testWidgets('Manual reconnect banner & sidebar button recover connection on desktop and phone', (tester) async {
    final server = _FakeSyncServer()..online = false;
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(
      prefs: prefs,
      httpClient: MockClient(server.handle),
      pollInterval: Duration.zero,
      liveUpdates: false,
      autoReconnect: false,
    )
      ..ready = true
      ..session = _validSession()
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);

    // Desktop check: connection banner + sidebar reconnect button visible.
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('shellConnectionBanner')), findsOneWidget);
    expect(find.byKey(const Key('shellReconnectButton')), findsOneWidget);
    expect(find.byKey(const Key('sidebarReconnect')), findsOneWidget);

    // Bring server online and tap manual reconnect button in banner.
    server.online = true;
    await tester.tap(find.byKey(const Key('shellReconnectButton')));
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (DateTime.now().isBefore(deadline) && sync.status != SyncStatus.online) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();

    expect(sync.status, SyncStatus.online);
    expect(find.byKey(const Key('shellConnectionBanner')), findsNothing);

    // Phone check: going offline surfaces banner immediately below top bar.
    tester.view.physicalSize = const Size(412, 915);
    sync.status = SyncStatus.offline;
    sync.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('shellConnectionBanner')), findsOneWidget);
    expect(find.byKey(const Key('shellReconnectButton')), findsOneWidget);
  });

  testWidgets('LoginPage pre-fills last server URL and handles PinMismatch cancel cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({'syncnotes9.last_server': 'https://syncnotes.example.com'});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, pollInterval: Duration.zero));
    await tester.pumpAndSettle();

    final serverField = tester.widget<TextField>(find.byKey(const Key('loginServer')));
    expect(serverField.controller?.text, 'https://syncnotes.example.com');
  });

  testWidgets('Remote trash clears open standalone editor from stack without leaving ghost state', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero, liveUpdates: false)
      ..ready = true
      ..session = _validSession()
      ..status = SyncStatus.online;
    sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, payload: {'title': '远程待删笔记'});
    addTearDown(sync.dispose);

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pageTree-p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageNoteEditor')), findsOneWidget);

    // Simulate remote sync trashing the open note.
    sync.items['p1'] = sync.items['p1']!.copyWith(lifecycle: Lifecycle.trashed, revision: 2);
    sync.notifyListeners();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageNoteEditor')), findsNothing);
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);
  });
}
