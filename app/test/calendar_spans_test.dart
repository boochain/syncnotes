// Run once with TZ=America/New_York as well: the DST cases only bite there.
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/billing.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/occurrences.dart';
import 'package:syncnotes/calendar/spans.dart';
import 'package:syncnotes/sync/models.dart';

BarSpan span(String key, DateTime start, DateTime? end, {List<DateTime> bills = const []}) => BarSpan(
      key: key,
      itemId: key,
      title: key,
      role: CalendarRole.subscription,
      start: start,
      end: end,
      billingDays: bills,
    );

Item subItem(
  String id, {
  required DateTime start,
  DateTime? end,
  BillingInfo billing = const BillingInfo(amount: 15, currency: 'CNY'),
}) {
  final entry = CalendarEntry(id: id, title: id, role: CalendarRole.subscription, startDate: start, endDate: end, billing: billing);
  return Item(id: id, type: calendarItemType, revision: 1, payload: {'title': id, ...entry.toPayload()});
}

Item eventItem(String id, DateTime start, DateTime end) {
  final entry = CalendarEntry(id: id, title: id, role: CalendarRole.event, startDate: start, endDate: end);
  return Item(id: id, type: calendarItemType, revision: 1, payload: {'title': id, ...entry.toPayload()});
}

void main() {
  // February 2026: the grid starts on Monday 26 January.
  final feb = monthGrid(DateTime(2026, 2));

  test('daysBetween counts calendar days across a DST change', () {
    expect(daysBetween(DateTime(2026, 3, 8), DateTime(2026, 3, 9)), 1);
    expect(daysBetween(DateTime(2026, 3, 1), DateTime(2026, 3, 15)), 14);
    expect(daysBetween(DateTime(2026, 11, 1), DateTime(2026, 11, 2)), 1);
    expect(daysBetween(DateTime(2026, 10, 31), DateTime(2026, 11, 8)), 8);
  });

  group('packLanes', () {
    test('overlapping spans take different lanes, a later one reuses a free lane', () {
      final placed = packLanes([
        span('a', DateTime(2026, 2, 2), DateTime(2026, 2, 10)),
        span('b', DateTime(2026, 2, 4), DateTime(2026, 2, 6)),
        span('c', DateTime(2026, 2, 7), DateTime(2026, 2, 9)),
        span('d', DateTime(2026, 2, 11), DateTime(2026, 2, 12)),
      ], gridStart: feb.first, dayCount: 42);
      final lane = {for (final p in placed) p.span.key: p.lane};
      expect(lane, {'a': 0, 'b': 1, 'c': 1, 'd': 0});
    });

    test('input order does not change the lanes', () {
      final spans = [
        span('x', DateTime(2026, 2, 3), DateTime(2026, 2, 20)),
        span('y', DateTime(2026, 2, 3), DateTime(2026, 2, 5)),
        span('z', DateTime(2026, 2, 4), null),
      ];
      final one = packLanes(spans, gridStart: feb.first, dayCount: 42);
      final two = packLanes(spans.reversed, gridStart: feb.first, dayCount: 42);
      expect({for (final p in one) p.span.key: p.lane}, {for (final p in two) p.span.key: p.lane});
      expect(one.map((p) => p.lane).toSet().length, 3);
    });

    test('a bar keeps its lane in every week row it crosses', () {
      final placed = packLanes([
        span('long', DateTime(2026, 2, 2), DateTime(2026, 2, 27)),
        span('short', DateTime(2026, 2, 3), DateTime(2026, 2, 4)),
      ], gridStart: feb.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: feb.first);
      final longLanes = segs.where((s) => s.span.key == 'long').map((s) => s.lane).toSet();
      expect(longLanes.length, 1);
      expect(segs.where((s) => s.span.key == 'long').length, 4);
    });

    test('spans outside the grid are dropped, clipped ones are flagged', () {
      final placed = packLanes([
        span('before', DateTime(2025, 12, 1), DateTime(2025, 12, 31)),
        span('after', DateTime(2026, 4, 1), null),
        span('in', DateTime(2026, 1, 20), DateTime(2026, 1, 28)),
        span('open', DateTime(2026, 2, 20), null),
      ], gridStart: feb.first, dayCount: 42);
      expect(placed.map((p) => p.span.key).toSet(), {'in', 'open'});
      final inn = placed.firstWhere((p) => p.span.key == 'in');
      expect(inn.continuesBefore, isTrue);
      expect(inn.startIdx, 0);
      expect(inn.endIdx, 2);
      expect(inn.continuesAfter, isFalse);
      final open = placed.firstWhere((p) => p.span.key == 'open');
      expect(open.continuesAfter, isTrue);
      expect(open.endIdx, 41);
    });
  });

  group('splitRows', () {
    test('a span inside one week is one segment with two rounded ends', () {
      final placed = packLanes([span('a', DateTime(2026, 2, 3), DateTime(2026, 2, 5))], gridStart: feb.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: feb.first);
      expect(segs, hasLength(1));
      expect((segs[0].row, segs[0].startCol, segs[0].endCol), (1, 1, 3));
      expect(segs[0].continuesBefore, isFalse);
      expect(segs[0].continuesAfter, isFalse);
    });

    test('a 10-day span is at most two segments, flat where it breaks', () {
      // Wed 4 Feb to Fri 13 Feb.
      final placed = packLanes([span('a', DateTime(2026, 2, 4), DateTime(2026, 2, 13))], gridStart: feb.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: feb.first);
      expect(segs, hasLength(2));
      expect((segs[0].row, segs[0].startCol, segs[0].endCol), (1, 2, 6));
      expect(segs[0].continuesBefore, isFalse);
      expect(segs[0].continuesAfter, isTrue);
      expect((segs[1].row, segs[1].startCol, segs[1].endCol), (2, 0, 4));
      expect(segs[1].continuesBefore, isTrue);
      expect(segs[1].continuesAfter, isFalse);
    });

    test('a span across the month boundary cuts at the week, not the month', () {
      // Wed 28 Jan to Tue 3 Feb sits in rows 0 and 1 of the February grid.
      final placed = packLanes([span('a', DateTime(2026, 1, 28), DateTime(2026, 2, 3))], gridStart: feb.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: feb.first);
      expect(segs.map((s) => (s.row, s.startCol, s.endCol)), [(0, 2, 6), (1, 0, 1)]);
    });

    test('an open-ended span runs to the last cell and shows it continues', () {
      final placed = packLanes([span('a', DateTime(2026, 2, 20), null)], gridStart: feb.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: feb.first);
      expect(segs.first.row, 3);
      expect(segs.last.row, 5);
      expect(segs.last.endCol, 6);
      expect(segs.last.continuesAfter, isTrue);
      expect(segs.first.continuesBefore, isFalse);
    });

    test('a span begun before the grid starts flat on the first row', () {
      final placed = packLanes([span('a', DateTime(2026, 1, 10), DateTime(2026, 1, 28))], gridStart: feb.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: feb.first);
      expect(segs, hasLength(1));
      expect(segs[0].continuesBefore, isTrue);
      expect(segs[0].continuesAfter, isFalse);
      expect((segs[0].startCol, segs[0].endCol), (0, 2));
    });

    test('billing days land in the right segment and column', () {
      final placed = packLanes([
        span('a', DateTime(2026, 2, 4), DateTime(2026, 2, 13), bills: [DateTime(2026, 2, 4), DateTime(2026, 2, 9), DateTime(2026, 2, 13)]),
      ], gridStart: feb.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: feb.first);
      expect(segs[0].billingCols, [2]);
      expect(segs[1].billingCols, [0, 4]);
    });

    test('DST: spring-forward week keeps one cell per calendar day', () {
      // US clocks change on Sunday 8 March 2026. Run with TZ=America/New_York.
      // The March grid starts on Monday 23 February.
      final grid = monthGrid(DateTime(2026, 3));
      final placed = packLanes([span('a', DateTime(2026, 3, 6), DateTime(2026, 3, 12))], gridStart: grid.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: grid.first);
      expect(segs.map((s) => (s.row, s.startCol, s.endCol)), [(1, 4, 6), (2, 0, 3)]);
      expect(placed.single.endIdx - placed.single.startIdx, 6);
    });

    test('DST: fall-back week and a span reaching past it', () {
      // US clocks change on Sunday 1 November 2026.
      final grid = monthGrid(DateTime(2026, 11));
      final placed = packLanes([span('a', DateTime(2026, 10, 30), DateTime(2026, 11, 4))], gridStart: grid.first, dayCount: 42);
      final segs = splitRows(placed, gridStart: grid.first);
      // Grid starts Mon 26 Oct 2026 -> 30 Oct is Friday (col 4), 1 Nov Sunday (col 6).
      expect(segs.map((s) => (s.row, s.startCol, s.endCol)), [(0, 4, 6), (1, 0, 2)]);
    });
  });

  test('hiddenPerDay counts spans in lanes that do not fit', () {
    final placed = packLanes([
      span('a', DateTime(2026, 2, 2), DateTime(2026, 2, 4)),
      span('b', DateTime(2026, 2, 2), DateTime(2026, 2, 3)),
      span('c', DateTime(2026, 2, 3), DateTime(2026, 2, 6)),
    ], gridStart: feb.first, dayCount: 42);
    final hidden = hiddenPerDay(placed, visibleLanes: 2, dayCount: 42);
    expect(hidden[7], 0); // 2 Feb: a, b
    expect(hidden[8], 1); // 3 Feb: a, b, c -> c is lane 2
    expect(hidden[9], 1); // 4 Feb: a, c is still lane 2
    expect(hidden[12], 0);
    final used = usedLanesPerDay(placed, visibleLanes: 2, dayCount: 42);
    expect(used[7], 2);
    expect(used[10], 0);
  });

  group('what an active subscription period means', () {
    final today = DateTime(2026, 2, 15);

    test('end date equal to the start date means no end chosen', () {
      final e = CalendarEntry(id: 's', title: 's', role: CalendarRole.subscription, startDate: DateTime(2026, 1, 5), endDate: DateTime(2026, 1, 5), billing: const BillingInfo());
      expect(subscriptionEnd(e), isNull);
      final sp = subscriptionSpan(e, today)!;
      expect(sp.start, DateTime(2026, 1, 5));
      expect(sp.end, isNull);
      expect(subscriptionStatus(e, today), BillingStatus.active, reason: 'a default end_date must not expire it');
    });

    test('a real end date closes the bar', () {
      final e = CalendarEntry(id: 's', title: 's', role: CalendarRole.subscription, startDate: DateTime(2026, 1, 5), endDate: DateTime(2026, 3, 4), billing: const BillingInfo());
      expect(subscriptionSpan(e, today)!.end, DateTime(2026, 3, 4));
    });

    test('a one-time purchase is a single day', () {
      final e = CalendarEntry(id: 's', title: 's', role: CalendarRole.subscription, startDate: DateTime(2026, 1, 5), billing: const BillingInfo(cycle: BillingCycle.once));
      expect(subscriptionSpan(e, today)!.end, DateTime(2026, 1, 5));
    });

    test('a cancelled subscription stops when the last paid cycle runs out', () {
      final e = CalendarEntry(
        id: 's',
        title: 's',
        role: CalendarRole.subscription,
        startDate: DateTime(2025, 6, 10),
        billing: BillingInfo(status: BillingStatus.cancelled, lastPaid: DateTime(2026, 1, 10)),
      );
      expect(subscriptionSpan(e, today)!.end, DateTime(2026, 2, 9));
    });

    test('a trial is open-ended', () {
      final e = CalendarEntry(id: 's', title: 's', role: CalendarRole.subscription, startDate: DateTime(2026, 2, 1), billing: BillingInfo(status: BillingStatus.trial, trialEnds: DateTime(2026, 2, 8)));
      expect(subscriptionSpan(e, today)!.end, isNull);
    });
  });

  group('barSpansInRange', () {
    test('a subscription is one span with a dot per billing day', () {
      final spans = barSpansInRange(
        items: [subItem('netflix', start: DateTime(2026, 1, 12))],
        from: feb.first,
        to: feb.last,
        today: DateTime(2026, 2, 15),
      );
      expect(spans, hasLength(1));
      expect(spans.single.end, isNull);
      expect(spans.single.billingDays, [DateTime(2026, 2, 12)]);
      expect(spans.single.subtitle, 'CNY 15');
    });

    test('a subscription that starts later only begins at its start date', () {
      final spans = barSpansInRange(
        items: [subItem('later', start: DateTime(2026, 2, 20))],
        from: feb.first,
        to: feb.last,
        today: DateTime(2026, 2, 15),
      );
      expect(spans.single.start, DateTime(2026, 2, 20));
      expect(spans.single.billingDays, [DateTime(2026, 2, 20)]);
    });

    test('a subscription that ended before the grid is not drawn', () {
      final spans = barSpansInRange(
        items: [subItem('old', start: DateTime(2025, 1, 12), end: DateTime(2025, 12, 12))],
        from: feb.first,
        to: feb.last,
        today: DateTime(2026, 2, 15),
      );
      expect(spans, isEmpty);
    });

    test('multi-day events become bars, single-day events do not', () {
      final spans = barSpansInRange(
        items: [
          eventItem('trip', DateTime(2026, 1, 30), DateTime(2026, 2, 4)),
          eventItem('lunch', DateTime(2026, 2, 5), DateTime(2026, 2, 5)),
        ],
        from: feb.first,
        to: feb.last,
        today: DateTime(2026, 2, 15),
      );
      expect(spans.map((s) => s.itemId), ['trip']);
      expect(spans.single.start, DateTime(2026, 1, 30));
      expect(spans.single.end, DateTime(2026, 2, 4));
    });

    test('the end date of a subscription does not paint extra days per billing day', () {
      final entry = CalendarEntry(
        id: 's',
        title: 's',
        role: CalendarRole.subscription,
        startDate: DateTime(2026, 1, 12),
        endDate: DateTime(2026, 12, 12),
        billing: const BillingInfo(),
      );
      expect(entrySpanDays(entry), 0);
    });
  });
}
