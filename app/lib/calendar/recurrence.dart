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
  final first = dateOnly(anchor);
  final start = dateOnly(from);
  final step = _billingStepDays(billing);
  var k = _startIndex(first, start, step);
  const guard = 2400;
  for (var hops = 0; hops <= guard; hops++, k++) {
    final cursor = _billingAt(first, billing, k);
    if (inclusive ? !cursor.isBefore(start) : cursor.isAfter(start)) return cursor;
  }
  return null;
}

/// The [k]-th billing date, always measured from [first] so a 31st or Feb 29
/// anchor does not drift to the 28th after one short month.
DateTime _billingAt(DateTime first, BillingInfo billing, int k) {
  final n = _n(billing.interval);
  return switch (billing.cycle) {
    BillingCycle.weekly => DateTime(first.year, first.month, first.day + 7 * n * k),
    BillingCycle.monthly => addCalendarMonths(first, n * k),
    BillingCycle.quarterly => addCalendarMonths(first, 3 * n * k),
    BillingCycle.yearly => addCalendarYears(first, n * k),
    BillingCycle.custom => switch (billing.intervalUnit) {
        IntervalUnit.day => DateTime(first.year, first.month, first.day + n * k),
        IntervalUnit.week => DateTime(first.year, first.month, first.day + 7 * n * k),
        IntervalUnit.month => addCalendarMonths(first, n * k),
        IntervalUnit.year => addCalendarYears(first, n * k),
      },
    BillingCycle.once => first,
  };
}

double _billingStepDays(BillingInfo billing) {
  final n = _n(billing.interval);
  return switch (billing.cycle) {
    BillingCycle.weekly => 7.0 * n,
    BillingCycle.monthly => 31.0 * n,
    BillingCycle.quarterly => 92.0 * n,
    BillingCycle.yearly => 366.0 * n,
    BillingCycle.custom => switch (billing.intervalUnit) {
        IntervalUnit.day => 1.0 * n,
        IntervalUnit.week => 7.0 * n,
        IntervalUnit.month => 31.0 * n,
        IntervalUnit.year => 366.0 * n,
      },
    BillingCycle.once => 1,
  };
}

/// A step index at or before the first occurrence on/after [from], so old
/// daily rules do not exhaust the hop guard. [maxStepDays] must be at least
/// the longest real step; then step k lies no later than k * maxStepDays.
int _startIndex(DateTime first, DateTime from, double maxStepDays) {
  final days = DateTime.utc(from.year, from.month, from.day)
      .difference(DateTime.utc(first.year, first.month, first.day))
      .inDays;
  if (days <= 0 || maxStepDays <= 0) return 0;
  final k = (days / maxStepDays).floor() - 1;
  return k < 0 ? 0 : k;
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
  final first = dateOnly(anchor);
  var k = _startIndex(first, rangeStart, _billingStepDays(billing));
  const guard = 2400;
  for (var hops = 0; hops <= guard; hops++, k++) {
    final cursor = _billingAt(first, billing, k);
    if (cursor.isAfter(rangeEnd)) break;
    if (!cursor.isBefore(rangeStart)) out.add(cursor);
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
  final lunar = rule.lunar && rule.freq == RecurFreq.yearly ? lunarOf(first) : null;
  var k = _startIndex(first, from, _recurStepDays(rule));
  const guard = 2400;
  DateTime? previous;
  for (var hops = 0; hops <= guard; hops++, k++) {
    final cursor = _recurAt(first, rule, k, lunar);
    if (cursor == null || cursor.isAfter(last)) break;
    if (previous != null && !cursor.isAfter(previous)) break;
    previous = cursor;
    if (!cursor.isBefore(from)) out.add(cursor);
  }
  return out;
}

/// The [k]-th occurrence, measured from [first] every time. Stepping from the
/// previous hit made a 31st-of-the-month rule stick to the 28th after
/// February, and a lunar 三十 rule drift to 廿九.
DateTime? _recurAt(DateTime first, RecurRule rule, int k, LunarDate? lunar) {
  final n = _n(rule.interval);
  if (rule.lunar && rule.freq == RecurFreq.yearly) {
    if (lunar == null) return addCalendarYears(first, n * k);
    return solarForLunarYear(lunar.year + n * k, lunar.month, lunar.day, leap: lunar.leap);
  }
  return switch (rule.freq) {
    RecurFreq.none => k == 0 ? first : null,
    RecurFreq.daily => DateTime(first.year, first.month, first.day + n * k),
    RecurFreq.weekly => DateTime(first.year, first.month, first.day + 7 * n * k),
    RecurFreq.monthly => addCalendarMonths(first, n * k),
    RecurFreq.yearly => addCalendarYears(first, n * k),
  };
}

double _recurStepDays(RecurRule rule) {
  final n = _n(rule.interval);
  if (rule.lunar && rule.freq == RecurFreq.yearly) return 385.0 * n;
  return switch (rule.freq) {
    RecurFreq.none => 0,
    RecurFreq.daily => 1.0 * n,
    RecurFreq.weekly => 7.0 * n,
    RecurFreq.monthly => 31.0 * n,
    RecurFreq.yearly => 366.0 * n,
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
