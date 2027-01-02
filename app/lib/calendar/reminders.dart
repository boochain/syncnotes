/// App-local reminder planner. Does not touch the device calendar.
///
/// Schedules cover about the next 90 days. Paused, cancelled and expired
/// subscriptions are skipped. The plan is pure Dart so tests can assert it
/// without firing a notification.
library;

import '../l10n/strings.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import 'billing.dart';
import 'dates.dart';
import 'model.dart';
import 'recurrence.dart';
import '../tasks/model.dart';

class LocalReminder {
  const LocalReminder({
    required this.id,
    required this.itemId,
    required this.title,
    required this.body,
    required this.fireAt,
    required this.date,
    this.role,
  });

  final String id;
  final String itemId;
  final String title;
  final String body;
  final DateTime fireAt;
  final DateTime date;
  final CalendarRole? role;
}

/// Builds local reminders for calendar items (not tasks) in the next [horizon]
/// days. [now] is injected so tests stay deterministic.
List<LocalReminder> planReminders({
  required Iterable<Item> items,
  required DateTime now,
  int horizon = 90,
}) {
  final today = dateOnly(now);
  final end = addDays(today, horizon);
  final out = <LocalReminder>[];
  for (final item in items) {
    if (item.lifecycle != Lifecycle.active) continue;
    if (!isCalendarType(item.type)) continue;
    final entry = CalendarEntry.fromItem(item);
    if (entry == null) continue;
    if (entry.role == CalendarRole.subscription) {
      final status = subscriptionStatus(entry, today);
      if (status == BillingStatus.paused ||
          status == BillingStatus.cancelled ||
          status == BillingStatus.expired) {
        continue;
      }
    }
    final offsets = <int>{
      for (final d in entry.reminders)
        if (d >= 0) d,
    };
    if (offsets.isNotEmpty) {
      final dates = _eventDates(entry, today, end, now);
      for (final date in dates) {
        for (final daysBefore in offsets) {
          final reminder = _build(entry, date, daysBefore, now);
          if (reminder != null) out.add(reminder);
        }
      }
    }
    if (entry.role == CalendarRole.subscription &&
        entry.billing?.trialEnds != null &&
        !entry.billing!.isSilent) {
      final trial = dateOnly(entry.billing!.trialEnds!);
      if (dateInRange(trial, today, end)) {
        final reminder = _build(
          entry,
          trial,
          0,
          now,
          bodyOverride: tr('试用将于当天结束', 'Trial ends today'),
          idSuffix: 'trial',
        );
        if (reminder != null) out.add(reminder);
      }
    }
  }
  out.addAll(planTaskReminders(items: items, now: now, horizon: horizon));
  out.sort((a, b) {
    final byTime = a.fireAt.compareTo(b.fireAt);
    if (byTime != 0) return byTime;
    return a.id.compareTo(b.id);
  });
  return out;
}

List<DateTime> _eventDates(CalendarEntry entry, DateTime today, DateTime end, DateTime now) {
  if (entry.role == CalendarRole.subscription) {
    final billing = entry.billing;
    final anchor = subscriptionAnchor(entry) ?? entry.startDate;
    final subEnd = subscriptionEnd(entry);
    final effectiveEnd = (subEnd != null && subEnd.isBefore(end)) ? subEnd : end;
    if (effectiveEnd.isBefore(today)) return const [];
    if (billing == null || anchor == null) {
      final start = entry.startDate;
      return start != null && dateInRange(start, today, effectiveEnd) ? [dateOnly(start)] : const [];
    }
    return billingDatesInRange(anchor: anchor, billing: billing, start: today, end: effectiveEnd);
  }
  final start = entry.startDate;
  if (start == null) return const [];
  if (entry.count?.repeatYearly == true && !entry.recur.lunar) {
    return yearlyDatesInRange(start, today, end);
  }
  return expandRecurrence(
    start: start,
    rule: entry.recur,
    rangeStart: today,
    rangeEnd: end,
    until: entry.recur.until,
  );
}

LocalReminder? _build(
  CalendarEntry entry,
  DateTime date,
  int daysBefore,
  DateTime now, {
  String? bodyOverride,
  String? idSuffix,
}) {
  final fireDay = addDays(dateOnly(date), -daysBefore);
  var hour = 9;
  var minute = 0;
  if (!entry.allDay && daysBefore == 0 && entry.startTime != null) {
    final hm = parseHm(entry.startTime);
    if (hm != null) {
      hour = hm.$1;
      minute = hm.$2;
    }
  }
  final fireAt = DateTime(fireDay.year, fireDay.month, fireDay.day, hour, minute);
  if (!fireAt.isAfter(now)) return null;
  final body = bodyOverride ?? _body(entry, date, daysBefore);
  final suffix = idSuffix ?? '${formatIsoDate(date)}@$daysBefore';
  return LocalReminder(
    id: '${entry.id}@$suffix',
    itemId: entry.id,
    title: entry.title.isEmpty ? calendarRoleLabel(entry.role) : entry.title,
    body: body,
    fireAt: fireAt,
    date: dateOnly(date),
    role: entry.role,
  );
}

String _body(CalendarEntry entry, DateTime date, int daysBefore) {
  final when = daysBefore == 0
      ? tr('就是今天', 'Today')
      : tr('还有 $daysBefore 天', 'In $daysBefore days');
  return switch (entry.role) {
    CalendarRole.subscription => daysBefore == 0
        ? tr('今天需要续费', 'Renewal due today')
        : tr('还有 $daysBefore 天后续费', 'Renewal in $daysBefore days'),
    CalendarRole.countdown => when,
    CalendarRole.important => when,
    CalendarRole.event => daysBefore == 0
        ? (entry.allDay ? tr('今天的日程', 'Scheduled for today') : tr('即将开始', 'Starting soon'))
        : tr('日程$when', 'Event ${when.toLowerCase()}'),
  };
}

/// Local reminders for open tasks that have a due time and a chosen
/// reminder offset. App-local, like calendar reminders.
List<LocalReminder> planTaskReminders({
  required Iterable<Item> items,
  required DateTime now,
  int horizon = 90,
}) {
  final end = addDays(now, horizon);
  final out = <LocalReminder>[];
  for (final item in items) {
    if (item.lifecycle != Lifecycle.active || !TaskRecord.isTaskItem(item)) continue;
    final task = TaskRecord.fromItem(item);
    final minutes = taskReminderMinutes(task);
    if (minutes == null || !task.isOpen || task.dueAt == null) continue;
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
    final base = task.allDay ? DateTime(due.year, due.month, due.day, 9) : due;
    final fireAt = base.subtract(Duration(minutes: minutes));
    if (!fireAt.isAfter(now) || fireAt.isAfter(end)) continue;
    final title = task.title.trim().isEmpty ? tr('任务', 'Task') : task.title.trim();
    final body = minutes == 0
        ? (task.allDay ? tr('今天截止', 'Due today') : tr('现在截止', 'Due now'))
        : minutes < 60
            ? tr('$minutes 分钟后截止', 'Due in $minutes min')
            : minutes < 1440
                ? tr('${minutes ~/ 60} 小时后截止', 'Due in ${minutes ~/ 60} hr')
                : tr('${minutes ~/ 1440} 天后截止', 'Due in ${minutes ~/ 1440} d');
    out.add(LocalReminder(
      id: '${item.id}@task',
      itemId: item.id,
      title: '${tr('任务', 'Task')} $title',
      body: body,
      fireAt: fireAt,
      date: dateOnly(due),
    ));
  }
  return out;
}
