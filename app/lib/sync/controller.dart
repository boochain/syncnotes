import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import '../calendar/model.dart';
import '../tasks/model.dart';
import 'inbox.dart';
import 'local_store.dart';
import 'models.dart';
import 'session.dart';
import 'transport.dart';
import 'url.dart';

enum SyncStatus { signedOut, connecting, online, offline, syncing }

/// Session, transport, offline queue and first-class conflict copies.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.prefs,
    http.Client? httpClient,
    this.deviceName = 'Flutter',
    this.pollInterval = const Duration(seconds: 20),
  })  : _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null,
        store = SessionStore(prefs);

  final SharedPreferences prefs;
  final SessionStore store;
  final http.Client _http;
  final bool _ownsHttp;
  final String deviceName;
  /// Background HTTP poll. Set to [Duration.zero] in tests so pumpAndSettle can finish.
  final Duration pollInterval;
  final _uuid = const Uuid();

  Session? session;
  Transport? transport;
  SyncApi? api;
  LocalStore? local;
  final Map<String, Item> items = {};
  final List<Change> outbox = [];
  SyncStatus status = SyncStatus.signedOut;
  String? statusDetail;
  String? lastError;
  PinMismatch? pinChallenge;
  bool ready = false;
  String? pendingRecoveryCode;

  WebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  Timer? _poll;
  bool _flushing = false;
  bool _flushAgain = false;
  bool _closed = false;

  bool get signedIn => session != null && session!.refreshToken.isNotEmpty;

  String get deviceId => store.deviceId();

  List<Item> visible({String? type, InboxKind? kind}) {
    var list = items.values
        .where((i) => i.lifecycle == Lifecycle.active)
        .toList();
    if (type != null) {
      list = list.where((i) => i.type == type).toList();
    } else if (kind != null) {
      list = list.where((i) => kind.matches(i.type)).toList();
    }
    list.sort((a, b) {
      final at = a.updatedAt != 0 ? a.updatedAt : a.createdAt;
      final bt = b.updatedAt != 0 ? b.updatedAt : b.createdAt;
      return bt.compareTo(at);
    });
    return list;
  }

  Future<void> restore({bool acceptNewPin = false}) async {
    final loaded = store.load();
    ready = true;
    if (loaded == null) {
      status = SyncStatus.signedOut;
      notifyListeners();
      return;
    }
    session = loaded;
    _bindLocal();
    notifyListeners();
    try {
      pinChallenge = null;
      await _connect(acceptNewPin: acceptNewPin);
      if (!session!.accessValid) {
        await refreshTokens();
      }
      await syncNow();
      _listenWs();
    } on PinMismatch catch (e) {
      pinChallenge = e;
      lastError = e.toString();
      status = SyncStatus.offline;
      statusDetail = '服务器公钥已变更，请在设置中确认后再同步';
      notifyListeners();
    } catch (e) {
      lastError = e.toString();
      status = SyncStatus.offline;
      statusDetail = '离线，将使用本地队列';
      notifyListeners();
    }
  }

  Future<void> acceptNewPin() {
    pinChallenge = null;
    return restore(acceptNewPin: true);
  }

  Future<String> register({
    required String server,
    required String username,
    required String password,
    bool acceptNewPin = false,
  }) async {
    await _prepare(server, acceptNewPin: acceptNewPin);
    final tokens = await api!.register(
      username: username,
      password: password,
      deviceId: deviceId,
      deviceName: deviceName,
    );
    await _signedIn(server, tokens);
    return tokens.recoveryCode ?? '';
  }

  Future<void> login({
    required String server,
    required String username,
    required String password,
    bool acceptNewPin = false,
  }) async {
    await _prepare(server, acceptNewPin: acceptNewPin);
    final tokens = await api!.login(
      username: username,
      password: password,
      deviceId: deviceId,
      deviceName: deviceName,
    );
    await _signedIn(server, tokens);
  }

  Future<void> recover({
    required String server,
    required String username,
    required String recoveryCode,
    required String newPassword,
    bool acceptNewPin = false,
  }) async {
    await _prepare(server, acceptNewPin: acceptNewPin);
    final tokens = await api!.recover(
      username: username,
      recoveryCode: recoveryCode,
      newPassword: newPassword,
      deviceId: deviceId,
      deviceName: deviceName,
    );
    await _signedIn(server, tokens);
  }

  Future<void> refreshTokens() async {
    final s = session;
    if (s == null || api == null) {
      throw StateError('未登录');
    }
    final tokens = await api!.refresh(
      refreshToken: s.refreshToken,
      deviceId: s.deviceId,
    );
    s.applyTokens(tokens);
    await store.save(s);
    notifyListeners();
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _ensureAccess();
    final tokens = await api!.changePassword(
      access: session!.accessToken,
      currentPassword: currentPassword,
      newPassword: newPassword,
      deviceId: session!.deviceId,
    );
    session!.applyTokens(tokens);
    session!.mustChangePassword = false;
    await store.save(session!);
    notifyListeners();
  }

  Future<String> newRecoveryCode(String password) async {
    await _ensureAccess();
    return api!.newRecoveryCode(access: session!.accessToken, password: password);
  }

  Future<void> logout() async {
    final s = session;
    try {
      if (s != null && api != null) {
        await api!.logout(access: s.accessToken, refreshToken: s.refreshToken);
      }
    } catch (_) {
      // Best-effort; local sign-out always proceeds.
    }
    await _tearDown(clearLocal: false);
  }

  /// Enqueue a new record and try to flush.
  Future<Item> enqueueRecord({
    String? text,
    String type = 'message',
    String? parentId,
    String? id,
    Map<String, dynamic>? payload,
    bool flush = true,
  }) async {
    if (session == null) throw StateError('未登录');
    final body = <String, dynamic>{...?payload};
    if (text != null) body['text'] = text;
    final change = Change(
      id: id ?? _uuid.v4(),
      type: type,
      parentId: parentId,
      baseRevision: 0,
      clientMutationId: _uuid.v4(),
      clientTime: DateTime.now().millisecondsSinceEpoch,
      payload: body,
    );
    final item = Item(
      id: change.id,
      type: change.type,
      parentId: change.parentId,
      revision: 0,
      payload: change.payload,
      lastMutationId: change.clientMutationId,
      updatedAt: change.clientTime ?? 0,
      createdAt: change.clientTime ?? 0,
      pending: true,
    );
    items[item.id] = item;
    outbox.add(change);
    await _persist();
    notifyListeners();
    if (flush) unawaited(syncNow());
    return item;
  }

  /// Update an existing item; [baseRevision] is the local revision.
  Future<Item> enqueueUpdate(
    String id, {
    Map<String, dynamic>? payload,
    bool mergePayload = true,
    String? parentId,
    bool clearParent = false,
    Lifecycle? lifecycle,
    bool flush = true,
  }) async {
    final existing = items[id];
    if (existing == null) throw StateError('找不到记录 $id');
    final nextPayload = payload == null
        ? existing.payload
        : mergePayload
            ? <String, dynamic>{...existing.payload, ...payload}
            : payload;
    final nextParent = clearParent ? null : (parentId ?? existing.parentId);
    final nextLife = lifecycle ?? existing.lifecycle;
    final change = Change(
      id: id,
      type: existing.type,
      parentId: nextParent,
      baseRevision: existing.revision,
      clientMutationId: _uuid.v4(),
      clientTime: DateTime.now().millisecondsSinceEpoch,
      lifecycle: nextLife,
      payload: nextPayload,
    );
    items[id] = existing.copyWith(
      parentId: nextParent,
      clearParent: clearParent,
      lifecycle: nextLife,
      payload: nextPayload,
      pending: true,
      lastMutationId: change.clientMutationId,
      updatedAt: change.clientTime,
    );
    outbox.add(change);
    await _persist();
    notifyListeners();
    if (flush) unawaited(syncNow());
    return items[id]!;
  }

  Future<Item> createNote({
    String title = '',
    String body = '',
    String type = 'page',
    String? parentId,
    ItemPriority priority = ItemPriority.standard,
  }) {
    return enqueueRecord(
      type: type,
      parentId: parentId,
      payload: {
        'title': title,
        'body': body,
        'text': title.isNotEmpty ? title : body,
        'priority': priorityWire(priority),
        'done': false,
        'unread': false,
      },
    );
  }

  Future<Item> createTask({
    String title = '',
    String? parentId,
    String? sourceBlockId,
    Map<String, dynamic>? payload,
  }) {
    final record = TaskRecord(
      id: 'pending',
      parentId: parentId,
      title: title,
      sourceBlockId: sourceBlockId,
    );
    final body = {
      ...record.toPayload(),
      ...?payload,
      'title': title,
      'text': title,
    };
    return enqueueRecord(type: 'task', parentId: parentId, payload: body);
  }

  Future<Item> createCalendar({
    required String title,
    required CalendarRole role,
    Map<String, dynamic>? payload,
  }) {
    final entry = CalendarEntry(id: 'pending', title: title, role: role);
    final body = {
      ...entry.toPayload(),
      ...?payload,
      'title': title,
      'text': title,
      'role': calendarRoleWire(role),
    };
    return enqueueRecord(type: calendarItemType, payload: body);
  }

  Future<Item> createFolder({required String name, String? parentId}) {
    return enqueueRecord(
      type: 'folder',
      parentId: parentId,
      payload: {
        'title': name,
        'name': name,
        'priority': 'default',
        'done': false,
      },
    );
  }

  Future<Item> createFile({
    required String name,
    int? size,
    String? mime,
    String? parentId,
  }) {
    return enqueueRecord(
      type: 'file',
      parentId: parentId,
      payload: {
        'title': name,
        'filename': name,
        'name': name,
        'size': ?size,
        'mime': ?mime,
        'priority': 'default',
        'done': false,
        'local_only_bytes': true,
      },
    );
  }

  Future<void> moveTo(String id, String? folderId) async {
    if (wouldCycle(id: id, newParent: folderId, all: items)) {
      throw StateError('不能把文件夹移进自己的子文件夹');
    }
    await enqueueUpdate(
      id,
      parentId: folderId,
      clearParent: folderId == null || folderId.isEmpty,
    );
  }

  Future<void> trashItem(String id) async {
    final ids = [id, ...descendantIds(id, items)];
    for (var i = 0; i < ids.length; i++) {
      await enqueueUpdate(ids[i], lifecycle: Lifecycle.trashed, flush: i == ids.length - 1);
    }
  }

  List<Item> inboxItems({
    InboxKind kind = InboxKind.all,
    String? folderId,
    String query = '',
  }) {
    return selectInboxItems(
      items: items,
      kindMatches: kind.matches,
      folderId: folderId,
      query: query,
    );
  }

  List<Item> folders({String? excludeId}) {
    return items.values
        .where((i) => i.isFolder && i.lifecycle == Lifecycle.active && i.id != excludeId)
        .where((i) => excludeId == null || !wouldCycle(id: excludeId, newParent: i.id, all: items))
        .toList()
      ..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
  }

  Future<void> syncNow() async {
    if (session == null || api == null) return;
    if (_flushing) {
      _flushAgain = true;
      return;
    }
    _flushing = true;
    status = SyncStatus.syncing;
    notifyListeners();
    try {
      await _ensureAccess();
      if (outbox.isNotEmpty) {
        final result = await _authed((access) => api!.push(access: access, changes: List.of(outbox)));
        _applyPushResult(result);
        await _persist();
      }
      final pulled = await _authed(
        (access) => api!.pull(access: access, cursor: session!.cursor),
      );
      for (final item in pulled.items) {
        _upsert(item);
      }
      if (pulled.cursor.isNotEmpty) {
        session!.cursor = pulled.cursor;
      }
      await store.save(session!);
      await _persist();
      status = SyncStatus.online;
      statusDetail = '已同步';
      lastError = null;
    } catch (e) {
      lastError = e.toString();
      status = SyncStatus.offline;
      statusDetail = '离线：已保留本地队列（${outbox.length}）';
    } finally {
      _flushing = false;
      notifyListeners();
      if (_flushAgain && !_closed) {
        _flushAgain = false;
        unawaited(syncNow());
      }
    }
  }

  /// Test helper: apply a conflict as the server would report it.
  Change takeConflict(Change rejected, Item server) {
    items[server.id] = server;
    outbox.removeWhere((c) => c.clientMutationId == rejected.clientMutationId);
    final copy = conflictCopy(
      rejected,
      server,
      newId: _uuid.v4(),
      mutationId: _uuid.v4(),
    );
    items[copy.id] = Item(
      id: copy.id,
      type: copy.type,
      parentId: copy.parentId,
      revision: 0,
      payload: copy.payload,
      lastMutationId: copy.clientMutationId,
      updatedAt: copy.clientTime ?? 0,
      createdAt: copy.clientTime ?? 0,
      pending: true,
      conflict: true,
    );
    outbox.add(copy);
    return copy;
  }

  Future<void> disposeController() async {
    _closed = true;
    _poll?.cancel();
    await _wsSub?.cancel();
    await _ws?.sink.close();
    transport?.close();
    if (_ownsHttp) _http.close();
  }

  @override
  void dispose() {
    unawaited(disposeController());
    super.dispose();
  }

  Future<void> _prepare(String server, {required bool acceptNewPin}) async {
    final base = normalizeServer(server);
    if (base.isEmpty) throw ArgumentError('请填写服务器地址');
    transport?.close();
    final pin = session?.serverUrl == base ? session?.transportPin : store.load()?.transportPin;
    // Prefer a pin previously saved for this exact server, even if logged out.
    final savedPin = prefs.getString('syncnotes9.pin.$base') ?? pin;
    transport = Transport(
      baseUrl: base,
      httpClient: _http,
      pinnedPin: savedPin,
    );
    api = SyncApi(transport!);
    status = SyncStatus.connecting;
    notifyListeners();
    await transport!.open(acceptNewPin: acceptNewPin);
    if (transport!.pinnedPin != null) {
      await prefs.setString('syncnotes9.pin.$base', transport!.pinnedPin!);
    }
  }

  Future<void> _signedIn(String server, AuthTokens tokens) async {
    session = Session.fromTokens(
      serverUrl: normalizeServer(server),
      tokens: tokens,
      deviceId: deviceId,
      deviceName: deviceName,
      transportPin: transport?.pinnedPin,
    );
    pendingRecoveryCode = tokens.recoveryCode;
    _bindLocal();
    await store.save(session!);
    status = SyncStatus.online;
    ready = true;
    notifyListeners();
    await syncNow();
    _listenWs();
  }

  Future<void> _connect({required bool acceptNewPin}) async {
    final s = session!;
    status = SyncStatus.connecting;
    notifyListeners();
    transport = Transport(
      baseUrl: s.serverUrl,
      httpClient: _http,
      pinnedPin: s.transportPin ?? prefs.getString('syncnotes9.pin.${s.serverUrl}'),
    );
    api = SyncApi(transport!);
    await transport!.open(acceptNewPin: acceptNewPin);
    s.transportPin = transport!.pinnedPin;
    await store.save(s);
    if (s.transportPin != null) {
      await prefs.setString('syncnotes9.pin.${s.serverUrl}', s.transportPin!);
    }
  }

  void _bindLocal() {
    final s = session!;
    local = LocalStore(
      prefs,
      namespace: LocalStore.namespaceFor(serverUrl: s.serverUrl, userId: s.userId),
    );
    items
      ..clear()
      ..addAll(local!.loadItems());
    outbox
      ..clear()
      ..addAll(local!.loadOutbox());
    final cursor = local!.loadCursor();
    if (cursor != null && (s.cursor == null || s.cursor!.isEmpty)) {
      s.cursor = cursor;
    }
  }

  Future<void> _tearDown({required bool clearLocal}) async {
    _poll?.cancel();
    _poll = null;
    await _wsSub?.cancel();
    _wsSub = null;
    try {
      await _ws?.sink.close();
    } catch (_) {}
    _ws = null;
    if (clearLocal) await local?.clear();
    await store.clear();
    session = null;
    items.clear();
    outbox.clear();
    status = SyncStatus.signedOut;
    statusDetail = null;
    lastError = null;
    notifyListeners();
  }

  Future<void> _persist() async {
    final s = session;
    if (s == null || local == null) return;
    await local!.save(items: items, outbox: outbox, cursor: s.cursor);
  }

  Future<void> _ensureAccess() async {
    if (session == null) throw StateError('未登录');
    if (!session!.accessValid) {
      await refreshTokens();
    }
  }

  Future<T> _authed<T>(Future<T> Function(String access) fn) async {
    await _ensureAccess();
    try {
      return await fn(session!.accessToken);
    } on ApiError catch (e) {
      if (e.status == 401) {
        await refreshTokens();
        return fn(session!.accessToken);
      }
      rethrow;
    }
  }

  void _applyPushResult(List<Map<String, dynamic>> messages) {
    for (final msg in messages) {
      switch (msg['type']) {
        case 'apply':
          if (msg['item'] is Map) {
            _upsert(Item.fromJson(Map<String, dynamic>.from(msg['item'] as Map)));
          }
        case 'conflict':
          final serverRaw = msg['server'];
          final changeRaw = msg['rejected'] ?? msg['change'];
          if (serverRaw is Map && changeRaw is Map) {
            takeConflict(
              Change.fromJson(Map<String, dynamic>.from(changeRaw)),
              Item.fromJson(Map<String, dynamic>.from(serverRaw)),
            );
          }
      }
    }
  }

  void _upsert(Item item) {
    final existing = items[item.id];
    if (existing != null && existing.revision > item.revision) return;
    items[item.id] = item.copyWith(pending: false);
    outbox.removeWhere((c) => c.clientMutationId == item.lastMutationId || (c.id == item.id && c.baseRevision < item.revision));
    final cur = session?.cursor;
    final next = 'r:${item.revision}';
    if (session != null && (cur == null || _rev(cur) < item.revision)) {
      session!.cursor = next;
    }
  }

  int _rev(String cursor) {
    if (cursor.startsWith('r:')) {
      return int.tryParse(cursor.substring(2)) ?? 0;
    }
    return int.tryParse(cursor) ?? 0;
  }

  void _listenWs() {
    final s = session;
    final t = transport;
    if (s == null || t == null || t.sessionId == null || _closed) return;
    _poll?.cancel();
    if (pollInterval > Duration.zero) {
      _poll = Timer.periodic(pollInterval, (_) {
        if (!_flushing && !_closed) unawaited(syncNow());
      });
    }
    unawaited(_openWs());
  }

  Future<void> _openWs() async {
    final s = session;
    final t = transport;
    if (s == null || t == null || t.sessionId == null || _closed) return;
    try {
      await _ensureAccess();
      final hello = jsonEncode({
        'type': 'hello',
        'access_token': s.accessToken,
        'device_id': s.deviceId,
      });
      final (nonce, box) = await t.sealBytes(utf8.encode(hello));
      final ch = WebSocketChannel.connect(Uri.parse(syncWsUrl(s.serverUrl)));
      _ws = ch;
      ch.sink.add(jsonEncode({
        'session_id': t.sessionId,
        'nonce': base64Encode(nonce),
        'ciphertext': base64Encode(box),
      }));
      await _wsSub?.cancel();
      _wsSub = ch.stream.listen(
        (raw) => unawaited(_onWsFrame(raw)),
        onError: (Object e) {
          lastError = e.toString();
          status = SyncStatus.offline;
          notifyListeners();
        },
        onDone: () {
          if (!_closed && signedIn) {
            status = SyncStatus.offline;
            notifyListeners();
          }
        },
      );
    } catch (e) {
      // HTTP poll remains the fallback.
      lastError = e.toString();
    }
  }

  Future<void> _onWsFrame(dynamic raw) async {
    final t = transport;
    if (t == null) return;
    try {
      final text = raw is String ? raw : (raw is List<int> ? utf8.decode(raw) : raw.toString());
      final j = jsonDecode(text);
      if (j is! Map) return;
      final map = Map<String, dynamic>.from(j);
      final opened = await t.openBytes(
        base64Decode(map['nonce'] as String),
        base64Decode(map['ciphertext'] as String),
      );
      final msg = jsonDecode(utf8.decode(opened));
      if (msg is! Map) return;
      switch (msg['type']) {
        case 'hello_ok':
          status = SyncStatus.online;
          notifyListeners();
          if (session?.cursor != null) {
            final (n, b) = await t.sealBytes(utf8.encode(jsonEncode({
              'type': 'pull',
              'cursor': session!.cursor,
            })));
            _ws?.sink.add(jsonEncode({
              'session_id': t.sessionId,
              'nonce': base64Encode(n),
              'ciphertext': base64Encode(b),
            }));
          }
        case 'apply':
          if (msg['item'] is Map) {
            _upsert(Item.fromJson(Map<String, dynamic>.from(msg['item'] as Map)));
            await _persist();
            notifyListeners();
          }
        case 'conflict':
          final serverRaw = msg['server'];
          final changeRaw = msg['rejected'] ?? msg['change'];
          if (serverRaw is Map && changeRaw is Map) {
            takeConflict(
              Change.fromJson(Map<String, dynamic>.from(changeRaw)),
              Item.fromJson(Map<String, dynamic>.from(serverRaw)),
            );
            await _persist();
            notifyListeners();
            unawaited(syncNow());
          }
        case 'pull_complete':
          final cursor = msg['cursor'] as String?;
          if (cursor != null && session != null) {
            session!.cursor = cursor;
            await _persist();
          }
      }
    } catch (_) {
      // Ignore a single bad frame; the next poll will catch up.
    }
  }
}

enum InboxKind { all, messages, notes, files }

extension InboxKindMatch on InboxKind {
  bool matches(String type) => switch (this) {
        InboxKind.all => !isCalendarType(type),
        InboxKind.messages => type == 'message',
        InboxKind.notes => isNoteType(type),
        InboxKind.files => isFileType(type),
      };
}
