import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:http/http.dart' as http;

import '../platform/support.dart';
import 'url.dart';

class PinMismatch implements Exception {
  PinMismatch(this.pinned, this.current);
  final String pinned;
  final String current;
  @override
  String toString() => '服务器传输公钥已变更（本地固定 $pinned，当前 $current）';
}

class TransportError implements Exception {
  TransportError(this.status, this.body);
  final int status;
  final String body;
  @override
  String toString() => '传输失败 HTTP $status: $body';
}

class HealthInfo {
  HealthInfo({
    required this.ok,
    required this.protocol,
    required this.version,
    required this.pubB64,
    required this.pin,
    this.trashRetentionDays = 30,
  });
  final bool ok;
  final String protocol;
  final String version;
  final String pubB64;
  final String pin;
  final int trashRetentionDays;
}

/// Application-layer transport: X25519 + HKDF-SHA256 + ChaCha20-Poly1305.
class TransportCancelled implements Exception {
  const TransportCancelled();
  @override
  String toString() => '传输已取消';
}

class Transport {
  Transport({
    required this.baseUrl,
    http.Client? httpClient,
    this.pinnedPin,
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null;

  final String baseUrl;
  final http.Client _http;
  final bool _ownsHttp;
  String? pinnedPin;

  String? sessionId;
  SecretKey? _sessionKey;
  List<int>? _serverPub;
  HealthInfo? lastHealth;
  Future<void>? _opening;

  /// Clears the cached transport session so the next request performs a fresh
  /// X25519 handshake (e.g. after server restart or WebSocket session expiry).
  void invalidateSession() {
    sessionId = null;
    _sessionKey = null;
  }

  static final _x25519 = X25519();
  static final _aead = Chacha20.poly1305Aead();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _sha256 = Sha256();
  static final _rng = Random.secure();

  static const requestTimeout = Duration(seconds: 12);
  final Set<Timer> _timers = {};

  /// Enforces [duration] in production while avoiding untracked FakeTimers
  /// inside Flutter widget tests (which fail `!timersPending` on dispose).
  Future<T> _timed<T>(Future<T> future, [Duration duration = requestTimeout]) {
    if (inFlutterTest) return future;
    final completer = Completer<T>();
    late final Timer timer;
    timer = Timer(duration, () {
      _timers.remove(timer);
      if (!completer.isCompleted) {
        completer.completeError(TimeoutException('请求超时', duration));
      }
    });
    _timers.add(timer);
    future.then(
      (value) {
        timer.cancel();
        _timers.remove(timer);
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        timer.cancel();
        _timers.remove(timer);
        if (!completer.isCompleted) completer.completeError(error, stack);
      },
    );
    return completer.future;
  }

  Future<HealthInfo> health() async {
    final res = await _timed(_http.get(Uri.parse('$baseUrl/health')));
    if (res.statusCode != 200) {
      throw TransportError(res.statusCode, res.body);
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final t = (j['transport'] as Map?)?.cast<String, dynamic>() ?? {};
    final info = HealthInfo(
      ok: j['ok'] == true || j['status'] == 'ok',
      protocol: (j['protocol'] ?? '') as String,
      version: (j['version'] ?? '') as String,
      pubB64: (t['pub'] ?? '') as String,
      pin: (t['pin'] ?? '') as String,
      trashRetentionDays: (j['trash_retention_days'] as num?)?.toInt() ?? 30,
    );
    lastHealth = info;
    _serverPub = base64Decode(info.pubB64);
    return info;
  }

  Future<void> open({bool acceptNewPin = false}) {
    final active = _opening;
    if (active != null && !acceptNewPin) return active;
    late final Future<void> task;
    task = _openImpl(acceptNewPin: acceptNewPin, onDone: () {
      if (identical(_opening, task)) _opening = null;
    });
    _opening = task;
    return task;
  }

  Future<void> _openImpl({
    required bool acceptNewPin,
    required VoidCallback onDone,
  }) async {
    try {
      final info = await health();
      if (info.protocol != 'syncnotes-9') {
        throw StateError('服务器协议是 ${info.protocol}，需要 syncnotes-9');
      }
      if (pinnedPin != null && pinnedPin!.isNotEmpty && pinnedPin != info.pin) {
        if (!acceptNewPin) throw PinMismatch(pinnedPin!, info.pin);
      }
      pinnedPin = info.pin;

      final kp = await _x25519.newKeyPair();
      final pub = await kp.extractPublicKey();
      final res = await _timed(
        _http.post(
          Uri.parse('$baseUrl/v1/open'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'client_eph_pub': base64Encode(pub.bytes)}),
        ),
      );
      if (res.statusCode != 200) {
        throw TransportError(res.statusCode, res.body);
      }
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final newSessionId = j['session_id'] as String;
      final serverEph = base64Decode(j['server_eph_pub'] as String);
      final nonce = base64Decode(j['nonce'] as String);
      final box = base64Decode(j['ciphertext'] as String);

      final serverStatic = SimplePublicKey(_serverPub!, type: KeyPairType.x25519);
      final serverEphKey = SimplePublicKey(serverEph, type: KeyPairType.x25519);
      final dhStatic = await _x25519.sharedSecretKey(
        keyPair: kp,
        remotePublicKey: serverStatic,
      );
      final dhEph = await _x25519.sharedSecretKey(
        keyPair: kp,
        remotePublicKey: serverEphKey,
      );
      final ikm = <int>[
        ...await dhStatic.extractBytes(),
        ...await dhEph.extractBytes(),
      ];
      final newSessionKey = await _hkdf.deriveKey(
        secretKey: SecretKey(ikm),
        nonce: utf8.encode(newSessionId),
        info: utf8.encode('syncnotes-9-transport v1'),
      );
      final opened = await _openBoxWith(newSessionKey, nonce, box);
      final hello = jsonDecode(utf8.decode(opened)) as Map<String, dynamic>;
      if (hello['ok'] != true) {
        throw StateError('握手确认失败');
      }
      sessionId = newSessionId;
      _sessionKey = newSessionKey;
    } finally {
      onDone();
    }
  }

  Future<Map<String, dynamic>> call(
    String method,
    String path, {
    String? authorization,
    Object? body,
  }) async {
    if (_sessionKey == null || sessionId == null) {
      await open();
    }
    Future<Map<String, dynamic>> once() async {
      final inner = <String, dynamic>{
        'method': method,
        'path': path,
        'authorization': ?authorization,
        'body': ?body,
      };
      final (nonce, ciphertext) = await _seal(utf8.encode(jsonEncode(inner)));
      final res = await _timed(
        _http.post(
          Uri.parse('$baseUrl/v1/call'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'session_id': sessionId,
            'nonce': base64Encode(nonce),
            'ciphertext': base64Encode(ciphertext),
          }),
        ),
      );
      if (res.statusCode == 401) {
        throw const _SessionExpired();
      }
      if (res.statusCode != 200) {
        throw TransportError(res.statusCode, res.body);
      }
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final opened = await _openBox(
        base64Decode(j['nonce'] as String),
        base64Decode(j['ciphertext'] as String),
      );
      return jsonDecode(utf8.decode(opened)) as Map<String, dynamic>;
    }

    try {
      return await once();
    } on _SessionExpired {
      await open();
      return once();
    }
  }

  Future<(List<int>, List<int>)> sealBytes(List<int> plaintext) => _seal(plaintext);

  Future<List<int>> openBytes(List<int> nonce, List<int> box) => _openBox(nonce, box);

  /// `nonce || ciphertext`, bound to [aad] so a blob chunk cannot be replayed
  /// onto a different path. Uses compact [Uint8List] to avoid 8× boxed `List<int>`
  /// heap spikes when sealing 4 MB upload chunks.
  Future<Uint8List> sealRaw(List<int> plaintext, List<int> aad) async {
    final (nonce, box) = await _seal(plaintext, aad: aad);
    final out = Uint8List(nonce.length + box.length);
    out.setRange(0, nonce.length, nonce);
    out.setRange(nonce.length, out.length, box);
    return out;
  }

  Future<List<int>> openRaw(List<int> packed, List<int> aad) async {
    if (packed.length < 12 + 16) throw StateError('密文过短');
    return _openBox(packed.sublist(0, 12), packed.sublist(12), aad: aad);
  }

  /// Outer blob request. The body is sealed except for GET, which puts the
  /// seal in `X-SyncNotes-Seal` and leaves the body empty.
  Future<({int status, Map<String, String> headers, List<int> body})> exchange({
    required String method,
    required String path,
    required List<int> plaintext,
    Map<String, String> headers = const {},
    Duration sendTimeout = requestTimeout,
    Duration receiveTimeout = const Duration(seconds: 60),
    void Function(int receivedBytes, int? totalBytes)? onReceiveProgress,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) throw const TransportCancelled();
    if (_sessionKey == null || sessionId == null) {
      await open();
    }
    if (isCancelled?.call() == true) throw const TransportCancelled();
    final aad = utf8.encode('$method $path');
    final sealed = await sealRaw(plaintext, aad);
    final req = http.Request(method, Uri.parse('$baseUrl$path'));
    req.headers['X-SyncNotes-Session'] = sessionId!;
    headers.forEach((k, v) => req.headers[k] = v);
    if (method == 'GET') {
      req.headers['X-SyncNotes-Seal'] = base64Encode(sealed);
    } else {
      req.bodyBytes = sealed;
    }
    final res = await _timed(_http.send(req), sendTimeout);
    if (isCancelled?.call() == true) {
      // Drain cancellation immediately by subscribing and cancelling the stream.
      await res.stream.listen((_) {}).cancel();
      throw const TransportCancelled();
    }
    final contentLength = res.contentLength;
    final bytes = await _timed(() async {
      final out = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in res.stream) {
        if (isCancelled?.call() == true) {
          throw const TransportCancelled();
        }
        out.add(chunk);
        received += chunk.length;
        onReceiveProgress?.call(received, contentLength);
      }
      return out.takeBytes();
    }(), receiveTimeout);
    return (
      status: res.statusCode,
      headers: {for (final e in res.headers.entries) e.key.toLowerCase(): e.value},
      body: bytes,
    );
  }

  Future<(Uint8List, Uint8List)> _seal(List<int> plaintext, {List<int> aad = const []}) async {
    final nonce = _randomBytes(12);
    final box = await _aead.encrypt(
      plaintext,
      secretKey: _sessionKey!,
      nonce: nonce,
      aad: aad,
    );
    final ct = box.cipherText;
    final mac = box.mac.bytes;
    final packed = Uint8List(ct.length + mac.length);
    packed.setRange(0, ct.length, ct);
    packed.setRange(ct.length, packed.length, mac);
    return (nonce, packed);
  }

  Future<List<int>> _openBox(List<int> nonce, List<int> box, {List<int> aad = const []}) =>
      _openBoxWith(_sessionKey!, nonce, box, aad: aad);

  Future<List<int>> _openBoxWith(
    SecretKey key,
    List<int> nonce,
    List<int> box, {
    List<int> aad = const [],
  }) async {
    if (box.length < 16) {
      throw StateError('密文过短');
    }
    final ct = box.sublist(0, box.length - 16);
    final mac = Mac(box.sublist(box.length - 16));
    return _aead.decrypt(
      SecretBox(ct, nonce: nonce, mac: mac),
      secretKey: key,
      aad: aad,
    );
  }

  static Future<String> pinFor(List<int> pub) async {
    final hash = await _sha256.hash(pub);
    return hexEncode(hash.bytes);
  }

  static Uint8List _randomBytes(int n) {
    final out = Uint8List(n);
    for (var i = 0; i < n; i++) {
      out[i] = _rng.nextInt(256);
    }
    return out;
  }

  void close() {
    for (final t in _timers.toList()) {
      t.cancel();
    }
    _timers.clear();
    if (_ownsHttp) _http.close();
  }
}

class _SessionExpired implements Exception {
  const _SessionExpired();
}

