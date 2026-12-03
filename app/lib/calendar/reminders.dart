/// App-local reminder planner. Does not touch the device calendar.
///
/// Schedules cover about the next 90 days. Paused, cancelled and expired
/// subscriptions are skipped. The plan is pure Dart so tests can assert it
/// without firing a notification.
library;

import '../sync/inbox.dart';
import '../sync/models.dart';
import 'billing.dart';
import 'dates.dart';
import 'model.dart';
import 'recurrence.dart';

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
  final end = today.add(Duration(days: horizon));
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
    final offsets = entry.reminders.isEmpty ? const <int>[0] : entry.reminders;
    final dates = _eventDates(entry, today, end, now);
    for (final date in dates) {
      for (final daysBefore in offsets) {
        final reminder = _build(entry, date, daysBefore, now);
        if (reminder != null) out.add(reminder);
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
          bodyOverride: '试用将于当天结束',
          idSuffix: 'trial',
        );
        if (reminder != null) out.add(reminder);
      }
    }
  }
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
    if (billing == null || anchor == null) {
      final start = entry.startDate;
      return start != null && dateInRange(start, today, end) ? [dateOnly(start)] : const [];
    }
    return billingDatesInRange(anchor: anchor, billing: billing, start: today, end: end);
  }
  final start = entry.startDate;
  if (start == null) return const [];
  if (entry.count?.repeatYearly == true) {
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
  final fireDay = dateOnly(date).subtract(Duration(days: daysBefore));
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
  final when = daysBefore == 0 ? '就是今天' : '还有 $daysBefore 天';
  return switch (entry.role) {
    CalendarRole.subscription => daysBefore == 0 ? '今天需要续费' : '$when后续费',
    CalendarRole.countdown => when,
    CalendarRole.important => when,
    CalendarRole.event => daysBefore == 0
        ? (entry.allDay ? '今天的日程' : '即将开始')
        : '日程$when',
  };
}
