import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminders.dart';
import 'scheduler.dart';

bool _initializedTz = false;
FlutterLocalNotificationsPlugin? _plugin;

/// Posts app-local notifications. Never talks to the system calendar.
/// Android uses inexact alarms and does not request SCHEDULE_EXACT_ALARM.
Future<NotificationSink?> createPlatformNotificationSink({
  void Function(String itemId)? onTap,
}) async {
  if (kIsWeb) return null;
  if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return null;
  try {
    if (!_initializedTz) {
      tzdata.initializeTimeZones();
      try {
        tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
      } catch (_) {}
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
        appUserModelId: 'com.frec86.syncnotes',
        guid: '7e9b2c41-6a10-4e3f-9c5d-00c0ffee0001',
      ),
    );
    await plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final id = response.payload;
        if (id != null && id.isNotEmpty) onTap?.call(id);
      },
    );
    final android = plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    _plugin = plugin;
    return _PluginSink(plugin);
  } catch (_) {
    return null;
  }
}

class _PluginSink implements NotificationSink {
  _PluginSink(this.plugin);

  final FlutterLocalNotificationsPlugin plugin;

  @override
  Future<void> cancelAll() async {
    await plugin.cancelAll();
  }

  @override
  Future<void> schedule(LocalReminder reminder) async {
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
    // flutter_local_notifications has no scheduler on Linux (zonedSchedule
    // throws UnimplementedError); skip instead of leaking an unhandled
    // exception on every reschedule. Known gap: no OS-scheduled reminders.
    if (defaultTargetPlatform == TargetPlatform.linux) return;
    await plugin.zonedSchedule(
      id: id,
      title: reminder.title,
      body: reminder.body,
      scheduledDate: when,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexact,
      payload: reminder.itemId,
    );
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
