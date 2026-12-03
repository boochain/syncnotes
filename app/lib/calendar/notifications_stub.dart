import 'scheduler.dart';

/// Web, Wasm and environments without dart:io do not post OS notifications.
/// The in-app「即将提醒」list still uses [planReminders].
Future<NotificationSink?> createPlatformNotificationSink({
  void Function(String itemId)? onTap,
}) async =>
    null;
