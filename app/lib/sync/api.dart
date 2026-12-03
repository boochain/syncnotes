import 'models.dart';
import 'transport.dart';

class ApiError implements Exception {
  ApiError(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;
  @override
  String toString() => message.isEmpty ? '请求失败 ($status $code)' : message;
}

class SyncApi {
  SyncApi(this.transport);
  final Transport transport;

  Future<Map<String, dynamic>> _post(
    String path, {
    String? access,
    Map<String, dynamic>? body,
  }) async {
    final res = await transport.call(
      'POST',
      path,
      authorization: access == null ? null : 'Bearer $access',
      body: body,
    );
    final status = (res['status'] as num?)?.toInt() ?? 0;
    final payload = res['body'];
    if (status >= 400) {
      if (payload is Map) {
        throw ApiError(
          status,
          (payload['error'] ?? '') as String,
          (payload['message'] ?? '') as String,
        );
      }
      throw ApiError(status, 'error', '$payload');
    }
    if (payload is Map<String, dynamic>) return payload;
    if (payload is Map) return Map<String, dynamic>.from(payload);
    return {'_list': payload};
  }

  Future<AuthTokens> register({
    required String username,
    required String password,
    required String deviceId,
    required String deviceName,
  }) async {
    final body = await _post('/v1/auth/register', body: {
      'username': username,
      'password': password,
      'device_id': deviceId,
      'device_name': deviceName,
    });
    return AuthTokens.fromJson(body);
  }

  Future<AuthTokens> login({
    required String username,
    required String password,
    required String deviceId,
    required String deviceName,
  }) async {
    final body = await _post('/v1/auth/login', body: {
      'username': username,
      'password': password,
      'device_id': deviceId,
      'device_name': deviceName,
    });
    return AuthTokens.fromJson(body);
  }

  Future<AuthTokens> refresh({
    required String refreshToken,
    required String deviceId,
  }) async {
    final body = await _post('/v1/auth/refresh', body: {
      'refresh_token': refreshToken,
      'device_id': deviceId,
    });
    return AuthTokens.fromJson(body);
  }

  Future<void> logout({required String access, required String refreshToken}) async {
    await _post('/v1/auth/logout', access: access, body: {
      'refresh_token': refreshToken,
    });
  }

  Future<AuthTokens> recover({
    required String username,
    required String recoveryCode,
    required String newPassword,
    required String deviceId,
    required String deviceName,
  }) async {
    final body = await _post('/v1/auth/recover', body: {
      'username': username,
      'recovery_code': recoveryCode,
      'new_password': newPassword,
      'device_id': deviceId,
      'device_name': deviceName,
    });
    return AuthTokens.fromJson(body);
  }

  Future<AuthTokens> changePassword({
    required String access,
    required String currentPassword,
    required String newPassword,
    required String deviceId,
  }) async {
    final body = await _post('/v1/auth/change-password', access: access, body: {
      'current_password': currentPassword,
      'new_password': newPassword,
      'device_id': deviceId,
    });
    return AuthTokens.fromJson(body);
  }

  Future<String> newRecoveryCode({required String access, required String password}) async {
    final body = await _post('/v1/auth/recovery-code', access: access, body: {
      'password': password,
    });
    return body['recovery_code'] as String;
  }

  Future<({List<Item> items, String cursor})> pull({
    required String access,
    String? cursor,
    int limit = 200,
  }) async {
    final body = await _post('/v1/sync/pull', access: access, body: {
      'cursor': ?cursor,
      'limit': limit,
    });
    return parseSyncMessages(body);
  }

  Future<List<Map<String, dynamic>>> push({
    required String access,
    required List<Change> changes,
  }) async {
    final body = await _post('/v1/sync/push', access: access, body: {
      'changes': changes.map((c) => c.toJson()).toList(),
    });
    return syncMessageList(body);
  }
}

/// HTTP push/pull bodies are arrays of tagged server messages (same as WebSocket).
List<Map<String, dynamic>> syncMessageList(Map<String, dynamic> body) {
  final raw = body['_list'] ?? body['messages'] ?? body;
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (e is Map) Map<String, dynamic>.from(e),
  ];
}

({List<Item> items, String cursor}) parseSyncMessages(Map<String, dynamic> body) {
  final items = <Item>[];
  var cursor = '';
  for (final msg in syncMessageList(body)) {
    switch (msg['type']) {
      case 'apply':
        if (msg['item'] is Map) {
          items.add(Item.fromJson(Map<String, dynamic>.from(msg['item'] as Map)));
        }
      case 'pull_complete':
        cursor = (msg['cursor'] ?? '') as String;
    }
  }
  return (items: items, cursor: cursor);
}
