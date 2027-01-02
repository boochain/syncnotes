import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../l10n/strings.dart';
import '../platform/file_pick.dart';
import '../platform/open_path.dart';
import '../platform/save_file.dart';
import '../platform/support.dart';

import '../editor/block_tree.dart';
import 'api.dart';
import 'backup.dart';
import 'backup_io.dart';
import 'blobs.dart';
import 'open_blob_store.dart';
import 'transfers.dart';
import 'settings_prefs.dart';
import '../calendar/model.dart';
import '../tasks/model.dart';
import 'inbox.dart';
import 'local_store.dart';
import 'models.dart';
import 'session.dart';
import 'transport.dart';
import 'url.dart';

enum SyncStatus { signedOut, connecting, online, offline, syncing }

class SyncNowResult {
  const SyncNowResult({
    required this.ok,
    required this.uploaded,
    required this.message,
  });
  final bool ok;
  final int uploaded;
  final String message;
}

const Object _sameParent = Object();

/// Session, transport, offline queue and first-class conflict copies.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.prefs,
    http.Client? httpClient,
    this.deviceName = 'Flutter',
    this.pollInterval = const Duration(seconds: 20),
    BackupIo? backupIo,
    BlobStore? files,
    this.liveUpdates = true,
    bool? autoReconnect,
    List<Duration>? reconnectBackoff,
    this.wsPingInterval = const Duration(seconds: 25),
  }) : _http = httpClient ?? http.Client(),
       _ownsHttp = httpClient == null,
       _autoReconnect = autoReconnect ?? (pollInterval > Duration.zero),
       _reconnectBackoff =
           reconnectBackoff ??
           const [
             Duration(seconds: 1),
             Duration(seconds: 2),
             Duration(seconds: 4),
             Duration(seconds: 8),
             Duration(seconds: 15),
             Duration(seconds: 20),
             Duration(seconds: 30),
           ],
       store = SessionStore(prefs),
       backupIo = backupIo ?? const FileBackupIo() {
    _files = files;
  }

  final SharedPreferences prefs;
  final SessionStore store;
  final BackupIo backupIo;
  late final AppSettings appSettings = AppSettings(prefs);
  int trashRetentionDays = 30;
  final http.Client _http;
  final bool _ownsHttp;
  final String deviceName;

  /// Background HTTP poll. Set to [Duration.zero] in tests so pumpAndSettle can finish.
  final Duration pollInterval;

  /// Open the `/v1/sync` WebSocket. Tests turn it off to observe pull-only
  /// behavior deterministically.
  final bool liveUpdates;
  final bool _autoReconnect;
  final List<Duration> _reconnectBackoff;
  final Duration wsPingInterval;
  final _uuid = const Uuid();
  final TransferQueue transfers = TransferQueue(maxUploadSlots: 2, maxDownloadSlots: 3);
  BlobStore? _files;
  DateTime? _transferPaint;
  final Map<String, int> _verifiedBlobSizes = {};
  final Map<String, Completer<bool>> _downloadWaiters = {};
  final Map<String, String> _downloadOwners = {};
  final Map<String, Future<void>> _activeDownloadFutures = {};
  final Map<String, String> _lastDownloadErrors = {};
  final Set<String> _cancelledDownloads = {};

  /// Synchronous check whether [blobId] already has a verified complete copy in
  /// the local blob store (never triggers network I/O).
  bool isBlobCached(String blobId, {int? expectedSize}) {
    if (blobId.isEmpty) return false;
    final store = _files;
    if (store == null) return false;
    final target = expectedSize ?? _verifiedBlobSizes[blobId];
    if (target == null) return false;
    return store.hasComplete(blobId, target);
  }

  String _downloadFailureMessage(String blobId) {
    if (_cancelledDownloads.remove(blobId)) {
      return tr('已取消下载', 'Download cancelled');
    }
    final err = _lastDownloadErrors[blobId];
    if (err != null && err.isNotEmpty) return err;
    return status == SyncStatus.offline
        ? tr('当前处于离线状态且本机未缓存此文件，请联网后重试', 'Offline and file is not cached locally')
        : tr('下载失败，请在传输页重试', 'Download failed; retry in Transfers');
  }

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
  bool authExpired = false;
  int reconnectAttempt = 0;
  Duration? nextReconnectDelay;
  bool ready = false;
  String? pendingRecoveryCode;

  WebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  Timer? _poll;
  Timer? _wsPingTimer;
  Timer? _reconnectTimer;
  Timer? _wsReconnectTimer;
  int _wsGen = 0;
  int _wsReconnectAttempt = 0;
  bool _wsReady = false;
  bool _wsConnecting = false;
  bool _awaitingPong = false;
  bool _flushing = false;
  bool _flushAgain = false;
  bool _closed = false;
  bool _hasConnectedOnce = false;
  Future<void>? _refreshing;
  Future<SyncNowResult>? _reconnecting;
  Future<SyncNowResult>? _syncInFlight;

  bool get isWsConnected => _wsReady;

  /// Mutation ids copied into the push that is currently on the wire.
  /// A follow-up edit must not rewrite those rows; it queues a new change
  /// that is rebased onto the ack.
  final Set<String> _inFlight = {};

  bool get signedIn => session != null && session!.refreshToken.isNotEmpty;

  String get deviceId => store.deviceId();

  static const userProfileItemId = 'user_profile';
  String? _cachedAvatarB64;
  Uint8List? _cachedAvatarBytes;

  /// Current account's custom avatar PNG bytes (from synced `user_profile` item
  /// or local [AppSettings] cache for instant boot display).
  Uint8List? get userAvatarBytes {
    final profile = items[userProfileItemId];
    String? b64;
    if (profile != null && profile.lifecycle == Lifecycle.active) {
      final raw = profile.payload['avatar_b64'];
      if (raw is String && raw.isNotEmpty) b64 = raw;
    }
    final uid = session?.userId;
    if (b64 == null && uid != null && uid.isNotEmpty) {
      b64 = appSettings.avatarDataFor(uid);
    }
    if (b64 == null || b64.isEmpty) {
      _cachedAvatarB64 = null;
      _cachedAvatarBytes = null;
      return null;
    }
    if (b64 == _cachedAvatarB64 && _cachedAvatarBytes != null) {
      return _cachedAvatarBytes;
    }
    try {
      _cachedAvatarBytes = base64Decode(b64);
      _cachedAvatarB64 = b64;
      return _cachedAvatarBytes;
    } catch (_) {
      return null;
    }
  }

  /// Current account's avatar background color hex (e.g. `'0A84FF'`).
  String? get userAvatarColor {
    final profile = items[userProfileItemId];
    if (profile != null && profile.lifecycle == Lifecycle.active) {
      final c = profile.payload['avatar_color'];
      if (c is String && c.isNotEmpty) return c;
    }
    final uid = session?.userId;
    if (uid != null && uid.isNotEmpty) {
      return appSettings.avatarColorFor(uid);
    }
    return null;
  }

  /// Persist and sync the user's custom avatar photo / color preset across devices.
  Future<void> setUserAvatar({String? pngBase64, String? colorHex}) async {
    final uid = session?.userId;
    if (uid != null && uid.isNotEmpty) {
      await appSettings.setAvatarDataFor(uid, pngBase64);
      await appSettings.setAvatarColorFor(uid, colorHex);
    }
    _cachedAvatarB64 = null;
    _cachedAvatarBytes = null;
    final payload = <String, dynamic>{
      'avatar_b64': pngBase64 ?? '',
      'avatar_color': colorHex ?? '',
      'updated_by': deviceId,
    };
    if (items.containsKey(userProfileItemId)) {
      await enqueueUpdate(
        userProfileItemId,
        lifecycle: Lifecycle.active,
        payload: payload,
      );
    } else {
      final now = DateTime.now().millisecondsSinceEpoch;
      final change = Change(
        id: userProfileItemId,
        type: 'profile',
        baseRevision: 0,
        clientMutationId: _uuid.v4(),
        clientTime: now,
        lifecycle: Lifecycle.active,
        payload: payload,
      );
      items[userProfileItemId] = Item(
        id: userProfileItemId,
        type: 'profile',
        revision: 0,
        lifecycle: Lifecycle.active,
        payload: payload,
        updatedAt: now,
        createdAt: now,
        pending: true,
      );
      outbox.add(change);
      await _persist();
      notifyListeners();
      unawaited(syncNow());
    }
  }

  List<Item> visible({String? type, InboxKind? kind}) {
    var list = items.values
        .where((i) => i.lifecycle == Lifecycle.active && (type == 'profile' || i.type != 'profile'))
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

  /// Loads the persisted session and local items immediately without waiting on
  /// network I/O so the UI can paint Frame 1 right away (prevents startup hang
  /// on slow or unreachable networks, especially on Windows).
  bool restoreLocal() {
    final loaded = store.load();
    ready = true;
    if (loaded == null) {
      status = SyncStatus.signedOut;
      notifyListeners();
      return false;
    }
    session = loaded;
    _bindLocal();
    status = SyncStatus.connecting;
    notifyListeners();
    return true;
  }

  /// Connects transport, refreshes tokens if needed, and starts live sync for
  /// a session already loaded by [restoreLocal].
  Future<void> connectOnline({bool acceptNewPin = false}) async {
    if (session == null || _closed) return;
    await _resumeUploads();
    if (_closed) return;
    _ensurePollTimer();
    notifyListeners();
    await reconnect(manual: false, acceptNewPin: acceptNewPin);
  }

  /// Actively re-establishes transport, auth tokens, HTTP sync, live WebSocket,
  /// and pending file transfers. Safe to call repeatedly from a manual
  /// "Reconnect" button, automatic backoff timer, or app foreground resume.
  Future<SyncNowResult> reconnect({
    bool manual = true,
    bool acceptNewPin = false,
  }) {
    final active = _reconnecting;
    if (active != null && !acceptNewPin) return active;
    late final Future<SyncNowResult> task;
    task = _reconnectImpl(
      manual: manual,
      acceptNewPin: acceptNewPin,
      onDone: () {
        if (identical(_reconnecting, task)) _reconnecting = null;
      },
    );
    _reconnecting = task;
    return task;
  }

  Future<SyncNowResult> _reconnectImpl({
    required bool manual,
    required bool acceptNewPin,
    required VoidCallback onDone,
  }) async {
    try {
      if (session == null || _closed) {
        return const SyncNowResult(ok: false, uploaded: 0, message: '未登录');
      }
      _hasConnectedOnce = true;
      _cancelReconnectTimer();
      _cancelWsReconnectTimer();
      if (manual || acceptNewPin) {
        reconnectAttempt = 0;
        _wsReconnectAttempt = 0;
        authExpired = false;
        if (acceptNewPin) pinChallenge = null;
        status = SyncStatus.connecting;
        statusDetail = '正在重新连接…';
        notifyListeners();
      }
      _ensurePollTimer();
      try {
        await _closeWs();
        if (_closed || session == null) {
          return const SyncNowResult(ok: false, uploaded: 0, message: '未登录');
        }
        if (transport == null ||
            api == null ||
            transport!.sessionId == null ||
            manual ||
            acceptNewPin) {
          await _connect(acceptNewPin: acceptNewPin);
        }
        if (_closed || session == null) {
          return const SyncNowResult(ok: false, uploaded: 0, message: '未登录');
        }
        if (!session!.accessValid) {
          await refreshTokens();
        }
        if (_closed || session == null) {
          return const SyncNowResult(ok: false, uploaded: 0, message: '未登录');
        }
        final activeSync = _syncInFlight;
        if (activeSync != null) {
          try {
            await activeSync;
          } catch (_) {}
        }
        if (_closed || session == null) {
          return const SyncNowResult(ok: false, uploaded: 0, message: '未登录');
        }
        final res = await syncNow();
        if (_closed || session == null) return res;
        if (res.ok || status == SyncStatus.online) {
          reconnectAttempt = 0;
          nextReconnectDelay = null;
          authExpired = false;
          _ensurePollTimer();
          if (liveUpdates && !_wsReady && !_wsConnecting) {
            unawaited(_openWs());
          }
          transfers.retryAllFailed();
          _kickTransfers();
        }
        return res;
      } on PinMismatch catch (e) {
        if (_closed) {
          return SyncNowResult(ok: false, uploaded: 0, message: e.toString());
        }
        pinChallenge = e;
        lastError = e.toString();
        status = SyncStatus.offline;
        statusDetail = '服务器公钥已变更，请在设置中确认后再同步';
        _cancelReconnectTimer();
        notifyListeners();
        return SyncNowResult(ok: false, uploaded: 0, message: statusDetail!);
      } on ApiError catch (e) {
        if (_closed) {
          return SyncNowResult(ok: false, uploaded: 0, message: e.toString());
        }
        lastError = e.toString();
        status = SyncStatus.offline;
        if (e.status == 401 && authExpired) {
          statusDetail = '登录已过期，请重新登录';
          _cancelReconnectTimer();
        } else {
          _scheduleReconnect();
          statusDetail = _offlineDetail();
        }
        notifyListeners();
        return SyncNowResult(ok: false, uploaded: 0, message: statusDetail!);
      } catch (e) {
        if (_closed) {
          return SyncNowResult(ok: false, uploaded: 0, message: e.toString());
        }
        lastError = e.toString();
        status = SyncStatus.offline;
        _scheduleReconnect();
        statusDetail = _offlineDetail();
        notifyListeners();
        return SyncNowResult(ok: false, uploaded: 0, message: statusDetail!);
      }
    } finally {
      onDone();
    }
  }

  /// Called when the app returns to foreground or restores from system tray.
  /// Immediately probes or re-establishes the server connection without waiting
  /// for the next backoff tick or periodic poll.
  void onAppResumed() {
    if (_closed || !signedIn || pinChallenge != null || authExpired) return;
    if (status == SyncStatus.offline ||
        !_wsReady ||
        transport == null ||
        transport!.sessionId == null) {
      unawaited(reconnect(manual: false));
      return;
    }
    unawaited(_sendWsPing());
    unawaited(syncNow());
  }

  Future<void> restore({bool acceptNewPin = false}) async {
    if (!restoreLocal()) return;
    await connectOnline(acceptNewPin: acceptNewPin);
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

  Future<void> refreshTokens() {
    final active = _refreshing;
    if (active != null) return active;
    late final Future<void> task;
    task = _refreshTokensImpl(onDone: () {
      if (identical(_refreshing, task)) _refreshing = null;
    });
    _refreshing = task;
    return task;
  }

  Future<void> _refreshTokensImpl({required VoidCallback onDone}) async {
    try {
      final s = session;
      if (s == null || api == null) {
        throw StateError('未登录');
      }
      // On Android, the foreground service isolate can rotate tokens in the
      // same SharedPreferences file. Reload before sending refresh so we adopt
      // any newer token instead of reusing an already-rotated one.
      Future<bool> adoptDiskTokensIfNewer(String previousRefresh) async {
        try {
          await prefs.reload();
        } catch (_) {}
        final disk = store.load();
        if (disk == null ||
            disk.userId != s.userId ||
            disk.serverUrl != s.serverUrl ||
            disk.refreshToken.isEmpty ||
            disk.refreshToken == previousRefresh) {
          return false;
        }
        s.accessToken = disk.accessToken;
        s.refreshToken = disk.refreshToken;
        s.accessExpiresAt = disk.accessExpiresAt;
        return true;
      }

      if (await adoptDiskTokensIfNewer(s.refreshToken) && s.accessValid) {
        authExpired = false;
        notifyListeners();
        return;
      }

      final attemptedRefresh = s.refreshToken;
      try {
        final tokens = await api!.refresh(
          refreshToken: attemptedRefresh,
          deviceId: s.deviceId,
        );
        s.applyTokens(tokens);
        authExpired = false;
        await store.save(s);
        notifyListeners();
      } on ApiError catch (e) {
        if (e.status == 401) {
          if (await adoptDiskTokensIfNewer(attemptedRefresh)) {
            if (s.accessValid) {
              authExpired = false;
              notifyListeners();
              return;
            }
            final retryTokens = await api!.refresh(
              refreshToken: s.refreshToken,
              deviceId: s.deviceId,
            );
            s.applyTokens(retryTokens);
            authExpired = false;
            await store.save(s);
            notifyListeners();
            return;
          }
          authExpired = true;
        }
        rethrow;
      }
    } finally {
      onDone();
    }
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
    return api!.newRecoveryCode(
      access: session!.accessToken,
      password: password,
    );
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
    final now = DateTime.now().millisecondsSinceEpoch;
    final queued = _indexOfQueued(id);
    late final Change change;
    if (queued >= 0) {
      // Not on the wire yet: fold into the pending change and keep its base.
      change = outbox[queued].copyWith(
        parentId: nextParent,
        clearParent: clearParent,
        lifecycle: nextLife,
        payload: nextPayload,
        clientTime: now,
      );
      outbox[queued] = change;
    } else {
      change = Change(
        id: id,
        type: existing.type,
        parentId: nextParent,
        baseRevision: existing.revision,
        clientMutationId: _uuid.v4(),
        clientTime: now,
        lifecycle: nextLife,
        payload: nextPayload,
      );
      outbox.add(change);
    }
    items[id] = existing.copyWith(
      parentId: nextParent,
      clearParent: clearParent,
      lifecycle: nextLife,
      payload: nextPayload,
      pending: true,
      lastMutationId: change.clientMutationId,
      updatedAt: change.clientTime,
    );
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

  /// Stage real file bytes locally and queue a resumable upload.
  ///
  /// The `file` item is created atomically only after upload completes so
  /// neither this device nor other devices ever see a half-baked "metadata-only"
  /// shell record.
  Future<TransferJob> ingestLocalFile({
    required String name,
    String? path,
    List<int>? bytes,
    Stream<List<int>>? stream,
    int? size,
    String? mime,
    String? parentId,
    bool moveSource = false,
  }) async {
    if (size != null && size > maxFileBytes) {
      throw StateError(tr('文件超过 4 GB 上限', 'File exceeds 4 GB limit'));
    }
    final store = await _fileStore();
    final blobId = _uuid.v4();
    int? staged;
    try {
      if (bytes != null) {
        staged = await store.stage(id: blobId, bytes: bytes);
      } else {
        if (path != null && path.isNotEmpty) {
          staged = await store.stage(id: blobId, path: path, moveSource: moveSource);
        }
        if (staged == null && stream != null) {
          staged = await store.stageStream(
            id: blobId,
            stream: stream,
            maxBytes: maxFileBytes,
          );
        }
      }
    } catch (_) {
      await store.delete(blobId);
      rethrow;
    }
    if (staged == null) {
      await store.delete(blobId);
      throw StateError(tr('无法读取文件「$name」', 'Could not read "$name"'));
    }
    if (staged > maxFileBytes) {
      await store.delete(blobId);
      throw StateError(tr('文件超过 4 GB 上限', 'File exceeds 4 GB limit'));
    }
    _verifiedBlobSizes[blobId] = staged;
    final job = transfers.add(TransferJob(
      id: _uuid.v4(),
      direction: TransferDirection.upload,
      name: name,
      blobId: blobId,
      parentId: parentId,
      mime: mime,
      total: staged,
    ));
    await _saveUploads();
    notifyListeners();
    _kickTransfers();
    return job;
  }

  /// Stage a [PickedFile] safely across all platforms (zero-OOM streaming
  /// move on Android, native file copy on desktop, streaming on Web).
  Future<TransferJob> ingestPickedFile(PickedFile file, {String? parentId}) async {
    try {
      final len = await file.length();
      if (len > maxFileBytes) {
        throw StateError(tr('${file.name} 超过 4 GB 上限', '${file.name} exceeds 4 GB limit'));
      }
      return await ingestLocalFile(
        name: file.name,
        path: kIsWeb ? null : file.path,
        stream: file.openRead(),
        size: len,
        mime: file.mime,
        parentId: parentId,
        moveSource: file.temporaryCopy,
      );
    } finally {
      await file.cleanupTemporary();
    }
  }

  /// Stage an [XFile] across all platforms (native file path copy on desktop,
  /// zero-OOM `openRead()` streaming on Android `content://` URIs and Web).
  Future<TransferJob> ingestXFile(XFile xfile, {String? parentId}) async {
    final len = await xfile.length();
    if (len > maxFileBytes) {
      throw StateError(tr('${xfile.name} 超过 4 GB 上限', '${xfile.name} exceeds 4 GB limit'));
    }
    return ingestLocalFile(
      name: xfile.name,
      path: kIsWeb ? null : xfile.path,
      stream: xfile.openRead(),
      size: len,
      mime: xfile.mimeType,
      parentId: parentId,
    );
  }

  /// Persist uploads that have not completed yet so a restart resumes them.
  Future<void> _saveUploads() async {
    if (session == null || local == null) return;
    await local!.saveUploads([
      for (final job in transfers.jobs)
        if (job.direction == TransferDirection.upload && job.phase != TransferPhase.done)
          {
            'id': job.id,
            'blob_id': job.blobId,
            'item_id': ?job.itemId,
            'parent_id': ?job.parentId,
            'name': job.name,
            'mime': ?job.mime,
            'total': job.total,
          },
    ]);
  }

  /// Re-queue uploads saved by [_saveUploads] whose staged bytes still exist.
  Future<void> _resumeUploads() async {
    final saved = local?.loadUploads() ?? const [];
    if (saved.isEmpty) return;
    final store = await _fileStore();
    for (final row in saved) {
      final blobId = row['blob_id'];
      final total = row['total'];
      final itemId = row['item_id'];
      final parentId = row['parent_id'];
      if (blobId is! String || total is! int || transfers.tracks(blobId)) continue;
      final item = itemId is String ? items[itemId] : null;
      if (item != null && item.payload['blob_id'] == blobId) continue;
      if (!store.hasComplete(blobId, total)) continue;
      transfers.add(TransferJob(
        id: row['id'] is String ? row['id'] as String : _uuid.v4(),
        direction: TransferDirection.upload,
        name: row['name'] is String ? row['name'] as String : blobId,
        blobId: blobId,
        itemId: itemId is String ? itemId : null,
        parentId: parentId is String ? parentId : null,
        mime: row['mime'] is String ? row['mime'] as String : null,
        total: total,
      ));
    }
    await _saveUploads();
    notifyListeners();
  }

  Future<String?> openSavedFile(Item item) async {
    final blob = item.payload['blob_id'];
    if (blob is! String || blob.isEmpty) {
      return tr(
        '该文件尚未上传完成，可点击右侧「重新上传」重新选择上传。',
        'This file did not finish uploading. Use "Re-upload" to upload it again.',
      );
    }
    if (kIsWeb) {
      final saved = await saveFileToDevice(item, directToDownloads: true);
      return saved.ok ? null : saved.message;
    }
    final name = item.fileName ?? item.displayTitle;
    final mime = item.payload['mime'] is String ? item.payload['mime'] as String : null;
    final okDownload = await ensureBlobDownloaded(
      blobId: blob,
      name: name,
      itemId: item.id,
      mime: mime,
      expectedSize: item.fileSize,
    );
    if (!okDownload) {
      return _downloadFailureMessage(blob);
    }
    final store = await _fileStore();
    final rawPath = store.filesystemPath(blob);
    if (rawPath == null) {
      final saved = await saveFileToDevice(item, directToDownloads: true);
      return saved.ok ? null : saved.message;
    }
    // Prepare a named copy with the real original filename & extension so
    // Windows/macOS/Linux/Android open it with the right native application.
    final openPath = await prepareNamedOpenCopy(
      sourcePath: rawPath,
      blobId: blob,
      fileName: name,
    );
    final ok = await openLocalPath(openPath, mime: mime);
    return ok ? null : tr('没有找到可以打开这个文件的程序，可使用「下载」或「另存为」导出', 'No app found to open this file. Try Download or Save As.');
  }

  /// Cross-platform file download & Save-As (works on Web, Windows, Linux, macOS, Android, iOS).
  ///
  /// - When [directToDownloads] is true: saves directly to the OS Downloads
  ///   folder (Desktop `Downloads/`, Android `Download/SyncNotes/`, Web browser
  ///   download) without prompting a Save-As picker.
  /// - When [directToDownloads] is false on Desktop: asks the user for the
  ///   target path *before* downloading so cancelling wastes zero bandwidth and
  ///   the save dialog never pops up unexpectedly after a long download.
  /// - On native platforms, streams straight from disk without loading multi-GB
  ///   files into RAM.
  Future<({bool ok, String message, String? savedPath, bool canReveal})> saveFileToDevice(
    Item item, {
    bool directToDownloads = false,
  }) async {
    final blob = item.payload['blob_id'];
    if (blob is! String || blob.isEmpty) {
      return (
        ok: false,
        message: tr('该文件尚未上传完成', 'This file has not finished uploading'),
        savedPath: null,
        canReveal: false,
      );
    }
    final suggested = item.fileName ?? item.displayTitle;
    final mime = item.payload['mime'] is String ? item.payload['mime'] as String : 'application/octet-stream';
    final typeGroup = buildPlatformSafeTypeGroup(
      label: tr('所有文件', 'All files'),
      mimeTypes: [mime],
      suggestedFileName: suggested,
    );

    // On Desktop Save-As, pick target path BEFORE downloading.
    String? preselectedPath;
    if (!directToDownloads && supportsDesktopSaveDialog && SaveFileHook.debugSave == null) {
      try {
        preselectedPath = await pickDesktopSavePath(suggestedName: suggested, typeGroup: typeGroup);
      } catch (e) {
        return (
          ok: false,
          message: '${tr('无法打开保存对话框', 'Could not open save dialog')}: $e',
          savedPath: null,
          canReveal: false,
        );
      }
      if (preselectedPath == null) {
        return (
          ok: false,
          message: tr('已取消保存', 'Save cancelled'),
          savedPath: null,
          canReveal: false,
        );
      }
    }

    final okDownload = await ensureBlobDownloaded(
      blobId: blob,
      name: suggested,
      itemId: item.id,
      mime: mime,
      expectedSize: item.fileSize,
    );
    if (!okDownload) {
      return (
        ok: false,
        message: _downloadFailureMessage(blob),
        savedPath: null,
        canReveal: false,
      );
    }

    final store = await _fileStore();
    final diskPath = store.filesystemPath(blob);
    if (diskPath != null && !kIsWeb) {
      final saved = await saveDiskFile(
        sourcePath: diskPath,
        suggestedName: suggested,
        mimeType: mime,
        typeGroup: typeGroup,
        directToDownloads: directToDownloads,
        preselectedPath: preselectedPath,
      );
      if (saved == null) {
        return (
          ok: false,
          message: tr('已取消保存', 'Save cancelled'),
          savedPath: null,
          canReveal: false,
        );
      }
      return (
        ok: true,
        message: '${tr('已保存', 'Saved')}: ${saved.display}',
        savedPath: saved.path,
        canReveal: saved.canReveal,
      );
    }

    // Web (or in-memory BlobStore fallback)
    final bytes = await blobBytes(
      blob,
      expectedSize: item.fileSize,
      name: suggested,
      itemId: item.id,
      mime: mime,
    );
    if (bytes == null) {
      return (
        ok: false,
        message: _downloadFailureMessage(blob),
        savedPath: null,
        canReveal: false,
      );
    }
    final where = await saveBytesAs(
      suggestedName: suggested,
      bytes: bytes,
      mimeType: mime,
      typeGroup: typeGroup,
    );
    if (where == null) {
      return (
        ok: false,
        message: tr('已取消保存', 'Save cancelled'),
        savedPath: null,
        canReveal: false,
      );
    }
    return (
      ok: true,
      message: '${tr('已保存', 'Saved')}: $where',
      savedPath: null,
      canReveal: false,
    );
  }

  /// Opens native multi-file picker, validates sizes, stages bytes via
  /// streaming (native zero-OOM picker on Android, path copy on Desktop,
  /// streaming on Web), and queues resumable chunked uploads immediately.
  Future<String?> pickAndUploadFiles({String? parentId}) async {
    final List<PickedFile> picked;
    try {
      if (FileUploadPickHook.debugPick != null) {
        final raw = await FileUploadPickHook.debugPick!();
        picked = [
          for (final xf in raw)
            PickedFile(
              name: xf.name,
              path: kIsWeb ? null : xf.path,
              xfile: xf,
              mime: xf.mimeType,
            ),
        ];
      } else {
        picked = await pickPlatformFiles(allowMultiple: true);
      }
    } catch (e) {
      return '${tr('选择文件失败', 'Could not pick files')}: $e';
    }
    if (picked.isEmpty) return null;

    var added = 0;
    final warnings = <String>[];
    for (final file in picked) {
      try {
        final len = await file.length();
        if (len > maxFileBytes) {
          await file.cleanupTemporary();
          warnings.add(
            tr('${file.name} 超过 4 GB 上限，已跳过', '${file.name} exceeds 4 GB limit (skipped)'),
          );
          continue;
        }
        if (kIsWeb && len > 256 * 1024 * 1024) {
          warnings.add(
            tr(
              '${file.name} 较大（${formatFileSize(len)}），网页端建议用桌面/手机客户端传输超大文件以防浏览器内存不足',
              '${file.name} is large (${formatFileSize(len)}); desktop/mobile app is recommended for huge files',
            ),
          );
        }
        await ingestPickedFile(file, parentId: parentId);
        added++;
      } catch (e) {
        await file.cleanupTemporary();
        warnings.add('${file.name}: $e');
      }
    }

    final parts = <String>[];
    if (added > 0) {
      if (status == SyncStatus.offline) {
        parts.add(
          tr(
            '已加入待传队列（$added 个文件），联网后自动上传',
            'Queued $added file(s); will upload automatically when online',
          ),
        );
      } else {
        parts.add(
          tr('正在上传 $added 个文件', 'Uploading $added file(s)'),
        );
      }
    }
    if (warnings.isNotEmpty) {
      parts.add(warnings.join('；'));
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Re-uploads bytes for an existing incomplete file record left from an older version.
  Future<String?> reattachFileBytes(Item item) async {
    final PickedFile? file;
    try {
      if (FileUploadPickHook.debugPick != null) {
        final xf = (await FileUploadPickHook.debugPick!()).firstOrNull;
        file = xf == null
            ? null
            : PickedFile(
                name: xf.name,
                path: kIsWeb ? null : xf.path,
                xfile: xf,
                mime: xf.mimeType,
              );
      } else {
        file = await pickSinglePlatformFile();
      }
    } catch (e) {
      return '${tr('选择文件失败', 'Could not pick file')}: $e';
    }
    if (file == null) return null;
    try {
      final len = await file.length();
      if (len > maxFileBytes) {
        return tr('文件超过 4 GB 上限', 'File exceeds 4 GB limit');
      }
      final store = await _fileStore();
      final blobId = _uuid.v4();
      int? staged;
      try {
        if (!kIsWeb && file.path != null && file.path!.isNotEmpty) {
          staged = await store.stage(id: blobId, path: file.path, moveSource: file.temporaryCopy);
        }
        final stream = staged == null ? file.openRead() : null;
        if (staged == null && stream != null) {
          staged = await store.stageStream(
            id: blobId,
            stream: stream,
            maxBytes: maxFileBytes,
          );
        }
      } catch (_) {
        await store.delete(blobId);
        rethrow;
      }
      if (staged == null) {
        await store.delete(blobId);
        return tr('无法读取文件', 'Could not read file');
      }
      _verifiedBlobSizes[blobId] = staged;
      transfers.add(TransferJob(
        id: _uuid.v4(),
        direction: TransferDirection.upload,
        name: file.name,
        blobId: blobId,
        itemId: item.id,
        mime: file.mime,
        total: staged,
      ));
      await _saveUploads();
      _paintTransfers(force: true);
      _kickTransfers();
      return tr('已开始重新上传', 'Re-upload started');
    } catch (e) {
      return '${tr('重新上传失败', 'Re-upload failed')}: $e';
    } finally {
      await file.cleanupTemporary();
    }
  }

  /// Proactive health check for uploads, downloads, proxy limits, and local cache.
  Future<List<String>> runTransferDiagnostics() async {
    final findings = <String>[];
    if (pinChallenge != null) {
      findings.add(
        tr(
          '服务器传输指纹已变更，所有上传与下载已暂停保护。请前往「设置 → 安全」确认新指纹。',
          'Server transport fingerprint changed. Transfers are paused until you confirm the new pin in Settings → Security.',
        ),
      );
    }
    final activeOrQueued = transfers.jobs.where((j) => j.phase == TransferPhase.queued || j.phase == TransferPhase.active).toList();
    if (status == SyncStatus.offline && activeOrQueued.isNotEmpty) {
      findings.add(
        tr(
          '当前离线：有 ${activeOrQueued.length} 个传输任务正在等待网络连接恢复。',
          'Currently offline: ${activeOrQueued.length} transfer(s) are waiting for network connection.',
        ),
      );
    }
    final failed = transfers.jobs.where((j) => j.phase == TransferPhase.error).toList();
    for (final f in failed.take(3)) {
      findings.add('${f.name}：${diagnoseTransferError(f.error)}');
    }
    final incomplete = items.values
        .where(
          (i) =>
              i.type == 'file' &&
              i.lifecycle == Lifecycle.active &&
              (i.payload['blob_id'] == null || '${i.payload['blob_id']}'.isEmpty) &&
              transfers.activeUploadForItem(i.id) == null,
        )
        .toList();
    if (incomplete.isNotEmpty) {
      findings.add(
        tr(
          '发现 ${incomplete.length} 个历史未上传完成的旧记录，可在文件列表右侧重新上传或删除。',
          'Found ${incomplete.length} incomplete legacy file record(s); re-upload or remove them in the list.',
        ),
      );
    }
    if (session != null && session!.serverUrl.isNotEmpty) {
      try {
        final healthUri = Uri.parse('${session!.serverUrl.replaceAll(RegExp(r"/+$"), "")}/health');
        final res = await _http.get(healthUri).timeout(const Duration(seconds: 5));
        if (res.statusCode != 200) {
          findings.add(
            tr(
              '服务器健康检查返回 HTTP ${res.statusCode}，请检查反向代理或服务端进程。',
              'Server /health returned HTTP ${res.statusCode}; check reverse proxy or server service.',
            ),
          );
        }
      } catch (e) {
        findings.add(
          tr('无法连通服务器 /health（$e）', 'Cannot reach server /health ($e)'),
        );
      }
    }
    return findings;
  }

  void retryTransfer(String id) {
    if (transfers.retry(id)) {
      unawaited(_saveUploads());
      notifyListeners();
      _kickTransfers();
    }
  }

  int retryAllTransfers() {
    final count = transfers.retryAllFailed();
    if (count > 0) {
      unawaited(_saveUploads());
      notifyListeners();
      _kickTransfers();
    }
    return count;
  }

  void cancelTransfer(String id) {
    final cancelled = transfers.cancel(id);
    if (cancelled != null) {
      if (cancelled.direction == TransferDirection.upload &&
          cancelled.phase != TransferPhase.done &&
          items[cancelled.itemId]?.payload['blob_id'] != cancelled.blobId) {
        _verifiedBlobSizes.remove(cancelled.blobId);
        unawaited(_fileStore().then((s) => s.delete(cancelled.blobId)));
      }
      if (cancelled.direction == TransferDirection.download) {
        if (_downloadOwners[cancelled.blobId] == cancelled.id) {
          _cancelledDownloads.add(cancelled.blobId);
          _resolveDownloadWaiter(cancelled.blobId, false, ownerId: cancelled.id);
        }
      }
      unawaited(_saveUploads());
      notifyListeners();
      _kickTransfers();
    }
  }

  void _resolveDownloadWaiter(String blobId, bool ok, {String? ownerId}) {
    if (ownerId != null && _downloadOwners[blobId] != ownerId) {
      return;
    }
    _downloadOwners.remove(blobId);
    final waiter = _downloadWaiters.remove(blobId);
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete(ok);
    }
  }

  void clearCompletedTransfers() {
    if (transfers.clearFinished() > 0) {
      notifyListeners();
    }
  }

  /// Store [bytes] as an attachment for an existing item of any type (an image
  /// block, for one) and queue the upload. The blob id is written to the item's
  /// top-level `blob_id`, which the server's blob GC and backups already track.
  Future<bool> attachBlobToItem({
    required String itemId,
    required List<int> bytes,
    required String name,
    String? mime,
  }) async {
    if (bytes.length > maxFileBytes) throw StateError('文件超过 4 GB 上限');
    final store = await _fileStore();
    final blobId = _uuid.v4();
    final staged = await store.stage(id: blobId, bytes: bytes);
    if (staged == null) return false;
    final item = items[itemId];
    if (item == null) {
      await store.delete(blobId);
      return false;
    }
    _verifiedBlobSizes[blobId] = staged;
    await enqueueUpdate(itemId, payload: {
      'blob_id': blobId,
      'size': staged,
      'mime': ?mime,
      'filename': name,
    });
    transfers.add(TransferJob(
      id: _uuid.v4(),
      direction: TransferDirection.upload,
      name: name,
      blobId: blobId,
      itemId: itemId,
      mime: mime,
      total: staged,
    ));
    await _saveUploads();
    _paintTransfers(force: true);
    _kickTransfers();
    return true;
  }

  /// Ensures [blobId] is completely downloaded and verified in the local
  /// [BlobStore], queueing one deduplicated visible [TransferJob] on demand.
  ///
  /// Files are NEVER auto-downloaded when pulling the inbox; callers invoke
  /// this only when the user actually opens, saves, or previews a file.
  Future<bool> ensureBlobDownloaded({
    required String blobId,
    required String name,
    String? itemId,
    String? mime,
    int? expectedSize,
  }) async {
    if (blobId.isEmpty) return false;
    final store = await _fileStore();
    final targetSize = expectedSize ?? _verifiedBlobSizes[blobId];
    if (targetSize != null && store.hasComplete(blobId, targetSize)) {
      _verifiedBlobSizes[blobId] = targetSize;
      return true;
    }
    if (_closed || transport == null || session == null) return false;
    final active = transfers.activeDownloadForBlob(blobId);
    if (active != null) {
      final waiter = _downloadWaiters[blobId] ??= Completer<bool>();
      return waiter.future;
    }
    transfers.jobs.removeWhere(
      (j) =>
          j.direction == TransferDirection.download &&
          j.blobId == blobId &&
          (j.phase == TransferPhase.done || j.phase == TransferPhase.error),
    );
    final waiter = _downloadWaiters[blobId] ??= Completer<bool>();
    _cancelledDownloads.remove(blobId);
    _lastDownloadErrors.remove(blobId);
    final job = transfers.add(TransferJob(
      id: _uuid.v4(),
      direction: TransferDirection.download,
      name: name,
      blobId: blobId,
      itemId: itemId,
      mime: mime,
      total: expectedSize ?? 0,
    ));
    _downloadOwners[blobId] = job.id;
    _paintTransfers(force: true);
    _kickTransfers();
    return waiter.future;
  }

  /// Bytes of a verified complete local copy, downloading on demand through the
  /// visible transfer queue when needed. Never returns truncated partial bytes.
  Future<Uint8List?> blobBytes(
    String blobId, {
    int? expectedSize,
    String? name,
    String? itemId,
    String? mime,
  }) async {
    if (blobId.isEmpty) return null;
    final store = await _fileStore();
    Future<Uint8List?> readVerified() async {
      final target = expectedSize ?? _verifiedBlobSizes[blobId];
      if (target == null || !store.hasComplete(blobId, target)) return null;
      if (target == 0) return Uint8List(0);
      return Uint8List.fromList(await store.readRange(blobId, 0, target));
    }

    final have = await readVerified();
    if (have != null) return have;
    final ok = await ensureBlobDownloaded(
      blobId: blobId,
      name: name ?? blobId,
      itemId: itemId,
      mime: mime,
      expectedSize: expectedSize,
    );
    if (!ok) return null;
    return readVerified();
  }

  Future<BlobStore> _fileStore() async => _files ??= await openDefaultBlobStore();

  @visibleForTesting
  BlobStore? get debugFiles => _files;

  Future<Map<String, List<int>>> _filesForBackup(Iterable<Item> rows) async {
    final store = _files;
    if (store == null) return {};
    final out = <String, List<int>>{};
    Future<void> take(String id, int size) async {
      if (out.containsKey(id) || !store.hasComplete(id, size)) return;
      out[id] = await store.readRange(id, 0, size);
    }

    for (final item in rows) {
      final id = item.payload['blob_id'];
      if (id is String && id.isNotEmpty) {
        var size = item.fileSize ?? 0;
        if (size <= 0) {
          size = await store.lengthOf(id);
        }
        if (size > 0) await take(id, size);
      }
    }
    for (final job in transfers.jobs) {
      if (job.direction == TransferDirection.upload) await take(job.blobId, job.total);
    }
    return out;
  }

  void _kickTransfers() {
    if (_closed || transport == null || session == null) return;
    final started = transfers.claim();
    for (final job in started) {
      unawaited(_runTransfer(job).whenComplete(_kickTransfers));
    }
  }

  Future<void> _runTransfer(TransferJob job) async {
    var succeeded = false;
    Completer<void>? slotDone;
    try {
      final store = await _fileStore();
      if (job.direction == TransferDirection.upload) {
        await _upload(job, store);
      } else {
        // Serialize disk writes for the same blobId when a user cancels a
        // download and immediately retries it before the old stream winds down.
        final prev = _activeDownloadFutures[job.blobId];
        slotDone = Completer<void>();
        _activeDownloadFutures[job.blobId] = slotDone.future;
        if (prev != null) {
          try {
            await prev;
          } catch (_) {}
        }
        if (!job.cancelled && !_closed) {
          await _download(job, store);
        }
      }
      if (!job.cancelled) {
        transfers.succeed(job);
        if (job.direction == TransferDirection.download) {
          _verifiedBlobSizes[job.blobId] = job.total;
          _lastDownloadErrors.remove(job.blobId);
          _cancelledDownloads.remove(job.blobId);
        }
        succeeded = true;
      }
    } on TransportCancelled {
      // User intentionally cancelled mid-stream; do not mark as error.
    } catch (e) {
      if (!job.cancelled) {
        final diagnosed = diagnoseTransferError(e.toString());
        transfers.fail(job, diagnosed);
        if (job.direction == TransferDirection.download) {
          _lastDownloadErrors[job.blobId] = diagnosed;
        }
      }
    } finally {
      if (slotDone != null) {
        if (identical(_activeDownloadFutures[job.blobId], slotDone.future)) {
          _activeDownloadFutures.remove(job.blobId);
        }
        if (!slotDone.isCompleted) slotDone.complete();
      }
    }
    if (job.direction == TransferDirection.download) {
      _resolveDownloadWaiter(job.blobId, succeeded, ownerId: job.id);
    }
    if (job.direction == TransferDirection.upload && transfers.jobs.contains(job)) {
      await _saveUploads();
    }
    _paintTransfers(force: true);
  }

  Future<void> _upload(TransferJob job, BlobStore store) async {
    final api = BlobApi(transport!);
    final created = await _blobAuthed((access) => api.create(
          access: access,
          id: job.blobId,
          size: job.total,
          filename: job.name,
          contentType: job.mime,
        ));
    // The server lists chunks it already holds, and reports `complete` when
    // only the reply to a previous `complete` was lost.
    final finished = created['complete'] == true;
    final have = <int>{
      if (created['chunks'] is List)
        for (final c in created['chunks'] as List)
          if (c is int) c,
    };
    var offset = finished ? job.total : 0;
    while (offset < job.total) {
      if (job.cancelled) return;
      final end = offset + blobChunkSize < job.total ? offset + blobChunkSize : job.total;
      final index = offset ~/ blobChunkSize;
      if (!have.contains(index)) {
        final chunk = await store.readRange(job.blobId, offset, end);
        if (chunk.length != end - offset) {
          throw StateError('本地暂存的文件不完整，请重新选择上传');
        }
        var attempt = 0;
        while (true) {
          try {
            await _blobAuthed((access) => api.putChunk(
                  access: access,
                  id: job.blobId,
                  index: index,
                  bytes: chunk,
                ));
            break;
          } catch (e) {
            attempt++;
            final fatal = e is BlobException && (e.status == 400 || e.status == 403 || e.status == 413);
            if (job.cancelled || fatal || attempt >= 3) rethrow;
            if (!inFlutterTest) {
              await Future<void>.delayed(Duration(seconds: attempt));
            }
          }
        }
      }
      offset = end;
      job.note(offset, DateTime.now());
      _paintTransfers();
    }
    if (job.cancelled || _closed) return;
    if (!finished) {
      await _blobAuthed((access) => api.complete(access: access, id: job.blobId));
    }
    if (job.cancelled || _closed) return;
    final itemId = job.itemId;
    if (itemId != null && items.containsKey(itemId)) {
      await enqueueUpdate(itemId, payload: {
        'blob_id': job.blobId,
        'size': job.total,
        'filename': job.name,
        'title': job.name,
        'name': job.name,
        'mime': ?job.mime,
        'local_only_bytes': false,
      });
    } else if (itemId == null) {
      final createdItem = await enqueueRecord(
        type: 'file',
        parentId: job.parentId,
        payload: {
          'title': job.name,
          'filename': job.name,
          'name': job.name,
          'size': job.total,
          'mime': ?job.mime,
          'blob_id': job.blobId,
          'priority': 'default',
          'done': false,
        },
      );
      job.itemId = createdItem.id;
    }
  }

  Future<void> _download(TransferJob job, BlobStore store) async {
    final api = BlobApi(transport!);
    if (job.total > 0 && store.hasComplete(job.blobId, job.total)) {
      _verifiedBlobSizes[job.blobId] = job.total;
      return;
    }
    // Resume from what is already on disk (a previous run or a retry).
    var committedOffset = await store.lengthOf(job.blobId);
    if (job.total <= 0 || committedOffset > job.total) {
      // Size unknown or the local copy is longer than the blob: start over.
      if (committedOffset > 0) await store.delete(job.blobId);
      committedOffset = 0;
    }
    if (committedOffset > 0) {
      job.note(committedOffset, DateTime.now());
      _paintTransfers(force: true);
    }

    final inFlightBytes = <int, int>{};
    var aborted = false;

    void reportLiveProgress() {
      var extra = 0;
      for (final n in inFlightBytes.values) {
        extra += n;
      }
      var live = committedOffset + extra;
      if (job.total > 0 && live > job.total) live = job.total;
      job.note(live, DateTime.now());
      _paintTransfers();
    }

    Future<BlobDownload> fetchRange(int start, int endInclusive) async {
      final rangeLen = endInclusive - start + 1;
      var attempt = 0;
      while (true) {
        if (job.cancelled || aborted || _closed) {
          throw const TransportCancelled();
        }
        try {
          return await _blobAuthed((access) => api.download(
                access: access,
                id: job.blobId,
                start: start,
                endInclusive: endInclusive,
                isCancelled: () => job.cancelled || aborted || _closed,
                onReceiveProgress: (received, _) {
                  // Response bytes include small AEAD framing overhead (~0.05%);
                  // clamp to the plaintext range length for smooth accurate progress.
                  inFlightBytes[start] = received > rangeLen ? rangeLen : received;
                  reportLiveProgress();
                },
              ));
        } on TransportCancelled {
          rethrow;
        } catch (e) {
          inFlightBytes.remove(start);
          attempt++;
          final fatal = e is BlobException && (e.status == 400 || e.status == 403 || e.status == 404);
          if (job.cancelled || aborted || fatal || attempt >= 3) rethrow;
          if (!inFlutterTest) {
            await Future<void>.delayed(Duration(seconds: attempt));
          }
        }
      }
    }

    // First probe/chunk when total size is unknown (or single-chunk file).
    if (job.total <= 0 || job.total - committedOffset <= blobChunkSize) {
      final end = job.total > 0 ? job.total - 1 : committedOffset + blobChunkSize - 1;
      final part = await fetchRange(committedOffset, end);
      inFlightBytes.remove(committedOffset);
      if (job.cancelled) return;
      if (part.total == 0) {
        await store.writeAt(job.blobId, 0, const []);
        job.total = 0;
        return;
      }
      job.total = part.total;
      if (part.start != committedOffset || part.bytes.length != part.end - part.start + 1) {
        throw StateError('下载范围与请求不一致');
      }
      await store.writeAt(job.blobId, part.start, part.bytes);
      committedOffset = part.start + part.bytes.length;
      job.note(committedOffset, DateTime.now());
      _paintTransfers();
      if (committedOffset >= job.total) return;
    }

    // Multi-chunk download: 2-way pipelined Range fetches written strictly in
    // order so disk bytes stay contiguous for crash-safe resume while doubling
    // throughput over high-latency connections.
    const pipelineDepth = 2;
    var nextStart = committedOffset;
    final queue = <({int start, Future<BlobDownload> future})>[];

    void fillPipeline() {
      while (queue.length < pipelineDepth && nextStart < job.total && !job.cancelled && !aborted) {
        final s = nextStart;
        final e = (s + blobChunkSize - 1) < job.total ? (s + blobChunkSize - 1) : (job.total - 1);
        nextStart = e + 1;
        final f = fetchRange(s, e);
        // Attach a no-op error handler while queued so sibling cancellations
        // never surface as unhandled async exceptions before we await/drain.
        f.then((_) {}, onError: (_) {});
        queue.add((start: s, future: f));
      }
    }

    try {
      fillPipeline();
      while (queue.isNotEmpty) {
        if (job.cancelled) {
          aborted = true;
          return;
        }
        final head = queue.removeAt(0);
        final part = await head.future;
        inFlightBytes.remove(head.start);
        if (job.cancelled) {
          aborted = true;
          return;
        }
        if (part.start != committedOffset || part.bytes.length != part.end - part.start + 1) {
          aborted = true;
          throw StateError('下载范围与请求不一致');
        }
        await store.writeAt(job.blobId, part.start, part.bytes);
        committedOffset = part.start + part.bytes.length;
        reportLiveProgress();
        fillPipeline();
      }
    } catch (_) {
      aborted = true;
      rethrow;
    } finally {
      aborted = true;
      inFlightBytes.clear();
    }
  }

  Future<T> _blobAuthed<T>(Future<T> Function(String access) fn) async {
    var refreshedSession = false;
    var refreshedAccess = false;
    while (true) {
      await _ensureAccess();
      final cur = session;
      if (cur == null) throw StateError('未登录');
      try {
        return await fn(cur.accessToken);
      } on BlobException catch (e) {
        if (e.status != 401) rethrow;
        final isTransportSessionErr =
            e.message.contains('会话') || e.message.contains('握手');
        if (isTransportSessionErr && !refreshedSession && transport != null) {
          refreshedSession = true;
          await transport!.reopenIfStale(e.sessionId);
          continue;
        }
        if (!isTransportSessionErr && !refreshedAccess) {
          refreshedAccess = true;
          await refreshTokens();
          continue;
        }
        rethrow;
      }
    }
  }

  void _paintTransfers({bool force = false}) {
    final now = DateTime.now();
    if (!force && _transferPaint != null && now.difference(_transferPaint!) < const Duration(milliseconds: 100)) {
      return;
    }
    _transferPaint = now;
    notifyListeners();
  }

  /// Resolve a conflict copy. [keepCopy] writes the copy's content onto the
  /// original item; otherwise the original (server version) stays. Either way
  /// the copy itself is trashed afterwards.
  Future<void> resolveConflict(String copyId, {required bool keepCopy}) async {
    final copy = items[copyId];
    if (copy == null) return;
    final originalId = copy.payload['conflict_of'];
    if (keepCopy && originalId is String && items[originalId] != null) {
      final payload = Map<String, dynamic>.from(copy.payload);
      for (final key in const ['conflict', 'conflict_of', 'conflict_revision']) {
        payload.remove(key);
      }
      for (final key in const ['title', 'text', 'name', 'filename']) {
        final v = payload[key];
        if (v is String && v.endsWith('（冲突副本）')) {
          payload[key] = v.substring(0, v.length - '（冲突副本）'.length);
        }
      }
      if (isNoteType(copy.type)) {
        // Page bodies are separate block items: bring the copy's blocks over
        // only when the conflict copy actually carries blocks (a title/meta
        // conflict copy has no child blocks, so wiping the original's blocks
        // would delete the entire note body).
        final copyBlocks = blockIdsBelongingTo(copyId, items);
        if (copyBlocks.isNotEmpty) {
          for (final b in blockIdsBelongingTo(originalId, items).toList()) {
            await enqueueUpdate(b, lifecycle: Lifecycle.trashed, flush: false);
          }
          final remap = <String, String>{
            for (final b in copyBlocks) b: _uuid.v4(),
          };
          for (final e in remap.entries) {
            final block = items[e.key]!;
            final parent = block.parentId;
            await enqueueRecord(
              id: e.value,
              type: 'block',
              parentId: parent == copyId ? originalId : (remap[parent] ?? originalId),
              payload: Map<String, dynamic>.from(block.payload),
              flush: false,
            );
          }
        }
      }
      await enqueueUpdate(originalId, payload: payload, mergePayload: false, flush: false);
    }
    if (isNoteType(copy.type)) {
      for (final b in blockIdsBelongingTo(copyId, items).toList()) {
        await enqueueUpdate(b, lifecycle: Lifecycle.trashed, flush: false);
      }
    }
    await enqueueUpdate(copyId, lifecycle: Lifecycle.trashed, flush: false);
    unawaited(syncNow());
  }

  /// Copy a note/page with its blocks (nesting kept), or any other item with
  /// its payload. Attachments are shared by id, not copied. Returns the copy.
  Future<Item?> duplicateItem(String id, {String? titleSuffix = ' 副本', String? title, Object? parentId = _sameParent}) async {
    final source = items[id];
    if (source == null || session == null) return null;
    final payload = Map<String, dynamic>.from(source.payload);
    for (final key in const ['conflict', 'conflict_of', 'conflict_revision', 'pinned', 'read_at', 'template']) {
      payload.remove(key);
    }
    if (title != null) {
      payload['title'] = title;
    } else if (titleSuffix != null) {
      for (final key in const ['title', 'name', 'filename']) {
        final v = payload[key];
        if (v is String && v.isNotEmpty) payload[key] = '$v$titleSuffix';
      }
    }
    final copy = await enqueueRecord(
      type: source.type,
      parentId: identical(parentId, _sameParent) ? source.parentId : parentId as String?,
      payload: payload,
      flush: false,
    );
    if (isNoteType(source.type)) {
      final blockIds = blockIdsBelongingTo(source.id, items);
      final remap = <String, String>{for (final b in blockIds) b: _uuid.v4()};
      final ordered = blockIds.toList()
        ..sort((a, b) =>
            ((items[a]?.payload['order'] as num?) ?? 0).compareTo((items[b]?.payload['order'] as num?) ?? 0));
      for (final blockId in ordered) {
        final block = items[blockId]!;
        final parent = block.parentId;
        await enqueueRecord(
          id: remap[blockId],
          type: 'block',
          parentId: parent == source.id ? copy.id : (remap[parent] ?? copy.id),
          payload: Map<String, dynamic>.from(block.payload),
          flush: false,
        );
      }
    }
    unawaited(syncNow());
    return items[copy.id] ?? copy;
  }

  /// Copies a page (with its blocks) into the hidden template list.
  Future<Item?> saveAsTemplate(String id) async {
    final copy = await duplicateItem(id, titleSuffix: null);
    if (copy == null) return null;
    await enqueueUpdate(copy.id, payload: {'template': true}, flush: false);
    unawaited(syncNow());
    return items[copy.id];
  }

  /// Creates a page from a template, placed in [parentId] (the inbox by default).
  Future<Item?> createFromTemplate(String templateId, {String? parentId}) async {
    final source = items[templateId];
    if (source == null || !isTemplate(source)) return null;
    return duplicateItem(templateId, titleSuffix: null, parentId: parentId);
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
    for (final targetId in ids) {
      final dl = transfers.activeDownloadForItem(targetId);
      if (dl != null) cancelTransfer(dl.id);
    }
    for (var i = 0; i < ids.length; i++) {
      await enqueueUpdate(
        ids[i],
        lifecycle: Lifecycle.trashed,
        flush: i == ids.length - 1,
      );
    }
  }

  List<Item> inboxItems({
    InboxKind kind = InboxKind.all,
    String? folderId,
    String query = '',
    String? tag,
  }) {
    return selectInboxItems(
      items: items,
      kindMatches: kind.matches,
      folderId: folderId,
      tag: tag,
      query: query,
    );
  }

  List<Item> folders({String? excludeId}) {
    return items.values
        .where(
          (i) =>
              i.isFolder &&
              i.lifecycle == Lifecycle.active &&
              i.id != excludeId,
        )
        .where(
          (i) =>
              excludeId == null ||
              !wouldCycle(id: excludeId, newParent: i.id, all: items),
        )
        .toList()
      ..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
  }

  Future<SyncNowResult> syncNow() {
    if (session == null || _closed) {
      return Future.value(const SyncNowResult(ok: false, uploaded: 0, message: '未登录'));
    }
    if ((transport == null || api == null) && !_hasConnectedOnce && !_autoReconnect) {
      return Future.value(const SyncNowResult(ok: false, uploaded: 0, message: '未连接'));
    }
    if (pinChallenge != null) {
      return Future.value(SyncNowResult(
        ok: false,
        uploaded: 0,
        message: statusDetail ?? pinChallenge.toString(),
      ));
    }
    if (_flushing) {
      _flushAgain = true;
      return Future.value(const SyncNowResult(ok: true, uploaded: 0, message: '正在同步'));
    }
    late final Future<SyncNowResult> task;
    task = _syncNowImpl().whenComplete(() {
      if (identical(_syncInFlight, task)) _syncInFlight = null;
    });
    _syncInFlight = task;
    return task;
  }

  Future<SyncNowResult> _syncNowImpl() async {
    _flushing = true;
    final wasOffline = status == SyncStatus.offline;
    status = SyncStatus.syncing;
    notifyListeners();
    final pending = outbox.length;
    ApiError? rejected;
    try {
      if (transport == null || api == null || transport!.sessionId == null) {
        await _connect(acceptNewPin: false);
      }
      if (_closed || session == null) {
        return const SyncNowResult(ok: false, uploaded: 0, message: '未登录');
      }
      _ensurePollTimer();
      await _ensureAccess();
      if (outbox.isNotEmpty) {
        _coalesceOutbox();
        final remaining = List.of(outbox);
        const maxChunkItems = 50;
        const maxChunkBytes = 512 * 1024;
        var offset = 0;
        while (offset < remaining.length && !_closed && session != null) {
          final batch = <Change>[];
          var approxBytes = 0;
          while (offset < remaining.length && batch.length < maxChunkItems) {
            final candidate = remaining[offset];
            final candidateBytes = utf8.encode(jsonEncode(candidate.toJson())).length;
            if (batch.isNotEmpty && approxBytes + candidateBytes > maxChunkBytes) {
              break;
            }
            batch.add(candidate);
            approxBytes += candidateBytes;
            offset++;
          }
          _inFlight.addAll(batch.map((c) => c.clientMutationId));
          try {
            final result = await _authed(
              (access) => api!.push(access: access, changes: batch),
            );
            _applyPushResult(result);
            await _persist();
          } on ApiError catch (e) {
            // The server refused the batch (4xx). Keep the queue, but still
            // pull: otherwise one bad change stops this device from receiving
            // anything until it is fixed.
            if (e.status < 400 || e.status >= 500) rethrow;
            rejected = e;
            break;
          } finally {
            _inFlight.removeAll(batch.map((c) => c.clientMutationId));
          }
        }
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
      final health = transport?.lastHealth;
      if (health != null) {
        trashRetentionDays = health.trashRetentionDays;
      }
      await store.save(session!);
      await _persist();
      status = SyncStatus.online;
      authExpired = false;
      reconnectAttempt = 0;
      _cancelReconnectTimer();
      if (liveUpdates && !_wsReady && !_wsConnecting && _wsReconnectTimer == null) {
        if (_wsReconnectAttempt == 0) {
          unawaited(_openWs());
        } else {
          _scheduleWsReconnect();
        }
      }
      if (wasOffline) {
        transfers.retryAllFailed();
      }
      _kickTransfers();
      if (rejected != null) {
        lastError = rejected.toString();
        statusDetail = '服务器拒绝了尚未同步的修改：${rejected.message}';
        return SyncNowResult(ok: false, uploaded: 0, message: statusDetail!);
      }
      lastError = null;
      final uploaded = pending;
      final message = uploaded == 0 ? '已是最新' : '已同步 $uploaded 条修改';
      // Sync completed cleanly: clear transient statusDetail so the header does
      // not repeat "在线 · 已同步 · 已上传 N 条尚未同步的修改".
      statusDetail = null;
      return SyncNowResult(ok: true, uploaded: uploaded, message: message);
    } on PinMismatch catch (e) {
      pinChallenge = e;
      lastError = e.toString();
      status = SyncStatus.offline;
      statusDetail = '服务器公钥已变更，请在设置中确认后再同步';
      _cancelReconnectTimer();
      return SyncNowResult(ok: false, uploaded: 0, message: statusDetail!);
    } on ApiError catch (e) {
      lastError = e.toString();
      status = SyncStatus.offline;
      if (e.status == 401 && authExpired) {
        statusDetail = '登录已过期，请重新登录';
        _cancelReconnectTimer();
      } else {
        _scheduleReconnect();
        statusDetail = _offlineDetail();
      }
      return SyncNowResult(ok: false, uploaded: 0, message: statusDetail!);
    } catch (e) {
      lastError = e.toString();
      status = SyncStatus.offline;
      _scheduleReconnect();
      statusDetail = _offlineDetail();
      return SyncNowResult(ok: false, uploaded: 0, message: statusDetail!);
    } finally {
      _flushing = false;
      notifyListeners();
      if (_flushAgain && !_closed) {
        _flushAgain = false;
        unawaited(syncNow());
      }
    }
  }

  List<Item> trashItems({String query = ''}) =>
      selectTrashItems(items: items.values, query: query);

  bool itemAppearsUnread(Item item) =>
      appSettings.appearsUnread(item, userId: session?.userId);

  Future<void> markItemRead(Item item, {required bool unread}) async {
    if (appSettings.globalRead) {
      await enqueueUpdate(item.id, payload: {'unread': unread});
      return;
    }
    final userId = session?.userId;
    if (userId == null) return;
    if (unread) {
      await appSettings.markUnreadLocal(userId, item.id);
    } else {
      await appSettings.markReadLocal(userId, item.id);
    }
    notifyListeners();
  }

  Future<void> restoreItems(Iterable<String> ids) async {
    final all = <String>{};
    for (final id in ids) {
      all.add(id);
      all.addAll(
        descendantIds(id, items, lifecycles: const {Lifecycle.trashed}),
      );
    }
    final list = all.toList();
    for (var i = 0; i < list.length; i++) {
      final item = items[list[i]];
      if (item == null || item.lifecycle != Lifecycle.trashed) continue;
      await enqueueUpdate(
        list[i],
        lifecycle: Lifecycle.active,
        flush: i == list.length - 1,
      );
    }
  }

  Future<void> purgeItems(Iterable<String> ids) async {
    final all = <String>{};
    for (final id in ids) {
      all.add(id);
      all.addAll(
        descendantIds(
          id,
          items,
          lifecycles: const {Lifecycle.active, Lifecycle.trashed},
        ),
      );
    }
    final list = all.where((id) {
      final item = items[id];
      return item != null && item.lifecycle != Lifecycle.purged;
    }).toList();
    for (var i = 0; i < list.length; i++) {
      await enqueueUpdate(
        list[i],
        lifecycle: Lifecycle.purged,
        flush: i == list.length - 1,
      );
    }
  }

  Future<void> emptyTrash() async {
    await purgeItems(
      items.values
          .where((i) => i.lifecycle == Lifecycle.trashed)
          .map((i) => i.id),
    );
  }

  Future<void> clearServerPin() async {
    final base = session?.serverUrl;
    if (base != null) {
      await prefs.remove('syncnotes9.pin.$base');
    }
    if (session != null) {
      session!.transportPin = null;
      await store.save(session!);
    }
    transport?.pinnedPin = null;
    pinChallenge = null;
    notifyListeners();
    await restore(acceptNewPin: true);
  }

  Future<void> clearCacheAndResync({bool keepOutbox = true}) async {
    items.clear();
    if (!keepOutbox) outbox.clear();
    if (session != null) {
      session!.cursor = 'r:0';
      await store.save(session!);
    }
    await _persist();
    notifyListeners();
    await syncNow();
  }

  Future<({List<int> bytes, String filename})> createBackup({
    bool syncFirst = true,
  }) async {
    if (syncFirst && session != null && api != null) {
      await syncNow();
    }
    BackupPack pack;
    try {
      if (api == null || session == null) {
        throw StateError('offline');
      }
      final downloaded = await _authed(
        (access) => api!.downloadBackup(access: access),
      );
      final server = decodeBackupZip(downloaded.bytes);
      pack = overlayLocal(
        server: server,
        localItems: items.values.toList(),
        outbox: List.of(outbox),
        localFiles: await _filesForBackup(items.values),
      );
    } catch (_) {
      pack = BackupPack.build(
        items: items.values.toList(),
        outbox: List.of(outbox),
        userId: session?.userId,
        username: session?.username,
        source: 'client',
        files: await _filesForBackup(items.values),
      );
    }
    return (
      bytes: encodeBackupZip(pack),
      filename: suggestedBackupName(session?.username),
    );
  }

  Future<({List<int> bytes, String filename})> createExport() async {
    final pack = BackupPack.build(
      items: items.values.toList(),
      outbox: List.of(outbox),
      userId: session?.userId,
      username: session?.username,
      source: 'export',
      files: await _filesForBackup(items.values),
    );
    return (
      bytes: encodeBackupZip(pack),
      filename: suggestedBackupName(session?.username),
    );
  }

  Future<String?> savePack(List<int> bytes, String filename) {
    return backupIo.saveZip(suggestedName: filename, bytes: bytes);
  }

  Future<void> importV08Bytes(List<int> bytes) async {
    if (api == null || session == null) {
      throw StateError('导入需要已登录，并且能连接当前账号的服务器');
    }
    await _authed((access) => api!.importV08(access: access, bytes: bytes));
    await clearCacheAndResync(keepOutbox: false);
    _kickTransfers();
  }

  Future<void> restoreFromBytes(List<int> bytes) async {
    decodeBackupZip(bytes);
    if (api == null || session == null) {
      throw StateError('恢复需要已登录，并且能连接当前账号的服务器');
    }
    await _authed((access) => api!.restoreBackup(access: access, bytes: bytes));
    await clearCacheAndResync(keepOutbox: false);
  }

  /// Test helper: apply a conflict as the server would report it.
  Change takeConflict(Change rejected, Item server) {
    items[server.id] = server;
    outbox.removeWhere((c) => c.clientMutationId == rejected.clientMutationId);
    // Rebase any remaining queued mutations on this item to the server revision.
    for (var i = 0; i < outbox.length; i++) {
      final c = outbox[i];
      if (c.id == server.id && c.baseRevision < server.revision) {
        outbox[i] = c.copyWith(baseRevision: server.revision);
      }
    }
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
    if (_flushing) _flushAgain = true;
    return copy;
  }

  Future<void> disposeController() async {
    _closed = true;
    _poll?.cancel();
    _poll = null;
    _cancelReconnectTimer();
    _cancelWsReconnectTimer();
    for (final id in _downloadWaiters.keys.toList()) {
      _resolveDownloadWaiter(id, false);
    }
    await _closeWs();
    transport?.close();
    if (_ownsHttp) _http.close();
  }

  @override
  void notifyListeners() {
    if (_closed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(disposeController());
    super.dispose();
  }

  Future<void> _prepare(String server, {required bool acceptNewPin}) async {
    final base = normalizeServer(server);
    if (base.isEmpty) throw ArgumentError('请填写服务器地址');
    transport?.close();
    final stored = store.load();
    final pin = session?.serverUrl == base
        ? session?.transportPin
        : (stored?.serverUrl == base ? stored?.transportPin : null);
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
    _hasConnectedOnce = true;
    await transport!.open(acceptNewPin: acceptNewPin);
    final health = transport!.lastHealth;
    if (health != null) trashRetentionDays = health.trashRetentionDays;
    if (transport!.pinnedPin != null) {
      await prefs.setString('syncnotes9.pin.$base', transport!.pinnedPin!);
    }
  }

  Future<void> _signedIn(String server, AuthTokens tokens) async {
    final normalized = normalizeServer(server);
    session = Session.fromTokens(
      serverUrl: normalized,
      tokens: tokens,
      deviceId: deviceId,
      deviceName: deviceName,
      transportPin: transport?.pinnedPin,
    );
    authExpired = false;
    pinChallenge = null;
    reconnectAttempt = 0;
    _cancelReconnectTimer();
    pendingRecoveryCode = tokens.recoveryCode;
    _bindLocal();
    await _resumeUploads();
    await store.save(session!);
    await prefs.setString('syncnotes9.last_server', normalized);
    status = SyncStatus.online;
    ready = true;
    notifyListeners();
    await syncNow();
    _listenWs();
    _kickTransfers();
  }

  Future<void> _connect({required bool acceptNewPin}) async {
    final s = session!;
    status = SyncStatus.connecting;
    notifyListeners();
    transport?.close();
    transport = Transport(
      baseUrl: s.serverUrl,
      httpClient: _http,
      pinnedPin:
          s.transportPin ?? prefs.getString('syncnotes9.pin.${s.serverUrl}'),
    );
    api = SyncApi(transport!);
    _hasConnectedOnce = true;
    await transport!.open(acceptNewPin: acceptNewPin);
    final health = transport!.lastHealth;
    if (health != null) trashRetentionDays = health.trashRetentionDays;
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
      namespace: LocalStore.namespaceFor(
        serverUrl: s.serverUrl,
        userId: s.userId,
      ),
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
    _cancelReconnectTimer();
    _cancelWsReconnectTimer();
    await _closeWs();
    transport?.close();
    transport = null;
    api = null;
    if (clearLocal) await local?.clear();
    await store.clear();
    session = null;
    local = null;
    // Jobs belong to the account that queued them. Pending uploads stay in
    // that account's local store and resume on its next sign-in.
    transfers.jobs.clear();
    _verifiedBlobSizes.clear();
    for (final id in _downloadWaiters.keys.toList()) {
      _resolveDownloadWaiter(id, false);
    }
    items.clear();
    outbox.clear();
    status = SyncStatus.signedOut;
    statusDetail = null;
    lastError = null;
    pinChallenge = null;
    authExpired = false;
    reconnectAttempt = 0;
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
    final cur = session;
    if (cur == null) throw StateError('未登录');
    try {
      return await fn(cur.accessToken);
    } on ApiError catch (e) {
      if (e.status == 401) {
        await refreshTokens();
        final next = session;
        if (next == null) throw StateError('未登录');
        return fn(next.accessToken);
      }
      rethrow;
    }
  }

  void _applyPushResult(List<Map<String, dynamic>> messages) {
    for (final msg in messages) {
      switch (msg['type']) {
        case 'apply':
          if (msg['item'] is Map) {
            // A push reply must not move the cursor: another device may hold
            // a lower revision this client has not pulled yet.
            _upsert(
              Item.fromJson(Map<String, dynamic>.from(msg['item'] as Map)),
              advanceCursor: false,
            );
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

  /// Index of a not-yet-sent change for [id], or -1 when the only pending
  /// change is already on the wire (or there is none).
  int _indexOfQueued(String id) {
    for (var i = outbox.length - 1; i >= 0; i--) {
      final c = outbox[i];
      if (c.id == id && !_inFlight.contains(c.clientMutationId)) return i;
    }
    return -1;
  }

  /// One pending change per item (outside [_inFlight]). Keeps the oldest base
  /// revision and newest payload, without ever mutating an in-flight mutation
  /// whose ack may already be on the wire.
  void _coalesceOutbox() {
    final result = <Change>[];
    final queuedIdxByItem = <String, int>{};
    for (final c in outbox) {
      if (_inFlight.contains(c.clientMutationId)) {
        result.add(c);
        continue;
      }
      final prevIdx = queuedIdxByItem[c.id];
      if (prevIdx == null) {
        queuedIdxByItem[c.id] = result.length;
        result.add(c);
      } else {
        result[prevIdx] = c.copyWith(baseRevision: result[prevIdx].baseRevision);
      }
    }
    if (result.length == outbox.length) return;
    outbox
      ..clear()
      ..addAll(result);
  }

  /// [advanceCursor] is false for live WebSocket fan-out: those frames can be
  /// dropped under load, so only a pull may move the cursor past a revision.
  void _upsert(Item item, {bool advanceCursor = true}) {
    final pending = [
      for (final c in outbox)
        if (c.id == item.id) c,
    ];
    final ackId = item.lastMutationId;
    final acked =
        ackId != null && pending.any((c) => c.clientMutationId == ackId);

    if (acked) {
      outbox.removeWhere((c) => c.clientMutationId == ackId);
      final still = outbox.where((c) => c.id == item.id).toList();
      if (still.isNotEmpty) {
        for (var i = 0; i < outbox.length; i++) {
          final c = outbox[i];
          if (c.id == item.id && c.baseRevision != item.revision) {
            outbox[i] = c.copyWith(baseRevision: item.revision);
          }
        }
        final existing = items[item.id];
        if (existing != null) {
          items[item.id] = existing.copyWith(
            revision: item.revision,
            pending: true,
          );
        }
      } else {
        final existing = items[item.id];
        if (existing == null || existing.revision <= item.revision) {
          items[item.id] = item.copyWith(pending: false);
        }
      }
    } else if (pending.isNotEmpty) {
      // Another device (or an older snapshot) arrived while local edits are
      // still queued. Keep them; the next push conflicts instead of dropping
      // the local text or silently overwriting the server.
    } else {
      final existing = items[item.id];
      if (existing == null || existing.revision <= item.revision) {
        items[item.id] = item.copyWith(pending: false);
      }
    }

    final cur = session?.cursor;
    if (advanceCursor && session != null && (cur == null || _rev(cur) < item.revision)) {
      session!.cursor = 'r:${item.revision}';
    }
  }

  /// Test hook: deliver a server snapshot the way pull / the websocket would.
  @visibleForTesting
  void debugApplyServerItem(Item item, {bool live = false}) =>
      _upsert(item, advanceCursor: !live);

  /// Test hook: pretend [ids] are inside the push currently on the wire.
  @visibleForTesting
  void debugSetInFlight(Iterable<String> ids) {
    _inFlight
      ..clear()
      ..addAll(ids);
  }

  int _rev(String cursor) {
    if (cursor.startsWith('r:')) {
      return int.tryParse(cursor.substring(2)) ?? 0;
    }
    return int.tryParse(cursor) ?? 0;
  }

  void _ensurePollTimer() {
    if (_closed || pollInterval <= Duration.zero || _poll != null) return;
    _poll = Timer.periodic(pollInterval, (_) {
      if (_closed || !signedIn || pinChallenge != null || authExpired) return;
      if (status == SyncStatus.offline) {
        if (_reconnecting == null && _reconnectTimer == null) {
          unawaited(reconnect(manual: false));
        }
        return;
      }
      if (!_flushing) unawaited(syncNow());
    });
  }

  void _listenWs() {
    final s = session;
    final t = transport;
    if (s == null || t == null || t.sessionId == null || _closed) return;
    _ensurePollTimer();
    unawaited(_openWs());
  }

  Future<void> _closeWs() async {
    _wsGen++;
    _wsReady = false;
    _wsConnecting = false;
    _awaitingPong = false;
    _wsPingTimer?.cancel();
    _wsPingTimer = null;
    final sub = _wsSub;
    _wsSub = null;
    final ws = _ws;
    _ws = null;
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await ws?.sink.close();
    } catch (_) {}
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    nextReconnectDelay = null;
  }

  void _cancelWsReconnectTimer() {
    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = null;
  }

  void _scheduleWsReconnect() {
    if (_closed ||
        !signedIn ||
        !liveUpdates ||
        !_autoReconnect ||
        pinChallenge != null ||
        authExpired) {
      return;
    }
    if (_wsReconnectTimer != null) return;
    final delay = _reconnectBackoff[
        _wsReconnectAttempt.clamp(0, _reconnectBackoff.length - 1)];
    _wsReconnectAttempt++;
    _wsReconnectTimer = Timer(delay, () {
      _wsReconnectTimer = null;
      if (_closed || !signedIn || !liveUpdates || pinChallenge != null || authExpired) {
        return;
      }
      if (!_wsReady && !_wsConnecting) {
        unawaited(_openWs());
      }
    });
  }

  String _offlineDetail() {
    if (outbox.isNotEmpty) {
      return '离线：已保留本地队列（${outbox.length}）';
    }
    final delay = nextReconnectDelay;
    if (delay != null && delay.inSeconds > 0) {
      return '离线：${delay.inSeconds} 秒后自动重连';
    }
    return '离线，将使用本地队列';
  }

  void _scheduleReconnect({bool immediate = false}) {
    if (_closed ||
        !signedIn ||
        !_autoReconnect ||
        pinChallenge != null ||
        authExpired) {
      return;
    }
    if (!immediate && _reconnectTimer != null) return;
    _reconnectTimer?.cancel();
    final delay = immediate
        ? const Duration(milliseconds: 250)
        : _reconnectBackoff[reconnectAttempt.clamp(0, _reconnectBackoff.length - 1)];
    if (!immediate) reconnectAttempt++;
    nextReconnectDelay = delay;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      nextReconnectDelay = null;
      if (_closed || !signedIn || pinChallenge != null || authExpired) return;
      unawaited(reconnect(manual: false));
    });
  }

  void _startWsPing(int gen) {
    _wsPingTimer?.cancel();
    _wsPingTimer = null;
    _awaitingPong = false;
    if (!_autoReconnect || wsPingInterval <= Duration.zero || _closed) return;
    _wsPingTimer = Timer.periodic(wsPingInterval, (_) {
      if (_closed || gen != _wsGen || !_wsReady) {
        _wsPingTimer?.cancel();
        _wsPingTimer = null;
        return;
      }
      if (_awaitingPong) {
        // Half-open TCP socket (no pong since previous ping): drop & reconnect immediately.
        lastError = 'WebSocket 心跳超时';
        status = SyncStatus.offline;
        unawaited(_closeWs());
        _scheduleReconnect(immediate: true);
        statusDetail = _offlineDetail();
        notifyListeners();
        return;
      }
      unawaited(_sendWsPing());
    });
  }

  Future<void> _sendWsPing() async {
    final t = transport;
    final ws = _ws;
    if (_closed || !_wsReady || t == null || t.sessionId == null || ws == null) {
      return;
    }
    try {
      _awaitingPong = true;
      final (n, b) = await t.sealBytes(utf8.encode(jsonEncode({'type': 'ping'})));
      if (_closed || !identical(_ws, ws) || t.sessionId == null) return;
      ws.sink.add(
        jsonEncode({
          'session_id': t.sessionId,
          'nonce': base64Encode(n),
          'ciphertext': base64Encode(b),
        }),
      );
    } catch (_) {
      _awaitingPong = false;
      if (!_closed && signedIn) {
        status = SyncStatus.offline;
        unawaited(_closeWs());
        _scheduleReconnect(immediate: true);
        statusDetail = _offlineDetail();
        notifyListeners();
      }
    }
  }

  Future<void> _openWs() async {
    final s = session;
    final t = transport;
    if (s == null || t == null || _closed || !liveUpdates) return;
    await _closeWs();
    if (_closed || session == null) return;
    final gen = _wsGen;
    _wsConnecting = true;
    WebSocketChannel? ch;
    try {
      if (t.sessionId == null) {
        await t.open();
      }
      await _ensureAccess();
      final cur = session;
      if (_closed || gen != _wsGen || cur == null) return;
      final hello = jsonEncode({
        'type': 'hello',
        'access_token': cur.accessToken,
        'device_id': cur.deviceId,
      });
      final (nonce, box) = await t.sealBytes(utf8.encode(hello));
      if (_closed || gen != _wsGen) return;
      final channel = WebSocketChannel.connect(Uri.parse(syncWsUrl(cur.serverUrl)));
      ch = channel;
      _ws = channel;
      if (!inFlutterTest) {
        await channel.ready.timeout(const Duration(seconds: 10));
      } else {
        await channel.ready;
      }
      if (_closed || gen != _wsGen || !identical(_ws, channel)) {
        try {
          await channel.sink.close();
        } catch (_) {}
        return;
      }
      channel.sink.add(
        jsonEncode({
          'session_id': t.sessionId,
          'nonce': base64Encode(nonce),
          'ciphertext': base64Encode(box),
        }),
      );
      _wsSub = channel.stream.listen(
        (raw) {
          if (gen != _wsGen || _closed) return;
          unawaited(_onWsFrame(raw, gen));
        },
        onError: (Object e) {
          if (gen != _wsGen || _closed) return;
          _wsReady = false;
          _wsConnecting = false;
          _wsPingTimer?.cancel();
          _wsPingTimer = null;
          lastError = e.toString();
          status = SyncStatus.offline;
          _scheduleReconnect();
          statusDetail = _offlineDetail();
          notifyListeners();
        },
        onDone: () {
          if (gen != _wsGen || _closed || !signedIn) return;
          _wsReady = false;
          _wsConnecting = false;
          _wsPingTimer?.cancel();
          _wsPingTimer = null;
          status = SyncStatus.offline;
          _scheduleReconnect();
          statusDetail = _offlineDetail();
          notifyListeners();
        },
      );
    } catch (e) {
      if (ch != null) {
        try {
          await ch.sink.close();
        } catch (_) {}
        if (identical(_ws, ch)) _ws = null;
      }
      if (gen != _wsGen || _closed) return;
      _wsReady = false;
      _wsConnecting = false;
      lastError = e.toString();
      if (status != SyncStatus.online) {
        status = SyncStatus.offline;
        _scheduleReconnect();
        statusDetail = _offlineDetail();
        notifyListeners();
      } else {
        // HTTP sync succeeded but WS upgrade failed (e.g. proxy blocks WS):
        // retry WS with its own exponential backoff instead of hammering every 1s.
        _scheduleWsReconnect();
      }
    } finally {
      if (gen == _wsGen) _wsConnecting = false;
    }
  }

  Future<void> _onWsFrame(dynamic raw, int gen) async {
    final t = transport;
    if (t == null || gen != _wsGen || _closed) return;
    try {
      final text = raw is String
          ? raw
          : (raw is List<int> ? utf8.decode(raw) : raw.toString());
      final j = jsonDecode(text);
      if (j is! Map) return;
      final map = Map<String, dynamic>.from(j);
      // Unencrypted server-level error (e.g. expired transport session_id).
      if (map['nonce'] == null && map['error'] is String) {
        final err = map['error'] as String;
        lastError = err;
        if (err.contains('会话') || err.contains('握手')) {
          t.invalidateSession();
        }
        status = SyncStatus.offline;
        await _closeWs();
        _scheduleReconnect(immediate: true);
        statusDetail = _offlineDetail();
        notifyListeners();
        return;
      }
      final opened = await t.openBytes(
        base64Decode(map['nonce'] as String),
        base64Decode(map['ciphertext'] as String),
      );
      if (gen != _wsGen || _closed) return;
      final msg = jsonDecode(utf8.decode(opened));
      if (msg is! Map) return;
      _awaitingPong = false;
      switch (msg['type']) {
        case 'pong':
          return;
        case 'hello_ok':
          _wsReady = true;
          _wsConnecting = false;
          reconnectAttempt = 0;
          _wsReconnectAttempt = 0;
          _cancelReconnectTimer();
          _cancelWsReconnectTimer();
          status = SyncStatus.online;
          lastError = null;
          _startWsPing(gen);
          notifyListeners();
          if (session?.cursor != null) {
            final (n, b) = await t.sealBytes(
              utf8.encode(
                jsonEncode({'type': 'pull', 'cursor': session!.cursor}),
              ),
            );
            if (gen == _wsGen && !_closed && t.sessionId != null) {
              _ws?.sink.add(
                jsonEncode({
                  'session_id': t.sessionId,
                  'nonce': base64Encode(n),
                  'ciphertext': base64Encode(b),
                }),
              );
            }
          }
        case 'hello_error':
          final err = (msg['message'] ?? 'WebSocket 认证失败').toString();
          lastError = err;
          session?.accessExpiresAt = 0;
          await _closeWs();
          _scheduleReconnect(immediate: true);
          notifyListeners();
        case 'error':
          final err = (msg['message'] ?? '').toString();
          if (err.contains('过期') || err.contains('登录')) {
            lastError = err;
            session?.accessExpiresAt = 0;
            await _closeWs();
            _scheduleReconnect(immediate: true);
            notifyListeners();
          }
        case 'apply':
          if (msg['item'] is Map) {
            _upsert(
              Item.fromJson(Map<String, dynamic>.from(msg['item'] as Map)),
              advanceCursor: false,
            );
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
            await store.save(session!);
            await _persist();
          }
        case 'resync':
          // `r:0` means the server replaced this account (restore / import).
          // No cursor means live frames were dropped: a normal pull catches up.
          if (msg['cursor'] == null) {
            unawaited(syncNow());
          } else {
            unawaited(clearCacheAndResync(keepOutbox: true));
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
    InboxKind.all => !isCalendarType(type) && type != 'profile',
    InboxKind.messages => type == 'message',
    InboxKind.notes => isNoteType(type),
    InboxKind.files => isFileType(type),
  };
}

/// Test hook for file upload picker.
class FileUploadPickHook {
  static Future<List<XFile>> Function()? debugPick;
}
