import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminders.dart';
import 'scheduler.dart';

bool _initializedTz = false;
FlutterLocalNotificationsPlugin? _plugin;
NotificationSink? _cachedSink;
Future<NotificationSink?>? _initInFlight;
void Function(String itemId)? _onNotificationTap;

/// Posts app-local notifications. Never talks to the system calendar.
/// Android uses inexact alarms and does not request SCHEDULE_EXACT_ALARM.
Future<NotificationSink?> createPlatformNotificationSink({
  void Function(String itemId)? onTap,
}) {
  if (onTap != null) _onNotificationTap = onTap;
  if (kIsWeb) return Future.value(null);
  if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return Future.value(null);
  if (_cachedSink != null) return Future.value(_cachedSink);
  return _initInFlight ??= _initPlatformNotificationSink();
}

void _configureLocalTimezone() {
  tzdata.initializeTimeZones();
  final targetOffset = DateTime.now().timeZoneOffset;
  try {
    final shanghai = tz.getLocation('Asia/Shanghai');
    if (shanghai.currentTimeZone.offset == targetOffset) {
      tz.setLocalLocation(shanghai);
      return;
    }
  } catch (_) {}
  for (final loc in tz.timeZoneDatabase.locations.values) {
    if (loc.currentTimeZone.offset == targetOffset) {
      tz.setLocalLocation(loc);
      return;
    }
  }
}

Future<NotificationSink?> _initPlatformNotificationSink() async {
  try {
    // Let Frame 1 paint before decompressing timezone data on desktop/mobile.
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!_initializedTz) {
      _configureLocalTimezone();
      _initializedTz = true;
    }
    final plugin = _plugin ?? FlutterLocalNotificationsPlugin();
    final settings = InitializationSettings(
      android: const AndroidInitializationSettings('@mipmap/ic_launcher_monochrome'),
      iOS: const DarwinInitializationSettings(),
      macOS: const DarwinInitializationSettings(),
      linux: const LinuxInitializationSettings(defaultActionName: '打开'),
      windows: const WindowsInitializationSettings(
        appName: 'SyncNotes',
        appUserModelId: 'online.one86.SyncNotes',
        guid: '7e9b2c41-6a10-4e3f-9c5d-00c0ffee0001',
      ),
    );
    await plugin
        .initialize(
          settings: settings,
          onDidReceiveNotificationResponse: (response) {
            final id = response.payload;
            if (id != null && id.isNotEmpty) _onNotificationTap?.call(id);
          },
        )
        .timeout(const Duration(seconds: 3));
    final android = plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    _plugin = plugin;
    _cachedSink = _PluginSink(plugin);
    return _cachedSink;
  } catch (_) {
    _initInFlight = null;
    return null;
  }
}

class _PluginSink implements NotificationSink {
  _PluginSink(this.plugin);

  final FlutterLocalNotificationsPlugin plugin;

  @override
  Future<void> cancelAll() async {
    try {
      await plugin.cancelAll();
    } catch (_) {}
  }

  @override
  Future<void> schedule(LocalReminder reminder) async {
    // flutter_local_notifications has no zonedSchedule support on Linux or
    // unpackaged Windows apps; skip to avoid unhandled exceptions or hangs.
    if (defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.windows) {
      return;
    }
    final id = reminder.id.hashCode & 0x7fffffff;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'syncnotes.calendar',
        '日历提醒',
        channelDescription: 'SyncNotes 应用内日历提醒，不写入系统日历',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: const DarwinNotificationDetails(),
      macOS: const DarwinNotificationDetails(),
      linux: LinuxNotificationDetails(),
    );
    final when = tz.TZDateTime.from(reminder.fireAt, tz.local);
    if (!when.isAfter(tz.TZDateTime.now(tz.local))) return;
    try {
      await plugin.zonedSchedule(
        id: id,
        title: reminder.title,
        body: reminder.body,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexact,
        payload: reminder.itemId,
      );
    } catch (_) {
      // One expired or OS-rejected alarm must not abort the rest of the 90-day plan.
    }
  }
}


/// Immediate local notification for new inbox content (foreground service / live sync).
Future<void> showIncomingNotification({
  required String title,
  required String body,
  String? payload,
}) async {
  var plugin = _plugin;
  if (plugin == null) {
    await createPlatformNotificationSink();
    plugin = _plugin;
  }
  if (plugin == null) return;
  const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'syncnotes.incoming',
      '新内容',
      channelDescription: '同步到本机的新消息、笔记或文件',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      playSound: false,
    ),
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
    linux: LinuxNotificationDetails(),
  );
  final id = DateTime.now().millisecondsSinceEpoch.remainder(0x7fffffff);
  await plugin.show(id: id, title: title, body: body, notificationDetails: details, payload: payload);
}
