import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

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

  static final _x25519 = X25519();
  static final _aead = Chacha20.poly1305Aead();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _sha256 = Sha256();
  static final _rng = Random.secure();

  Future<HealthInfo> health() async {
    final res = await _http.get(Uri.parse('$baseUrl/health'));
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

  Future<void> open({bool acceptNewPin = false}) async {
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
    final res = await _http.post(
      Uri.parse('$baseUrl/v1/open'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'client_eph_pub': base64Encode(pub.bytes)}),
    );
    if (res.statusCode != 200) {
      throw TransportError(res.statusCode, res.body);
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    sessionId = j['session_id'] as String;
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
    _sessionKey = await _hkdf.deriveKey(
      secretKey: SecretKey(ikm),
      nonce: utf8.encode(sessionId!),
      info: utf8.encode('syncnotes-9-transport v1'),
    );
    final opened = await _openBox(nonce, box);
    final hello = jsonDecode(utf8.decode(opened)) as Map<String, dynamic>;
    if (hello['ok'] != true) {
      throw StateError('握手确认失败');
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
      final res = await _http.post(
        Uri.parse('$baseUrl/v1/call'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'session_id': sessionId,
          'nonce': base64Encode(nonce),
          'ciphertext': base64Encode(ciphertext),
        }),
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

  Future<(List<int>, List<int>)> _seal(List<int> plaintext) async {
    final nonce = _randomBytes(12);
    final box = await _aead.encrypt(
      plaintext,
      secretKey: _sessionKey!,
      nonce: nonce,
    );
    return (nonce, [...box.cipherText, ...box.mac.bytes]);
  }

  Future<List<int>> _openBox(List<int> nonce, List<int> box) async {
    if (box.length < 16) {
      throw StateError('密文过短');
    }
    final ct = box.sublist(0, box.length - 16);
    final mac = Mac(box.sublist(box.length - 16));
    return _aead.decrypt(
      SecretBox(ct, nonce: nonce, mac: mac),
      secretKey: _sessionKey!,
    );
  }

  static Future<String> pinFor(List<int> pub) async {
    final hash = await _sha256.hash(pub);
    return hexEncode(hash.bytes);
  }

  static List<int> _randomBytes(int n) =>
      List<int>.generate(n, (_) => _rng.nextInt(256), growable: false);

  void close() {
    if (_ownsHttp) _http.close();
  }
}

class _SessionExpired implements Exception {
  const _SessionExpired();
}

