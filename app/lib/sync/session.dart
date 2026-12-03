import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';
import 'url.dart';

/// Persisted login session (refresh token + access token + device).
class Session {
  Session({
    required this.serverUrl,
    required this.userId,
    required this.username,
    required this.accessToken,
    required this.accessExpiresAt,
    required this.refreshToken,
    required this.deviceId,
    required this.deviceName,
    this.transportPin,
    this.cursor,
    this.mustChangePassword = false,
  });

  final String serverUrl;
  final String userId;
  final String username;
  String accessToken;
  int accessExpiresAt;
  String refreshToken;
  final String deviceId;
  final String deviceName;
  String? transportPin;
  String? cursor;
  bool mustChangePassword;

  bool get accessValid {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return accessToken.isNotEmpty && accessExpiresAt > now + 30;
  }

  Map<String, dynamic> toJson() => {
        'server_url': serverUrl,
        'user_id': userId,
        'username': username,
        'access_token': accessToken,
        'access_expires_at': accessExpiresAt,
        'refresh_token': refreshToken,
        'device_id': deviceId,
        'device_name': deviceName,
        'transport_pin': transportPin,
        'cursor': cursor,
        'must_change_password': mustChangePassword,
      };

  factory Session.fromJson(Map<String, dynamic> j) => Session(
        serverUrl: (j['server_url'] ?? '') as String,
        userId: (j['user_id'] ?? '') as String,
        username: (j['username'] ?? '') as String,
        accessToken: (j['access_token'] ?? '') as String,
        accessExpiresAt: (j['access_expires_at'] as num?)?.toInt() ?? 0,
        refreshToken: (j['refresh_token'] ?? '') as String,
        deviceId: (j['device_id'] ?? const Uuid().v4()) as String,
        deviceName: (j['device_name'] ?? 'Flutter') as String,
        transportPin: j['transport_pin'] as String?,
        cursor: j['cursor'] as String?,
        mustChangePassword: j['must_change_password'] == true,
      );

  factory Session.fromTokens({
    required String serverUrl,
    required AuthTokens tokens,
    required String deviceId,
    required String deviceName,
    String? transportPin,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return Session(
      serverUrl: normalizeServer(serverUrl),
      userId: tokens.userId,
      username: tokens.username,
      accessToken: tokens.accessToken,
      accessExpiresAt: now + tokens.accessExpiresIn,
      refreshToken: tokens.refreshToken,
      deviceId: deviceId,
      deviceName: deviceName,
      transportPin: transportPin,
      mustChangePassword: tokens.mustChangePassword,
    );
  }

  void applyTokens(AuthTokens tokens) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    accessToken = tokens.accessToken;
    accessExpiresAt = now + tokens.accessExpiresIn;
    refreshToken = tokens.refreshToken;
    mustChangePassword = tokens.mustChangePassword;
  }
}

const _kSession = 'syncnotes9.session';
const _kDeviceId = 'syncnotes9.device_id';

class SessionStore {
  SessionStore(this.prefs);
  final SharedPreferences prefs;

  Session? load() {
    final raw = prefs.getString(_kSession);
    if (raw == null || raw.isEmpty) return null;
    try {
      return Session.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> save(Session session) =>
      prefs.setString(_kSession, jsonEncode(session.toJson()));

  Future<void> clear() => prefs.remove(_kSession);

  String deviceId() {
    var id = prefs.getString(_kDeviceId);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      prefs.setString(_kDeviceId, id);
    }
    return id;
  }
}
