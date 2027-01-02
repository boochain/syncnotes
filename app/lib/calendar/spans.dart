/// Continuous bars for the month grid: a subscription's active period or a
/// multi-day event drawn as one strip across day cells, like Google Calendar.
///
/// Pure logic only. The pipeline is
/// [barSpansInRange] -> [packLanes] -> [splitRows] -> [hiddenPerDay].
library;

import '../sync/inbox.dart';
import '../sync/models.dart';
import 'billing.dart';
import 'dates.dart';
import 'model.dart';
import 'occurrences.dart';
import 'recurrence.dart';

/// One bar: an item's period, before it is placed on a grid.
class BarSpan {
  const BarSpan({
    required this.key,
    required this.itemId,
    required this.title,
    required this.role,
    required this.start,
    required this.end,
    this.subtitle,
    this.color,
    this.billingDays = const [],
    this.muted = false,
    this.entry,
  });

  /// Unique per bar (a recurring event has one bar per repeat).
  final String key;
  final String itemId;
  final String title;
  final CalendarRole role;
  final DateTime start;

  /// Inclusive last day, or null while the span is open-ended.
  final DateTime? end;
  final String? subtitle;
  final String? color;

  /// Days a charge lands on, inside the span. Drawn as a dot on the bar.
  final List<DateTime> billingDays;

  /// Paused, cancelled, expired or lapsed: drawn faded.
  final bool muted;
  final CalendarEntry? entry;

  bool get isSubscription => role == CalendarRole.subscription;

  bool coversDay(DateTime day) {
    final d = dateOnly(day);
    return !d.isBefore(start) && (end == null || !d.isAfter(end!));
  }

  String get label => subtitle == null ? title : '$title · $subtitle';
}

/// Whether the month grid should draw [entry] as a bar instead of per-day dots.
bool isBarEntry(CalendarEntry entry) {
  if (entry.startDate == null) return false;
  if (entry.role == CalendarRole.subscription) return true;
  if (entry.count?.repeatYearly == true) return false;
  return entrySpanDays(entry) > 0;
}

/// First and last active day of a subscription.
///
/// * start: `start_date`.
/// * end: a real `end_date` (after the start). One-time purchases are one day.
/// * paused / cancelled / expired / lapsed subscriptions with no end stop where
///   the last payment (or the start) runs out: one billing cycle after it.
/// * everything else is open-ended and runs on through the visible range.
({DateTime start, DateTime? end})? subscriptionSpan(CalendarEntry entry, DateTime today) {
  final start = entry.startDate;
  if (start == null) return null;
  final first = dateOnly(start);
  final billing = entry.billing;
  var end = subscriptionEnd(entry);
  if (end == null && billing != null) {
    if (billing.cycle == BillingCycle.once) {
      end = first;
    } else {
      final status = subscriptionStatus(entry, today);
      final lapsed = status == BillingStatus.paused ||
          status == BillingStatus.cancelled ||
          status == BillingStatus.expired ||
          status == BillingStatus.pending;
      if (lapsed) end = _paidThrough(entry, billing);
    }
  }
  if (end != null && end.isBefore(first)) end = first;
  return (start: first, end: end);
}

DateTime _paidThrough(CalendarEntry entry, BillingInfo billing) {
  final anchor = dateOnly(subscriptionAnchor(entry) ?? entry.startDate!);
  final next = nextBillingDate(anchor: anchor, billing: billing, from: anchor, inclusive: false);
  return next == null ? anchor : addDays(next, -1);
}

/// Bars that touch [from]–[to] (inclusive dates), unordered.
List<BarSpan> barSpansInRange({
  required Iterable<Item> items,
  required DateTime from,
  required DateTime to,
  DateTime? today,
}) {
  final lo = dateOnly(from);
  final hi = dateOnly(to);
  final now = today ?? DateTime.now();
  final out = <BarSpan>[];
  for (final item in items) {
    if (item.lifecycle != Lifecycle.active) continue;
    if (!isCalendarType(item.type)) continue;
    final entry = CalendarEntry.fromItem(item);
    if (entry == null || !isBarEntry(entry)) continue;
    if (entry.role == CalendarRole.subscription) {
      final span = subscriptionSpan(entry, now);
      if (span == null) continue;
      if (span.start.isAfter(hi)) continue;
      if (span.end != null && span.end!.isBefore(lo)) continue;
      final billing = entry.billing;
      final dots = <DateTime>[];
      if (billing != null) {
        final anchor = subscriptionAnchor(entry) ?? span.start;
        for (final d in billingDatesInRange(anchor: anchor, billing: billing, start: lo, end: hi)) {
          if (d.isBefore(span.start)) continue;
          if (span.end != null && d.isAfter(span.end!)) continue;
          dots.add(d);
        }
      }
      final amount = billing?.amount;
      out.add(BarSpan(
        key: entry.id,
        itemId: entry.id,
        title: entry.title.isEmpty ? calendarRoleLabel(entry.role) : entry.title,
        role: entry.role,
        start: span.start,
        end: span.end,
        subtitle: amount == null ? null : formatMoney(amount, billing?.currency ?? '—'),
        color: entry.color,
        billingDays: dots,
        muted: billing != null && _faded(subscriptionStatus(entry, now)),
        entry: entry,
      ));
      continue;
    }
    final days = entrySpanDays(entry);
    for (final d in entryDatesFor(entry, addDays(lo, -days), hi, now)) {
      final start = dateOnly(d);
      final end = addDays(start, days);
      if (end.isBefore(lo) || start.isAfter(hi)) continue;
      out.add(BarSpan(
        key: '${entry.id}@${formatIsoDate(start)}',
        itemId: entry.id,
        title: entry.title.isEmpty ? calendarRoleLabel(entry.role) : entry.title,
        role: entry.role,
        start: start,
        end: end,
        color: entry.color,
        entry: entry,
      ));
    }
  }
  return out;
}

bool _faded(BillingStatus s) =>
    s == BillingStatus.paused ||
    s == BillingStatus.cancelled ||
    s == BillingStatus.expired ||
    s == BillingStatus.pending;

/// A span with its lane and its (clipped) day indexes on a grid.
class PlacedSpan {
  const PlacedSpan({
    required this.span,
    required this.lane,
    required this.startIdx,
    required this.endIdx,
    required this.continuesBefore,
    required this.continuesAfter,
  });

  final BarSpan span;
  final int lane;

  /// Inclusive grid indexes, clipped to the grid.
  final int startIdx;
  final int endIdx;

  /// The span began before the grid / runs past it.
  final bool continuesBefore;
  final bool continuesAfter;
}

/// Greedy interval packing: spans sorted by true start (then longer first),
/// each takes the lowest lane that is free. The lane is shared by every row,
/// so a bar never changes height when it wraps to the next week.
List<PlacedSpan> packLanes(
  Iterable<BarSpan> spans, {
  required DateTime gridStart,
  required int dayCount,
}) {
  final first = dateOnly(gridStart);
  final items = <({BarSpan span, int s, int e})>[];
  for (final span in spans) {
    final s = daysBetween(first, span.start);
    final e = span.end == null ? dayCount - 1 : daysBetween(first, span.end!);
    if (e < 0 || s > dayCount - 1 || e < s) continue;
    items.add((span: span, s: s, e: e));
  }
  items.sort((a, b) {
    final byStart = a.s.compareTo(b.s);
    if (byStart != 0) return byStart;
    // Spans that began before the grid keep their order by true start.
    final byTrue = a.span.start.compareTo(b.span.start);
    if (byTrue != 0) return byTrue;
    final byLen = b.e.compareTo(a.e);
    if (byLen != 0) return byLen;
    final byTitle = a.span.title.compareTo(b.span.title);
    if (byTitle != 0) return byTitle;
    return a.span.key.compareTo(b.span.key);
  });
  // Clamp after sorting so "began before the grid" compares by true start.
  final laneEnds = <int>[];
  final out = <PlacedSpan>[];
  for (final it in items) {
    final s = it.s < 0 ? 0 : it.s;
    final e = it.e > dayCount - 1 ? dayCount - 1 : it.e;
    var lane = laneEnds.indexWhere((end) => end < s);
    if (lane < 0) {
      lane = laneEnds.length;
      laneEnds.add(e);
    } else {
      laneEnds[lane] = e;
    }
    out.add(PlacedSpan(
      span: it.span,
      lane: lane,
      startIdx: s,
      endIdx: e,
      continuesBefore: it.s < 0,
      continuesAfter: it.span.end == null || it.e > dayCount - 1,
    ));
  }
  return out;
}

/// The piece of a bar inside one week row.
class RowSegment {
  const RowSegment({
    required this.placed,
    required this.row,
    required this.startCol,
    required this.endCol,
    required this.continuesBefore,
    required this.continuesAfter,
    required this.billingCols,
  });

  final PlacedSpan placed;
  final int row;
  final int startCol;
  final int endCol;

  /// This piece is cut flat on the left / right and continues in the
  /// previous / next row (or off the grid).
  final bool continuesBefore;
  final bool continuesAfter;
  final List<int> billingCols;

  BarSpan get span => placed.span;
  int get lane => placed.lane;
  int get length => endCol - startCol + 1;
}

/// Cuts every placed span at week boundaries. A span that fits one week gives
/// one segment; a 10-day span gives at most two or three.
List<RowSegment> splitRows(List<PlacedSpan> placed, {required DateTime gridStart, int cols = 7}) {
  final first = dateOnly(gridStart);
  final out = <RowSegment>[];
  for (final p in placed) {
    final firstRow = p.startIdx ~/ cols;
    final lastRow = p.endIdx ~/ cols;
    final dots = [for (final d in p.span.billingDays) daysBetween(first, d)];
    for (var r = firstRow; r <= lastRow; r++) {
      final lo = r == firstRow ? p.startIdx : r * cols;
      final hi = r == lastRow ? p.endIdx : r * cols + cols - 1;
      out.add(RowSegment(
        placed: p,
        row: r,
        startCol: lo - r * cols,
        endCol: hi - r * cols,
        continuesBefore: r > firstRow || p.continuesBefore,
        continuesAfter: r < lastRow || p.continuesAfter,
        billingCols: [
          for (final i in dots)
            if (i >= lo && i <= hi) i - r * cols,
        ],
      ));
    }
  }
  return out;
}

/// For every grid day, how many spans sit in a lane at or beyond
/// [visibleLanes] and so have no room to draw ("+N").
List<int> hiddenPerDay(List<PlacedSpan> placed, {required int visibleLanes, required int dayCount}) {
  final out = List<int>.filled(dayCount, 0);
  for (final p in placed) {
    if (p.lane < visibleLanes) continue;
    for (var i = p.startIdx; i <= p.endIdx; i++) {
      out[i]++;
    }
  }
  return out;
}

/// Per grid day, how many lanes (from the top) the visible bars occupy.
List<int> usedLanesPerDay(List<PlacedSpan> placed, {required int visibleLanes, required int dayCount}) {
  final out = List<int>.filled(dayCount, 0);
  for (final p in placed) {
    if (p.lane >= visibleLanes) continue;
    for (var i = p.startIdx; i <= p.endIdx; i++) {
      if (out[i] < p.lane + 1) out[i] = p.lane + 1;
    }
  }
  return out;
}
