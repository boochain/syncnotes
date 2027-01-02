import 'package:characters/characters.dart';

enum Lifecycle { active, trashed, purged }

/// Truncate by grapheme cluster so a title never splits an emoji in half.
String clipGraphemes(String value, int max) {
  if (max < 0) return '';
  final chars = value.characters;
  if (chars.length <= max) return value;
  return chars.take(max).toString();
}

Lifecycle lifecycleFrom(String? s) => switch (s) {
  'trashed' => Lifecycle.trashed,
  'purged' => Lifecycle.purged,
  _ => Lifecycle.active,
};

String lifecycleWire(Lifecycle l) => switch (l) {
  Lifecycle.active => 'active',
  Lifecycle.trashed => 'trashed',
  Lifecycle.purged => 'purged',
};

class Item {
  Item({
    required this.id,
    required this.type,
    this.parentId,
    required this.revision,
    this.lifecycle = Lifecycle.active,
    this.payload = const {},
    this.lastMutationId,
    this.updatedAt = 0,
    this.createdAt = 0,
    this.pending = false,
    this.conflict = false,
  });

  final String id;
  final String type;
  final String? parentId;
  final int revision;
  final Lifecycle lifecycle;
  final Map<String, dynamic> payload;
  final String? lastMutationId;
  final int updatedAt;
  final int createdAt;
  final bool pending;
  final bool conflict;

  String get title {
    final t =
        payload['title'] ??
        payload['name'] ??
        payload['filename'] ??
        payload['text'] ??
        '';
    return t.toString();
  }

  Item copyWith({
    String? parentId,
    bool clearParent = false,
    int? revision,
    Lifecycle? lifecycle,
    Map<String, dynamic>? payload,
    String? lastMutationId,
    int? updatedAt,
    bool? pending,
    bool? conflict,
  }) => Item(
    id: id,
    type: type,
    parentId: clearParent ? null : (parentId ?? this.parentId),
    revision: revision ?? this.revision,
    lifecycle: lifecycle ?? this.lifecycle,
    payload: payload ?? this.payload,
    lastMutationId: lastMutationId ?? this.lastMutationId,
    updatedAt: updatedAt ?? this.updatedAt,
    createdAt: createdAt,
    pending: pending ?? this.pending,
    conflict: conflict ?? this.conflict,
  );

  factory Item.fromJson(Map<String, dynamic> j) => Item(
    id: j['id'] as String,
    type: (j['type'] ?? 'unknown') as String,
    parentId: j['parent_id'] as String?,
    revision: (j['revision'] as num?)?.toInt() ?? 0,
    lifecycle: lifecycleFrom(j['lifecycle'] as String?),
    payload: j['payload'] is Map
        ? Map<String, dynamic>.from(j['payload'] as Map)
        : <String, dynamic>{},
    lastMutationId: j['last_mutation_id'] as String?,
    updatedAt: (j['updated_at'] as num?)?.toInt() ?? 0,
    createdAt: (j['created_at'] as num?)?.toInt() ?? 0,
    conflict: j['payload'] is Map && (j['payload'] as Map)['conflict'] == true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'parent_id': parentId,
    'revision': revision,
    'lifecycle': lifecycleWire(lifecycle),
    'payload': payload,
    'last_mutation_id': lastMutationId,
    'updated_at': updatedAt,
    'created_at': createdAt,
  };
}

class Change {
  Change({
    required this.id,
    required this.type,
    this.parentId,
    required this.baseRevision,
    required this.clientMutationId,
    this.clientTime,
    this.lifecycle = Lifecycle.active,
    this.payload = const {},
  });

  final String id;
  final String type;
  final String? parentId;
  final int baseRevision;
  final String clientMutationId;
  final int? clientTime;
  final Lifecycle lifecycle;
  final Map<String, dynamic> payload;

  factory Change.fromJson(Map<String, dynamic> j) => Change(
    id: j['id'] as String,
    type: (j['type'] ?? '') as String,
    parentId: j['parent_id'] as String?,
    baseRevision: (j['base_revision'] as num?)?.toInt() ?? 0,
    clientMutationId: j['client_mutation_id'] as String,
    clientTime: (j['client_time'] as num?)?.toInt(),
    lifecycle: lifecycleFrom(j['lifecycle'] as String?),
    payload: j['payload'] is Map
        ? Map<String, dynamic>.from(j['payload'] as Map)
        : <String, dynamic>{},
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'parent_id': parentId,
    'base_revision': baseRevision,
    'client_mutation_id': clientMutationId,
    if (clientTime != null) 'client_time': clientTime,
    'lifecycle': lifecycleWire(lifecycle),
    'payload': payload,
  };

  Change copyWith({
    String? parentId,
    bool clearParent = false,
    int? baseRevision,
    int? clientTime,
    Lifecycle? lifecycle,
    Map<String, dynamic>? payload,
  }) {
    return Change(
      id: id,
      type: type,
      parentId: clearParent ? null : (parentId ?? this.parentId),
      baseRevision: baseRevision ?? this.baseRevision,
      clientMutationId: clientMutationId,
      clientTime: clientTime ?? this.clientTime,
      lifecycle: lifecycle ?? this.lifecycle,
      payload: payload ?? this.payload,
    );
  }
}

class AuthTokens {
  AuthTokens({
    required this.userId,
    required this.username,
    required this.accessToken,
    required this.accessExpiresIn,
    required this.refreshToken,
    required this.refreshExpiresIn,
    this.mustChangePassword = false,
    this.recoveryCode,
  });

  final String userId;
  final String username;
  final String accessToken;
  final int accessExpiresIn;
  final String refreshToken;
  final int refreshExpiresIn;
  final bool mustChangePassword;
  final String? recoveryCode;

  factory AuthTokens.fromJson(Map<String, dynamic> j) => AuthTokens(
    userId: j['user_id'] as String,
    username: j['username'] as String,
    accessToken: j['access_token'] as String,
    accessExpiresIn: (j['access_expires_in'] as num?)?.toInt() ?? 900,
    refreshToken: j['refresh_token'] as String,
    refreshExpiresIn: (j['refresh_expires_in'] as num?)?.toInt() ?? 0,
    mustChangePassword: j['must_change_password'] == true,
    recoveryCode: j['recovery_code'] as String?,
  );
}

/// Build a first-class conflict copy from a rejected change and the server item.
/// The original id stays at the server version; this is a new item to push.
Change conflictCopy(
  Change rejected,
  Item server, {
  required String newId,
  required String mutationId,
}) {
  final payload = Map<String, dynamic>.from(rejected.payload);
  payload['conflict'] = true;
  payload['conflict_of'] = server.id;
  payload['conflict_revision'] = server.revision;
  for (final key in ['title', 'text']) {
    final value = payload[key];
    if (value is String && value.isNotEmpty && !value.contains('冲突副本')) {
      payload[key] = '$value（冲突副本）';
    }
  }
  return Change(
    id: newId,
    type: rejected.type,
    parentId: rejected.parentId,
    baseRevision: 0,
    clientMutationId: mutationId,
    clientTime: DateTime.now().millisecondsSinceEpoch,
    lifecycle: rejected.lifecycle,
    payload: payload,
  );
}
