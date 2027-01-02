/// Schedules app-local notifications from [planReminders].
///
/// The planner itself is the testable source of truth. The sink may be a
/// no-op (tests, web, or when the plugin is unavailable). Call [reschedule]
/// when items change and when the app returns to the foreground. Tapping a
/// notification stores [pendingOpenId] so the calendar can open the item.
library;

import '../sync/models.dart';
import 'reminders.dart';

/// Where a planned reminder is actually posted.
abstract class NotificationSink {
  Future<void> cancelAll();
  Future<void> schedule(LocalReminder reminder);
}

/// In-memory sink used by tests and as a fallback when OS notifications are
/// not available.
class MemoryNotificationSink implements NotificationSink {
  final List<LocalReminder> scheduled = [];

  @override
  Future<void> cancelAll() async => scheduled.clear();

  @override
  Future<void> schedule(LocalReminder reminder) async => scheduled.add(reminder);
}

class ReminderScheduler {
  ReminderScheduler({
    NotificationSink? sink,
    DateTime Function()? now,
    this.horizon = 90,
  })  : sink = sink ?? MemoryNotificationSink(),
        now = now ?? DateTime.now;

  NotificationSink sink;
  final DateTime Function() now;
  final int horizon;

  List<LocalReminder> plan = const [];

  /// Item id the user last asked to open from a notification.
  String? pendingOpenId;

  /// Reminders whose [LocalReminder.fireAt] is not after [now] when the app
  /// last checked. The UI can show these as in-app notices on resume.
  List<LocalReminder> due = const [];

  void openFromNotification(String itemId) => pendingOpenId = itemId;

  String? takePendingOpen() {
    final id = pendingOpenId;
    pendingOpenId = null;
    return id;
  }

  void attachSink(NotificationSink next) {
    sink = next;
  }

  Future<List<LocalReminder>> reschedule(Iterable<Item> items) async {
    final at = now();
    plan = planReminders(items: items, now: at, horizon: horizon);
    due = [for (final r in plan) if (!r.fireAt.isAfter(at)) r];
    await sink.cancelAll();
    for (final reminder in plan) {
      try {
        await sink.schedule(reminder);
      } catch (_) {}
    }
    return plan;
  }
}

/// Shared scheduler for the signed-in session.
final calendarReminders = ReminderScheduler();
