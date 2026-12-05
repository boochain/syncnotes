/// Next dates, billing cycles, and occurrence expansion for calendar items.
library;

import 'dates.dart';
import 'lunar.dart';
import 'model.dart';

/// Next billing date after [from] (exclusive unless [from] equals an exact
/// cycle date and [inclusive] is true). End-of-month dates clamp.
///
/// Subscriptions with cycle [BillingCycle.once] return [anchor] when it is
/// still on or after [from], otherwise null.
DateTime? nextBillingDate({
  required DateTime anchor,
  required BillingInfo billing,
  required DateTime from,
  bool inclusive = true,
}) {
  if (billing.cycle == BillingCycle.once) {
    final a = dateOnly(anchor);
    final f = dateOnly(from);
    if (inclusive ? !a.isBefore(f) : a.isAfter(f)) return a;
    return null;
  }
  var cursor = dateOnly(anchor);
  final start = dateOnly(from);
  const guard = 2400;
  var hops = 0;
  while (inclusive ? cursor.isBefore(start) : !cursor.isAfter(start)) {
    cursor = _advanceBilling(cursor, billing);
    hops++;
    if (hops > guard) return null;
  }
  return cursor;
}

DateTime _advanceBilling(DateTime d, BillingInfo billing) {
  return switch (billing.cycle) {
    BillingCycle.weekly => d.add(Duration(days: 7 * _n(billing.interval))),
    BillingCycle.monthly => addCalendarMonths(d, _n(billing.interval)),
    BillingCycle.quarterly => addCalendarMonths(d, 3 * _n(billing.interval)),
    BillingCycle.yearly => addCalendarYears(d, _n(billing.interval)),
    BillingCycle.custom => addInterval(d, _n(billing.interval), billing.intervalUnit),
    BillingCycle.once => d,
  };
}

int _n(int interval) => interval <= 0 ? 1 : interval;

/// All billing dates in [start]–[end] inclusive, starting from last paid or
/// the subscription start date.
List<DateTime> billingDatesInRange({
  required DateTime anchor,
  required BillingInfo billing,
  required DateTime start,
  required DateTime end,
}) {
  final rangeStart = dateOnly(start);
  final rangeEnd = dateOnly(end);
  final out = <DateTime>[];
  if (billing.cycle == BillingCycle.once) {
    final a = dateOnly(anchor);
    if (dateInRange(a, rangeStart, rangeEnd)) out.add(a);
    return out;
  }
  var cursor = dateOnly(anchor);
  const guard = 2400;
  var hops = 0;
  while (cursor.isBefore(rangeStart)) {
    cursor = _advanceBilling(cursor, billing);
    hops++;
    if (hops > guard) return out;
  }
  hops = 0;
  while (!cursor.isAfter(rangeEnd)) {
    out.add(cursor);
    final next = _advanceBilling(cursor, billing);
    if (!next.isAfter(cursor)) break;
    cursor = next;
    hops++;
    if (hops > guard) break;
  }
  return out;
}

/// Display status after applying "non-auto-renew past due → 待续".
BillingStatus derivedBillingStatus({
  required BillingInfo billing,
  DateTime? startDate,
  DateTime? endDate,
  required DateTime today,
  DateTime? nextCharge,
}) {
  if (billing.status == BillingStatus.paused ||
      billing.status == BillingStatus.cancelled ||
      billing.status == BillingStatus.expired) {
    return billing.status;
  }
  final day = dateOnly(today);
  if (endDate != null && dateOnly(endDate).isBefore(day)) {
    return BillingStatus.expired;
  }
  if (billing.status == BillingStatus.trial) {
    if (billing.trialEnds != null && dateOnly(billing.trialEnds!).isBefore(day)) {
      return billing.autoRenew ? BillingStatus.active : BillingStatus.pending;
    }
    return BillingStatus.trial;
  }
  if (!billing.autoRenew) {
    if (nextCharge != null && dateOnly(nextCharge).isBefore(day)) {
      return BillingStatus.pending;
    }
    if (nextCharge == null && startDate != null && dateOnly(startDate).isBefore(day)) {
      return BillingStatus.pending;
    }
  }
  return billing.status;
}

/// Recurring or single dates for ordinary events / important days / countdowns
/// (not subscription billing, which uses [billingDatesInRange]).
List<DateTime> expandRecurrence({
  required DateTime start,
  required RecurRule rule,
  required DateTime rangeStart,
  required DateTime rangeEnd,
  DateTime? until,
}) {
  final first = dateOnly(start);
  final from = dateOnly(rangeStart);
  final to = dateOnly(rangeEnd);
  final cap = until != null ? dateOnly(until) : rule.until;
  final last = cap != null && cap.isBefore(to) ? cap : to;
  if (rule.freq == RecurFreq.none) {
    return dateInRange(first, from, last) ? [first] : const [];
  }
  final out = <DateTime>[];
  var cursor = first;
  const guard = 2400;
  var hops = 0;
  while (cursor.isBefore(from)) {
    cursor = _advanceRecur(cursor, rule);
    hops++;
    if (hops > guard || !cursor.isAfter(first) && hops > 1) return out;
  }
  hops = 0;
  while (!cursor.isAfter(last)) {
    if (!cursor.isBefore(from)) out.add(cursor);
    final next = _advanceRecur(cursor, rule);
    if (!next.isAfter(cursor)) break;
    cursor = next;
    hops++;
    if (hops > guard) break;
  }
  return out;
}

DateTime _advanceRecur(DateTime d, RecurRule rule) {
  final n = _n(rule.interval);
  if (rule.lunar && rule.freq == RecurFreq.yearly) {
    final lunar = lunarOf(d);
    if (lunar == null) return addCalendarYears(d, n);
    var cursor = d;
    for (var i = 0; i < n; i++) {
      final next = nextLunarDate(month: lunar.month, day: lunar.day, leap: lunar.leap, after: cursor);
      if (next == null) return addCalendarYears(cursor, 1);
      cursor = next;
    }
    return cursor;
  }
  return switch (rule.freq) {
    RecurFreq.none => d,
    RecurFreq.daily => d.add(Duration(days: n)),
    RecurFreq.weekly => d.add(Duration(days: 7 * n)),
    RecurFreq.monthly => addCalendarMonths(d, n),
    RecurFreq.yearly => addCalendarYears(d, n),
  };
}

/// Next annual occurrence on or after [from], clamping Feb 29 to Feb 28.
DateTime nextAnniversary(DateTime original, DateTime from) {
  final day = dateOnly(from);
  var candidate = DateTime(day.year, original.month, 1);
  final last = daysInMonth(candidate.year, original.month);
  candidate = DateTime(candidate.year, original.month, original.day < last ? original.day : last);
  if (candidate.isBefore(day)) {
    final y = day.year + 1;
    final lastNext = daysInMonth(y, original.month);
    candidate = DateTime(y, original.month, original.day < lastNext ? original.day : lastNext);
  }
  return candidate;
}

DateTime? yearlyOccurrenceInRange(DateTime original, DateTime start, DateTime end) {
  final from = dateOnly(start);
  final to = dateOnly(end);
  var cursor = nextAnniversary(original, from);
  if (!cursor.isAfter(to) && !cursor.isBefore(from)) return cursor;
  // Also include a previous anniversary if the range starts mid-year earlier.
  if (from.year != to.year) {
    final earlier = nextAnniversary(original, DateTime(from.year, 1, 1));
    if (dateInRange(earlier, from, to)) return earlier;
    final later = nextAnniversary(original, DateTime(to.year, 1, 1));
    if (dateInRange(later, from, to)) return later;
  }
  return dateInRange(cursor, from, to) ? cursor : null;
}

/// All yearly occurrences in a (possibly multi-year) range.
List<DateTime> yearlyDatesInRange(DateTime original, DateTime start, DateTime end) {
  final from = dateOnly(start);
  final to = dateOnly(end);
  final out = <DateTime>[];
  var cursor = nextAnniversary(original, from);
  const guard = 400;
  var hops = 0;
  while (!cursor.isAfter(to)) {
    if (!cursor.isBefore(from)) out.add(cursor);
    final y = cursor.year + 1;
    final last = daysInMonth(y, original.month);
    final next = DateTime(y, original.month, original.day < last ? original.day : last);
    if (!next.isAfter(cursor)) break;
    cursor = next;
    hops++;
    if (hops > guard) break;
  }
  return out;
}
