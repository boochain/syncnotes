/// Same-currency subscription totals. No automatic FX conversion.
library;

import 'dates.dart';
import 'model.dart';
import 'recurrence.dart';

class CurrencyTotal {
  const CurrencyTotal({
    required this.currency,
    required this.thisMonthDue,
    required this.monthlyAverage,
    required this.yearlyAverage,
    required this.count,
  });

  final String currency;
  final double thisMonthDue;
  final double monthlyAverage;
  final double yearlyAverage;
  final int count;
}

DateTime? subscriptionAnchor(CalendarEntry entry) {
  return entry.billing?.lastPaid ?? entry.startDate;
}

DateTime? subscriptionNextCharge(CalendarEntry entry, DateTime today) {
  final billing = entry.billing;
  final anchor = subscriptionAnchor(entry);
  if (billing == null || anchor == null) return null;
  if (billing.status == BillingStatus.paused ||
      billing.status == BillingStatus.cancelled ||
      billing.status == BillingStatus.expired) {
    return null;
  }
  final end = subscriptionEnd(entry);
  final day = dateOnly(today);
  if (end != null && end.isBefore(day)) return null;
  final paidToday = billing.lastPaid != null && sameDay(billing.lastPaid!, day);
  final next = nextBillingDate(
    anchor: anchor,
    billing: billing,
    from: day,
    inclusive: !paidToday,
  );
  if (next != null && end != null && next.isAfter(end)) return null;
  return next;
}

/// The day a subscription really ends, or null for an open-ended one.
///
/// New subscriptions are written with `end_date == start_date`, which only
/// means "no end chosen". An end counts only when it lies after the start.
DateTime? subscriptionEnd(CalendarEntry entry) {
  final end = entry.endDate;
  if (end == null) return null;
  final start = entry.startDate;
  if (start != null && !dateOnly(end).isAfter(dateOnly(start))) return null;
  return dateOnly(end);
}

BillingStatus subscriptionStatus(CalendarEntry entry, DateTime today) {
  final billing = entry.billing;
  if (billing == null) return BillingStatus.active;
  final day = dateOnly(today);
  DateTime? effectiveCharge = subscriptionNextCharge(entry, day);
  // For manual (non-auto-renew) subscriptions, compute the first unpaid cycle
  // due date after `lastPaid` (or `startDate` if never marked paid) so past-due
  // manual subscriptions accurately enter `BillingStatus.pending` ("待续").
  if (!billing.autoRenew && billing.status == BillingStatus.active) {
    final DateTime? unpaidDue = billing.lastPaid != null
        ? nextBillingDate(
            anchor: billing.lastPaid!,
            billing: billing,
            from: billing.lastPaid!,
            inclusive: false,
          )
        : (entry.startDate != null ? dateOnly(entry.startDate!) : null);
    if (unpaidDue != null && unpaidDue.isBefore(day)) {
      effectiveCharge = unpaidDue;
    }
  }
  return derivedBillingStatus(
    billing: billing,
    startDate: entry.startDate,
    endDate: subscriptionEnd(entry),
    today: day,
    nextCharge: effectiveCharge,
  );
}

/// Subscriptions that still contribute to 本月应付 / 月均 / 年均.
bool countsTowardTotals(CalendarEntry entry, DateTime today) {
  if (entry.role != CalendarRole.subscription) return false;
  final status = subscriptionStatus(entry, today);
  return status == BillingStatus.active || status == BillingStatus.trial || status == BillingStatus.pending;
}

/// Monthly equivalent of a paid amount on [cycle].
double monthlyEquivalent({
  required double amount,
  required BillingCycle cycle,
  int interval = 1,
  IntervalUnit unit = IntervalUnit.month,
}) {
  final n = interval <= 0 ? 1 : interval;
  return switch (cycle) {
    BillingCycle.weekly => amount * (52 / 12) / n,
    BillingCycle.monthly => amount / n,
    BillingCycle.quarterly => amount / (3 * n),
    BillingCycle.yearly => amount / (12 * n),
    BillingCycle.once => 0,
    BillingCycle.custom => switch (unit) {
        IntervalUnit.day => amount * (365.25 / 12) / n,
        IntervalUnit.week => amount * (52 / 12) / n,
        IntervalUnit.month => amount / n,
        IntervalUnit.year => amount / (12 * n),
      },
  };
}

List<CurrencyTotal> subscriptionTotals(Iterable<CalendarEntry> entries, DateTime today) {
  final day = dateOnly(today);
  final monthStart = startOfMonth(day);
  final monthEnd = endOfMonth(day);
  final buckets = <String, _Acc>{};
  for (final entry in entries) {
    if (entry.role != CalendarRole.subscription) continue;
    if (!countsTowardTotals(entry, day)) continue;
    final billing = entry.billing;
    if (billing == null) continue;
    final amount = billing.amount;
    if (amount == null) continue; // free-type allowed; omitted from money totals
    final currency = (billing.currency == null || billing.currency!.isEmpty) ? '—' : billing.currency!;
    final acc = buckets.putIfAbsent(currency, _Acc.new);
    acc.count++;
    final monthly = monthlyEquivalent(
      amount: amount,
      cycle: billing.cycle,
      interval: billing.interval,
      unit: billing.intervalUnit,
    );
    acc.monthly += monthly;
    acc.yearly += monthly * 12;
    final anchor = subscriptionAnchor(entry);
    if (anchor != null) {
      final end = subscriptionEnd(entry);
      final effectiveEnd = (end != null && end.isBefore(monthEnd)) ? end : monthEnd;
      if (!effectiveEnd.isBefore(monthStart)) {
        final dates = billingDatesInRange(
          anchor: anchor,
          billing: billing,
          start: monthStart,
          end: effectiveEnd,
        );
        acc.thisMonth += amount * dates.length;
      }
    }
  }
  final keys = buckets.keys.toList()..sort();
  return [
    for (final k in keys)
      CurrencyTotal(
        currency: k,
        thisMonthDue: buckets[k]!.thisMonth,
        monthlyAverage: buckets[k]!.monthly,
        yearlyAverage: buckets[k]!.yearly,
        count: buckets[k]!.count,
      ),
  ];
}

class _Acc {
  double thisMonth = 0;
  double monthly = 0;
  double yearly = 0;
  int count = 0;
}

String formatMoney(double amount, String currency) {
  final body = _formatAmount(amount);
  if (currency == '—') return body;
  return '$currency $body';
}

String _formatAmount(double amount) {
  if (amount == amount.roundToDouble()) return amount.toStringAsFixed(0);
  return amount.toStringAsFixed(2);
}
