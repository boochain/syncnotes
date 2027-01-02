/// Occurrences visible on the calendar, including a read-only task overlay.
library;

import '../l10n/strings.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import 'billing.dart';
import 'countdown.dart';
import 'dates.dart';
import 'model.dart';
import 'recurrence.dart';

enum OccurrenceSource { calendar, task }

class CalendarOccurrence {
  const CalendarOccurrence({
    required this.id,
    required this.itemId,
    required this.title,
    required this.date,
    required this.source,
    this.role,
    this.endDate,
    this.allDay = true,
    this.startTime,
    this.endTime,
    this.color,
    this.pinned = false,
    this.subtitle,
    this.task,
    this.entry,
  });

  /// Stable id for this occurrence (item + date).
  final String id;
  final String itemId;
  final String title;
  final DateTime date;
  final DateTime? endDate;
  final bool allDay;
  final String? startTime;
  final String? endTime;
  final OccurrenceSource source;
  final CalendarRole? role;
  final String? color;
  final bool pinned;
  final String? subtitle;
  final TaskRecord? task;
  final CalendarEntry? entry;

  bool get isTask => source == OccurrenceSource.task;

  bool get showsPin =>
      pinned || role == CalendarRole.important || (role == CalendarRole.countdown && pinned);
}

/// Collects calendar events, renewals, important days, countdowns and
/// read-only tasks that fall in [start]–[end] (inclusive dates).
List<CalendarOccurrence> occurrencesInRange({
  required Iterable<Item> items,
  required DateTime start,
  required DateTime end,
  DateTime? today,
  bool includeTasks = true,
}) {
  final from = dateOnly(start);
  final to = dateOnly(end);
  final now = today ?? DateTime.now();
  final out = <CalendarOccurrence>[];
  for (final item in items) {
    if (item.lifecycle != Lifecycle.active) continue;
    if (isCalendarType(item.type)) {
      final entry = CalendarEntry.fromItem(item);
      if (entry != null) out.addAll(_fromEntry(entry, from, to, now));
      continue;
    }
    if (includeTasks && TaskRecord.isTaskItem(item)) {
      out.addAll(_fromTask(TaskRecord.fromItem(item), item, from, to));
    }
  }
  out.sort(_compare);
  return out;
}

List<CalendarOccurrence> occurrencesOnDay({
  required Iterable<Item> items,
  required DateTime day,
  DateTime? today,
  bool includeTasks = true,
}) {
  final d = dateOnly(day);
  return occurrencesInRange(items: items, start: d, end: d, today: today, includeTasks: includeTasks);
}

List<CalendarOccurrence> _fromEntry(CalendarEntry entry, DateTime from, DateTime to, DateTime today) {
  final span = entrySpanDays(entry);
  // Look back by the event's length so a multi-day event that started before
  // the range still paints the days inside it (a trip from Nov 28 to Dec 3 in
  // December's grid, or today's view in the middle of a trip).
  final dates = entryDatesFor(entry, addDays(from, -span), to, today);
  if (dates.isEmpty) return const [];
  final out = <CalendarOccurrence>[];
  for (final date in dates) {
    final end = span <= 0 ? date : addDays(date, span);
    // Multi-day timed or all-day events: also paint days after the start if they overlap the range.
    var cursor = date;
    final last = end;
    while (!cursor.isAfter(last) && !cursor.isAfter(to)) {
      if (!cursor.isBefore(from)) {
        out.add(_occurrence(entry, cursor, end, today: today));
      }
      cursor = addDays(cursor, 1);
    }
  }
  return out;
}

/// Extra days a single occurrence covers. A subscription's end date closes the
/// whole subscription, it does not stretch each billing day.
int entrySpanDays(CalendarEntry entry) {
  if (entry.role == CalendarRole.subscription) return 0;
  if (entry.startDate == null || entry.endDate == null) return 0;
  final span = daysBetween(entry.startDate!, entry.endDate!);
  return span < 0 ? 0 : span;
}

/// Start dates of [entry] (recurrence or billing days) between [from] and [to].
List<DateTime> entryDatesFor(CalendarEntry entry, DateTime from, DateTime to, DateTime today) {
  final start = entry.startDate;
  if (start == null) return const [];
  if (entry.role == CalendarRole.subscription) {
    final status = subscriptionStatus(entry, today);
    if (status == BillingStatus.paused ||
        status == BillingStatus.cancelled ||
        status == BillingStatus.expired) {
      return const [];
    }
    final subEnd = subscriptionEnd(entry);
    final effectiveTo = (subEnd != null && subEnd.isBefore(to)) ? subEnd : to;
    if (effectiveTo.isBefore(from)) return const [];
    final billing = entry.billing;
    if (billing == null) {
      return dateInRange(start, from, effectiveTo) ? [dateOnly(start)] : const [];
    }
    final anchor = subscriptionAnchor(entry) ?? start;
    return billingDatesInRange(anchor: anchor, billing: billing, start: from, end: effectiveTo);
  }
  if (entry.count?.repeatYearly == true && !entry.recur.lunar) {
    return yearlyDatesInRange(start, from, to);
  }
  final effectiveRule = (entry.count?.repeatYearly == true &&
          entry.recur.lunar &&
          entry.recur.freq == RecurFreq.none)
      ? RecurRule(
          freq: RecurFreq.yearly,
          interval: entry.recur.interval,
          until: entry.recur.until,
          lunar: true,
        )
      : entry.recur;
  return expandRecurrence(
    start: start,
    rule: effectiveRule,
    rangeStart: from,
    rangeEnd: to,
    until: effectiveRule.until,
  );
}

/// One occurrence of [entry] on [date], for callers outside this library.
CalendarOccurrence occurrenceForEntry(
  CalendarEntry entry,
  DateTime date,
  DateTime end, {
  DateTime? today,
  String? subtitle,
}) {
  final o = _occurrence(entry, date, end, today: today);
  return subtitle == null ? o : o.copyWithSubtitle(subtitle);
}

CalendarOccurrence _occurrence(CalendarEntry entry, DateTime date, DateTime end, {DateTime? today}) {
  String? subtitle;
  if (entry.role == CalendarRole.subscription) {
    final amount = entry.billing?.amount;
    final currency = entry.billing?.currency;
    if (amount != null) {
      subtitle = formatMoney(amount, currency ?? '—');
    }
  } else if (entry.role == CalendarRole.countdown || entry.role == CalendarRole.important) {
    subtitle = countDisplay(entry, today ?? date)?.label;
  }
  return CalendarOccurrence(
    id: '${entry.id}@${formatIsoDate(date)}',
    itemId: entry.id,
    title: entry.title.isEmpty ? calendarRoleLabel(entry.role) : entry.title,
    date: dateOnly(date),
    endDate: end,
    allDay: entry.allDay,
    startTime: entry.allDay ? null : entry.startTime,
    endTime: entry.allDay ? null : entry.endTime,
    source: OccurrenceSource.calendar,
    role: entry.role,
    color: entry.color,
    pinned: entry.pinned || entry.role == CalendarRole.important,
    subtitle: subtitle,
    entry: entry,
  );
}

List<CalendarOccurrence> _fromTask(TaskRecord task, Item item, DateTime from, DateTime to) {
  if (task.isCancelled) return const [];
  final dates = <DateTime>{};
  void add(DateTime? d) {
    if (d != null && dateInRange(d, from, to)) dates.add(dateOnly(d));
  }

  add(_millisToDate(task.startAt));
  add(_millisToDate(task.dueAt));
  add(parseIsoDate(task.extra['start_date'] as String?));
  add(parseIsoDate(task.extra['due_date'] as String?));
  add(parseIsoDate(task.extra['end_date'] as String?));
  // Also accept draft keys left at the payload root via extra.
  if (dates.isEmpty) return const [];
  final time = task.allDay ? null : _hmFromMillis(task.dueAt ?? task.startAt);
  final statusNote = task.isDone ? tr('已完成', 'Done') : tr('任务', 'Task');
  return [
    for (final d in dates)
      CalendarOccurrence(
        id: '${task.id}@${formatIsoDate(d)}',
        itemId: task.id,
        title: task.title.isEmpty ? tr('任务', 'Task') : task.title,
        date: d,
        allDay: task.allDay,
        startTime: time,
        source: OccurrenceSource.task,
        color: 'task',
        task: task,
        subtitle: task.allDay ? statusNote : (time == null ? statusNote : '$statusNote $time'),
      ),
  ];
}

DateTime? _millisToDate(int? millis) {
  if (millis == null || millis <= 0) return null;
  return dateOnly(DateTime.fromMillisecondsSinceEpoch(millis));
}

String? _hmFromMillis(int? millis) {
  if (millis == null || millis <= 0) return null;
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return formatHm(d.hour, d.minute);
}

int _compare(CalendarOccurrence a, CalendarOccurrence b) {
  final byDate = a.date.compareTo(b.date);
  if (byDate != 0) return byDate;
  if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
  final at = a.startTime ?? '';
  final bt = b.startTime ?? '';
  final byTime = at.compareTo(bt);
  if (byTime != 0) return byTime;
  if (a.isTask != b.isTask) return a.isTask ? 1 : -1;
  return a.title.compareTo(b.title);
}

/// Subscriptions due to bill within 7 days, countdowns (and important days)
/// within 14 days — for the upcoming strip.
List<CalendarOccurrence> upcomingStrip({
  required Iterable<Item> items,
  required DateTime today,
}) {
  final day = dateOnly(today);
  final out = <CalendarOccurrence>[];
  for (final item in items) {
    if (item.lifecycle != Lifecycle.active) continue;
    if (!isCalendarType(item.type)) continue;
    final entry = CalendarEntry.fromItem(item);
    if (entry == null) continue;
    if (entry.role == CalendarRole.subscription) {
      final status = subscriptionStatus(entry, day);
      if (status == BillingStatus.paused ||
          status == BillingStatus.cancelled ||
          status == BillingStatus.expired) {
        continue;
      }
      final next = subscriptionNextCharge(entry, day);
      if (next == null) continue;
      final days = daysBetween(day, next);
      if (days >= 0 && days <= 7) {
        out.add(_occurrence(entry, next, next).copyWithSubtitle(
          days == 0 ? tr('今天续费', 'Due today') : tr('$days 天后续费', 'Due in ${days}d'),
        ));
      }
    } else if (entry.role == CalendarRole.countdown || entry.role == CalendarRole.important) {
      final display = countDisplay(entry, day);
      if (display == null) continue;
      final days = daysBetween(day, display.target);
      if (days >= 0 && days <= 14) {
        out.add(_occurrence(entry, display.target, display.target).copyWithSubtitle(display.label));
      }
    }
  }
  out.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    return a.title.compareTo(b.title);
  });
  return out;
}

extension on CalendarOccurrence {
  CalendarOccurrence copyWithSubtitle(String subtitle) => CalendarOccurrence(
        id: id,
        itemId: itemId,
        title: title,
        date: date,
        endDate: endDate,
        allDay: allDay,
        startTime: startTime,
        endTime: endTime,
        source: source,
        role: role,
        color: color,
        pinned: pinned,
        subtitle: subtitle,
        task: task,
        entry: entry,
      );
}
