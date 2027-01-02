import 'scheduler.dart';

/// Web, Wasm and environments without dart:io do not post OS notifications.
/// The in-app「即将提醒」list still uses [planReminders].
Future<NotificationSink?> createPlatformNotificationSink({
  void Function(String itemId)? onTap,
}) async =>
    null;


/// No-op on web.
Future<void> showIncomingNotification({
  required String title,
  required String body,
  String? payload,
}) async {}
