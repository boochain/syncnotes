import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../calendar/notifications.dart';
import '../sync/api.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../sync/session.dart';
import '../sync/settings_prefs.dart';
import '../sync/transport.dart';
import 'support.dart';

/// Android 前台服务：在后台保持 syncnotes-9 会话，收到新内容时发本地通知。
/// 已登录时会在开机后自动拉起（autoRunOnBoot）。不申请 SCHEDULE_EXACT_ALARM。
class AndroidSyncService {
  static bool get supported => isAndroid && !inFlutterTest;

  /// 状态栏小图标必须是单色。用启动器彩色图标时，不少系统会直接不显示这条通知。
  static const serviceIcon = NotificationIcon(metaDataName: 'com.syncnotes.service_icon');

  static void init({required bool autoRunOnBoot}) {
    if (!supported) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'syncnotes_bg',
        channelName: '后台同步',
        channelDescription: '保持与服务器的实时连接',
        // LOW 会被系统当成静默通知，状态栏图标默认隐藏。DEFAULT 才固定出现在状态栏，声音仍然关掉。
        channelImportance: NotificationChannelImportance.DEFAULT,
        priority: NotificationPriority.DEFAULT,
        playSound: false,
        enableVibration: false,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(60000),
        autoRunOnBoot: autoRunOnBoot,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
        allowAutoRestart: true,
        stopWithTask: false,
      ),
    );
  }

  static Future<bool> start() async {
    if (!supported) return false;
    try {
      await FlutterForegroundTask.requestNotificationPermission();
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
      final result = await FlutterForegroundTask.startService(
        serviceId: 7700,
        serviceTypes: [ForegroundServiceTypes.remoteMessaging],
        notificationTitle: 'SyncNotes 同步中',
        notificationText: '正在连接…',
        notificationIcon: serviceIcon,
        callback: startSyncServiceCallback,
      );
      if (result is ServiceRequestFailure) {
        debugPrint('foreground service: ${result.error}');
        return false;
      }
      await _askBatteryOnce();
      return true;
    } catch (e) {
      debugPrint('foreground service: $e');
      return false;
    }
  }

  static Future<void> _askBatteryOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('asked_battery') ?? false) return;
      if (await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        await prefs.setBool('asked_battery', true);
        return;
      }
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      await prefs.setBool('asked_battery', true);
    } catch (e) {
      debugPrint('battery optimization: $e');
    }
  }

  static Future<void> stop() async {
    if (!isAndroid) return;
    try {
      await FlutterForegroundTask.stopService();
    } catch (e) {
      debugPrint('foreground service stop: $e');
    }
  }
}

@pragma('vm:entry-point')
void startSyncServiceCallback() {
  FlutterForegroundTask.setTaskHandler(_SyncTaskHandler());
}

class _SyncTaskHandler extends TaskHandler {
  _BackgroundSession? _session;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    DartPluginRegistrant.ensureInitialized();
    await _connect();
  }

  Future<void> _connect() async {
    _session?.dispose();
    _session = null;
    final prefs = await SharedPreferences.getInstance();
    final saved = SessionStore(prefs).load();
    if (saved == null) {
      await FlutterForegroundTask.updateService(notificationText: '未登录');
      return;
    }
    await createPlatformNotificationSink();
    final notify = AppSettings(prefs).notificationsEnabled;
    _session = _BackgroundSession(saved, notify: notify);
    await _session!.tick(first: true);
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    final session = _session;
    if (session == null) {
      _connect();
      return;
    }
    session.tick(first: false);
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _session?.dispose();
    _session = null;
  }
}

/// Lean syncnotes-9 pull loop for the FGS isolate. Does not share the UI [SyncController].
class _BackgroundSession {
  _BackgroundSession._(this.session, {required this.notify, required Transport transport})
      : _transport = transport,
        _api = SyncApi(transport);

  factory _BackgroundSession(Session session, {required bool notify}) {
    final transport = Transport(baseUrl: session.serverUrl, pinnedPin: session.transportPin);
    return _BackgroundSession._(session, notify: notify, transport: transport);
  }

  Session session;
  final bool notify;
  final Transport _transport;
  final SyncApi _api;
  final Set<String> _seen = {};
  bool _ready = false;
  String status = '正在连接…';

  Future<void> tick({required bool first}) async {
    try {
      // Reload SharedPreferences from disk so the background isolate always
      // sees tokens rotated (or sign-out performed) by the foreground UI isolate.
      final prefs = await SharedPreferences.getInstance();
      try {
        await prefs.reload();
      } catch (_) {}
      final latest = SessionStore(prefs).load();
      if (latest == null) {
        status = '未登录';
        await FlutterForegroundTask.updateService(notificationText: status);
        await FlutterForegroundTask.stopService();
        return;
      }
      if (latest.userId != session.userId || latest.serverUrl != session.serverUrl) {
        return;
      }
      final keepCursor = session.cursor;
      session = latest;
      if (keepCursor != null && keepCursor.isNotEmpty) {
        session.cursor = keepCursor;
      }
      if (latest.transportPin != null &&
          latest.transportPin!.isNotEmpty &&
          latest.transportPin != _transport.pinnedPin) {
        _transport.pinnedPin = latest.transportPin;
      }
      if (_transport.sessionId == null) {
        await _transport.open();
        status = '正在验证会话…';
        await FlutterForegroundTask.updateService(notificationText: status);
      }
      Future<void> refreshAndSave() async {
        final attempted = session.refreshToken;
        try {
          final tokens = await _api.refresh(refreshToken: attempted, deviceId: session.deviceId);
          session.applyTokens(tokens);
          await SessionStore(prefs).save(session);
        } on ApiError catch (e) {
          if (e.status != 401) rethrow;
          try {
            await prefs.reload();
          } catch (_) {}
          final disk = SessionStore(prefs).load();
          if (disk != null &&
              disk.userId == session.userId &&
              disk.serverUrl == session.serverUrl &&
              disk.refreshToken.isNotEmpty &&
              disk.refreshToken != attempted) {
            final keep = session.cursor;
            session = disk;
            if (keep != null && keep.isNotEmpty) session.cursor = keep;
            if (session.accessValid) return;
            final tokens = await _api.refresh(refreshToken: session.refreshToken, deviceId: session.deviceId);
            session.applyTokens(tokens);
            await SessionStore(prefs).save(session);
            return;
          }
          rethrow;
        }
      }
      if (!session.accessValid) {
        await refreshAndSave();
      }
      ({List<Item> items, String cursor}) pulled;
      try {
        pulled = await _api.pull(access: session.accessToken, cursor: first ? null : session.cursor);
      } on ApiError catch (e) {
        if (e.status != 401) rethrow;
        await refreshAndSave();
        pulled = await _api.pull(access: session.accessToken, cursor: first ? null : session.cursor);
      }
      session.cursor = pulled.cursor;
      final fresh = <Item>[];
      for (final item in pulled.items) {
        if (item.lifecycle != Lifecycle.active) {
          _seen.add(item.id);
          continue;
        }
        if (_ready && !_seen.contains(item.id)) fresh.add(item);
        _seen.add(item.id);
      }
      if (first) {
        _ready = true;
      } else if (notify) {
        for (final item in fresh.take(3)) {
          await showIncomingNotification(
            title: 'SyncNotes',
            body: item.displayTitle.isNotEmpty ? item.displayTitle : '收到新内容',
            payload: item.id,
          );
        }
        if (fresh.length > 3) {
          await showIncomingNotification(title: 'SyncNotes', body: '还有 ${fresh.length - 3} 条新内容');
        }
      }
      status = '已连接 · 实时同步中';
      await FlutterForegroundTask.updateService(notificationText: status);
    } on PinMismatch {
      status = '服务器公钥已变更，请打开应用确认';
      try {
        await FlutterForegroundTask.updateService(notificationText: status);
      } catch (_) {}
    } catch (e) {
      status = '网络中断，正在重试';
      try {
        await FlutterForegroundTask.updateService(notificationText: status);
      } catch (_) {}
      debugPrint('background sync: $e');
    }
  }

  void dispose() {
    _transport.close();
  }
}
