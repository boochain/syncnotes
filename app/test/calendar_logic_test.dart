import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/billing.dart';
import 'package:syncnotes/calendar/countdown.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/lunar.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/occurrences.dart';
import 'package:syncnotes/calendar/recurrence.dart';
import 'package:syncnotes/calendar/reminders.dart';
import 'package:syncnotes/calendar/scheduler.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/tasks/model.dart';

Item calendarItem({
  required String id,
  required String title,
  required CalendarRole role,
  String? start,
  String? end,
  bool allDay = true,
  String? startTime,
  String? endTime,
  bool pinned = false,
  List<int> reminders = const [0, 1, 7],
  RecurRule recur = const RecurRule(),
  BillingInfo? billing,
  CountInfo? count,
  Lifecycle lifecycle = Lifecycle.active,
  String? color,
}) {
  final entry = CalendarEntry(
    id: id,
    title: title,
    role: role,
    allDay: allDay,
    startDate: parseIsoDate(start),
    endDate: parseIsoDate(end),
    startTime: startTime,
    endTime: endTime,
    pinned: pinned,
    reminders: reminders,
    recur: recur,
    billing: billing,
    count: count,
    color: color,
  );
  return Item(
    id: id,
    type: calendarItemType,
    revision: 1,
    lifecycle: lifecycle,
    payload: {'title': title, ...entry.toPayload()},
  );
}

void main() {
  group('dates', () {
    test('weeks start on Monday', () {
      // 2026-12-04 is a Friday.
      expect(formatIsoDate(startOfWeek(DateTime(2026, 12, 4))), '2026-11-30');
      expect(formatIsoDate(endOfWeek(DateTime(2026, 12, 4))), '2026-12-06');
      expect(startOfWeek(DateTime(2026, 11, 30)).weekday, DateTime.monday);
      expect(monthGrid(DateTime(2026, 12, 1)).length, 42);
      expect(
        formatIsoDate(monthGrid(DateTime(2026, 12, 1)).first),
        '2026-11-30',
      );
    });

    test('all-day dates parse as Gregorian strings, not timestamps', () {
      expect(parseIsoDate('2026-02-28'), DateTime(2026, 2, 28));
      expect(parseIsoDate('2026-02-29'), isNull);
      expect(parseIsoDate('not-a-date'), isNull);
      expect(formatIsoDate(DateTime(2026, 1, 5)), '2026-01-05');
    });

    test('end-of-month clamp: Jan 31 plus one month is Feb 28/29', () {
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2026, 1, 31), 1)),
        '2026-02-28',
      );
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2024, 1, 31), 1)),
        '2024-02-29',
      );
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2026, 3, 31), 1)),
        '2026-04-30',
      );
      expect(
        formatIsoDate(addCalendarYears(DateTime(2024, 2, 29), 1)),
        '2025-02-28',
      );
    });

    test('negative months cross the year boundary once', () {
      // Month view "previous" from January must land in December, not two years back.
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2026, 1, 15), -1)),
        '2025-12-15',
      );
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2026, 1, 31), -1)),
        '2025-12-31',
      );
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2026, 3, 31), -1)),
        '2026-02-28',
      );
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2026, 1, 4), -2)),
        '2025-11-04',
      );
      expect(
        formatIsoDate(addCalendarYears(DateTime(2024, 2, 29), -1)),
        '2023-02-28',
      );
      expect(
        formatIsoDate(addCalendarMonths(DateTime(2026, 12, 4), -1)),
        '2026-11-04',
      );
    });
  });

  group('billing', () {
    test(
      'next billing date adds the cycle and clamps the end of the month',
      () {
        final monthly = const BillingInfo(cycle: BillingCycle.monthly);
        expect(
          formatIsoDate(
            nextBillingDate(
              anchor: DateTime(2026, 1, 31),
              billing: monthly,
              from: DateTime(2026, 2, 1),
            )!,
          ),
          '2026-02-28',
        );
        expect(
          formatIsoDate(
            nextBillingDate(
              anchor: DateTime(2026, 12, 1),
              billing: const BillingInfo(cycle: BillingCycle.quarterly),
              from: DateTime(2026, 12, 1),
            )!,
          ),
          '2026-12-01',
        );
        expect(
          formatIsoDate(
            nextBillingDate(
              anchor: DateTime(2026, 12, 1),
              billing: const BillingInfo(cycle: BillingCycle.quarterly),
              from: DateTime(2026, 12, 2),
            )!,
          ),
          '2027-03-01',
        );
        expect(
          formatIsoDate(
            nextBillingDate(
              anchor: DateTime(2026, 1, 5),
              billing: const BillingInfo(
                cycle: BillingCycle.custom,
                interval: 10,
                intervalUnit: IntervalUnit.day,
              ),
              from: DateTime(2026, 1, 6),
            )!,
          ),
          '2026-01-15',
        );
        expect(
          nextBillingDate(
            anchor: DateTime(2026, 1, 1),
            billing: const BillingInfo(cycle: BillingCycle.once),
            from: DateTime(2026, 1, 2),
          ),
          isNull,
        );
      },
    );

    test('non-auto-renew past due becomes 待续; pause is silent', () {
      final today = DateTime(2026, 12, 4);
      final pending = derivedBillingStatus(
        billing: const BillingInfo(
          autoRenew: false,
          status: BillingStatus.active,
        ),
        startDate: DateTime(2026, 11, 1),
        today: today,
        nextCharge: DateTime(2026, 12, 1),
      );
      expect(pending, BillingStatus.pending);
      expect(billingStatusLabel(pending), '待续');

      final paused = derivedBillingStatus(
        billing: const BillingInfo(
          status: BillingStatus.paused,
          autoRenew: true,
        ),
        startDate: DateTime(2026, 1, 1),
        today: today,
        nextCharge: DateTime(2026, 11, 1),
      );
      expect(paused, BillingStatus.paused);
    });

    test(
      'totals group by currency and skip paused or cancelled subscriptions',
      () {
        final today = DateTime(2026, 12, 4);
        final entries = [
          CalendarEntry.fromItem(
            calendarItem(
              id: 'cny-a',
              title: 'A',
              role: CalendarRole.subscription,
              start: '2026-12-01',
              billing: const BillingInfo(
                amount: 30,
                currency: 'CNY',
                cycle: BillingCycle.monthly,
              ),
            ),
          )!,
          CalendarEntry.fromItem(
            calendarItem(
              id: 'cny-b',
              title: 'B',
              role: CalendarRole.subscription,
              start: '2026-11-20',
              billing: const BillingInfo(
                amount: 12,
                currency: 'CNY',
                cycle: BillingCycle.yearly,
                lastPaid: null,
              ),
            ),
          )!,
          CalendarEntry.fromItem(
            calendarItem(
              id: 'usd',
              title: 'U',
              role: CalendarRole.subscription,
              start: '2026-12-10',
              billing: const BillingInfo(
                amount: 9,
                currency: 'USD',
                cycle: BillingCycle.monthly,
              ),
            ),
          )!,
          CalendarEntry.fromItem(
            calendarItem(
              id: 'paused',
              title: 'P',
              role: CalendarRole.subscription,
              start: '2026-12-01',
              billing: const BillingInfo(
                amount: 100,
                currency: 'CNY',
                cycle: BillingCycle.monthly,
                status: BillingStatus.paused,
              ),
            ),
          )!,
        ];
        final totals = subscriptionTotals(entries, today);
        expect(totals.map((t) => t.currency).toList(), ['CNY', 'USD']);
        final cny = totals.firstWhere((t) => t.currency == 'CNY');
        // 30 this month (Dec 1), plus yearly 12 whose next charge from Nov 20 is
        // 2026-11-20 then 2027-11-20 — so 12 is not due this month.
        expect(cny.thisMonthDue, 30);
        expect(cny.monthlyAverage, closeTo(30 + 12 / 12, 0.0001));
        expect(cny.count, 2);
        final usd = totals.firstWhere((t) => t.currency == 'USD');
        expect(usd.thisMonthDue, 9);
        expect(usd.count, 1);
      },
    );
  });

  group('countdown', () {
    test('future, today and past copy, plus yearly age', () {
      final today = DateTime(2026, 12, 4);
      final future = CalendarEntry(
        id: 'f',
        title: '旅行',
        role: CalendarRole.countdown,
        startDate: DateTime(2026, 12, 14),
        count: const CountInfo(),
      );
      expect(countDisplay(future, today)!.label, '还有 10 天');

      final now = CalendarEntry(
        id: 'n',
        title: '今天',
        role: CalendarRole.countdown,
        startDate: DateTime(2026, 12, 4),
      );
      expect(countDisplay(now, today)!.label, '就是今天');

      final past = CalendarEntry(
        id: 'p',
        title: '过去',
        role: CalendarRole.countdown,
        startDate: DateTime(2026, 12, 1),
      );
      expect(countDisplay(past, today)!.label, '已经 3 天');

      final birthday = CalendarEntry(
        id: 'b',
        title: '生日',
        role: CalendarRole.important,
        startDate: DateTime(2000, 12, 10),
        count: const CountInfo(repeatYearly: true, showAge: true),
      );
      final d = countDisplay(birthday, today)!;
      expect(d.label, '还有 6 天');
      expect(d.age, 26);
    });

    test('liveCountdown adapts units automatically across months, days, hours, minutes, seconds', () {
      final base = DateTime(2026, 12, 24, 12, 0, 0);

      // >= 1 month: 月 天 时 分 秒
      final monthsOut = CalendarEntry(
        id: 'm1',
        title: '上线里程碑',
        role: CalendarRole.event,
        allDay: false,
        startDate: DateTime(2027, 2, 28),
        startTime: '15:30',
        count: const CountInfo(enabled: true, mode: CountMode.countdown),
      );
      final lm = liveCountdown(monthsOut, base)!;
      expect(lm.isPast, isFalse);
      expect(lm.totalMonths, 2);
      expect(lm.days, 4);
      expect(lm.hours, 3);
      expect(lm.minutes, 30);
      expect(lm.units.map((u) => u.label).toList(), ['月', '天', '时', '分', '秒']);

      // < 1 month, >= 1 day: 天 时 分 秒
      final daysOut = CalendarEntry(
        id: 'd1',
        title: '周会',
        role: CalendarRole.event,
        allDay: false,
        startDate: DateTime(2026, 12, 27),
        startTime: '14:05',
        count: const CountInfo(enabled: true, mode: CountMode.countdown),
      );
      final ld = liveCountdown(daysOut, base)!;
      expect(ld.units.map((u) => u.label).toList(), ['天', '时', '分', '秒']);
      expect(ld.days, 3);
      expect(ld.hours, 2);
      expect(ld.minutes, 5);

      // < 1 day, >= 1 hour: 时 分 秒
      final hoursOut = CalendarEntry(
        id: 'h1',
        title: '发版',
        role: CalendarRole.event,
        allDay: false,
        startDate: DateTime(2026, 12, 24),
        startTime: '16:20',
        count: const CountInfo(enabled: true, mode: CountMode.countdown),
      );
      final lh = liveCountdown(hoursOut, base)!;
      expect(lh.units.map((u) => u.label).toList(), ['时', '分', '秒']);
      expect(lh.hours, 4);
      expect(lh.minutes, 20);

      // < 1 hour, >= 1 minute: 分 秒
      final minsOut = CalendarEntry(
        id: 'min1',
        title: '面试',
        role: CalendarRole.event,
        allDay: false,
        startDate: DateTime(2026, 12, 24),
        startTime: '12:15',
        count: const CountInfo(enabled: true, mode: CountMode.countdown),
      );
      final lmin = liveCountdown(minsOut, base)!;
      expect(lmin.units.map((u) => u.label).toList(), ['分', '秒']);
      expect(lmin.minutes, 15);

      // < 1 minute: 秒
      final secsOut = CalendarEntry(
        id: 's1',
        title: '开抢',
        role: CalendarRole.event,
        allDay: false,
        startDate: DateTime(2026, 12, 24),
        startTime: '12:01',
        count: const CountInfo(enabled: true, mode: CountMode.countdown),
      );
      final ls = liveCountdown(secsOut, DateTime(2026, 12, 24, 12, 0, 25))!;
      expect(ls.units.map((u) => u.label).toList(), ['秒']);
      expect(ls.seconds, 35);

      // Past event reports elapsed
      final pastEv = CalendarEntry(
        id: 'p1',
        title: '已过去',
        role: CalendarRole.event,
        allDay: false,
        startDate: DateTime(2026, 12, 24),
        startTime: '10:00',
        count: const CountInfo(enabled: true, mode: CountMode.countdown),
      );
      final lp = liveCountdown(pastEv, base)!;
      expect(lp.isPast, isTrue);
      expect(lp.statusLabel, '已过');
      expect(lp.units.map((u) => u.label).toList(), ['时', '分', '秒']);
    });
  });

  group('lunar', () {
    test('known Spring Festival dates and month-cell labels', () {
      expect(lunarOf(DateTime(2024, 2, 10))?.cellLabel, '正月');
      expect(lunarOf(DateTime(2025, 1, 29))?.cellLabel, '正月');
      expect(lunarOf(DateTime(2026, 2, 17))?.cellLabel, '正月');
      expect(lunarOf(DateTime(2024, 2, 11))?.dayName, '初二');
      // 2026-12-04 should be in range and have a compact day label, not a month name
      // unless it is 初一.
      final dec = lunarOf(DateTime(2026, 12, 4));
      expect(dec, isNotNull);
      expect(dec!.year, greaterThanOrEqualTo(2026));
      expect(lunarOf(DateTime(1899, 1, 1)), isNull);
    });
  });

  group('occurrences', () {
    test('month view lists events, renewals, pins and read-only tasks', () {
      final today = DateTime(2026, 12, 4);
      final items = [
        calendarItem(
          id: 'meet',
          title: '评审',
          role: CalendarRole.event,
          start: '2026-12-04',
          allDay: false,
          startTime: '14:00',
          endTime: '15:00',
        ),
        calendarItem(
          id: 'sub',
          title: '流媒体',
          role: CalendarRole.subscription,
          start: '2026-11-04',
          billing: const BillingInfo(
            cycle: BillingCycle.monthly,
            amount: 18,
            currency: 'CNY',
          ),
        ),
        calendarItem(
          id: 'bday',
          title: '生日',
          role: CalendarRole.important,
          start: '2000-12-04',
          pinned: true,
          recur: const RecurRule(freq: RecurFreq.yearly),
          count: const CountInfo(repeatYearly: true, showAge: true),
        ),
        Item(
          id: 'task-1',
          type: 'task',
          revision: 1,
          payload: TaskRecord(
            id: 'task-1',
            title: '交报告',
            dueAt: DateTime(2026, 12, 4, 18, 0).millisecondsSinceEpoch,
            allDay: false,
          ).toPayload(),
        ),
        calendarItem(
          id: 'trashed',
          title: '已删',
          role: CalendarRole.event,
          start: '2026-12-04',
          lifecycle: Lifecycle.trashed,
        ),
      ];
      final day = occurrencesOnDay(items: items, day: today, today: today);
      expect(
        day.map((o) => o.title).toList(),
        containsAll(['评审', '流媒体', '生日', '交报告']),
      );
      expect(day.where((o) => o.title == '已删'), isEmpty);
      expect(day.where((o) => o.title == '交报告').single.isTask, isTrue);
      expect(day.where((o) => o.title == '交报告').single.startTime, '18:00');
      expect(day.where((o) => o.title == '生日').single.showsPin, isTrue);
      expect(day.where((o) => o.title == '流媒体').single.subtitle, 'CNY 18');

      final totals = subscriptionTotals(
        items
            .where((i) => i.type == calendarItemType)
            .map(CalendarEntry.fromItem)
            .whereType<CalendarEntry>(),
        today,
      );
      expect(totals.single.thisMonthDue, 18);
      // Tasks never enter subscription totals.
    });

    test(
      'upcoming strip: subscriptions in 7 days, countdowns in 14, not tasks',
      () {
        final today = DateTime(2026, 12, 4);
        final items = [
          calendarItem(
            id: 'soon',
            title: '即将续费',
            role: CalendarRole.subscription,
            start: '2026-11-10',
            billing: const BillingInfo(
              cycle: BillingCycle.monthly,
              amount: 10,
              currency: 'CNY',
            ),
          ),
          calendarItem(
            id: 'trip',
            title: '出发',
            role: CalendarRole.countdown,
            start: '2026-12-16',
          ),
          calendarItem(
            id: 'paused',
            title: '已暂停',
            role: CalendarRole.subscription,
            start: '2026-12-05',
            billing: const BillingInfo(
              cycle: BillingCycle.monthly,
              amount: 99,
              currency: 'CNY',
              status: BillingStatus.paused,
            ),
          ),
          Item(
            id: 't',
            type: 'task',
            revision: 1,
            payload: TaskRecord(
              id: 't',
              title: '不进预告',
              dueAt: DateTime(2026, 12, 5).millisecondsSinceEpoch,
            ).toPayload(),
          ),
        ];
        final strip = upcomingStrip(items: items, today: today);
        expect(strip.map((o) => o.title).toList(), ['即将续费', '出发']);
        expect(strip.first.subtitle, contains('续费'));
        expect(strip.last.subtitle, '还有 12 天');
      },
    );
  });

  group('reminders', () {
    test(
      'plans the next 90 days, skips paused subscriptions and past fire times',
      () {
        final now = DateTime(2026, 12, 4, 8, 0);
        final items = [
          calendarItem(
            id: 'meet',
            title: '评审',
            role: CalendarRole.event,
            start: '2026-12-11',
            allDay: false,
            startTime: '14:30',
            reminders: const [0, 1, 7],
          ),
          calendarItem(
            id: 'paused',
            title: '已暂停',
            role: CalendarRole.subscription,
            start: '2026-12-05',
            reminders: const [0, 1],
            billing: const BillingInfo(
              status: BillingStatus.paused,
              cycle: BillingCycle.monthly,
            ),
          ),
          calendarItem(
            id: 'today',
            title: '今早已过',
            role: CalendarRole.event,
            start: '2026-12-04',
            allDay: false,
            startTime: '07:00',
            reminders: const [0],
          ),
        ];
        final plan = planReminders(items: items, now: now);
        expect(plan.where((r) => r.itemId == 'paused'), isEmpty);
        expect(plan.where((r) => r.itemId == 'today'), isEmpty);
        final meet = plan.where((r) => r.itemId == 'meet').toList();
        expect(meet.map((r) => r.fireAt).toList(), [
          DateTime(2026, 12, 4, 9, 0), // 7 days before, all-day default 09:00
          DateTime(2026, 12, 10, 9, 0), // 1 day before
          DateTime(2026, 12, 11, 14, 30), // day-of at start time
        ]);
      },
    );

    test('scheduler writes the plan into a memory sink', () async {
      final now = DateTime(2026, 12, 4, 8, 0);
      final sink = MemoryNotificationSink();
      final scheduler = ReminderScheduler(sink: sink, now: () => now);
      await scheduler.reschedule([
        calendarItem(
          id: 'c',
          title: '倒数',
          role: CalendarRole.countdown,
          start: '2026-12-06',
          reminders: const [1],
        ),
      ]);
      expect(sink.scheduled, hasLength(1));
      expect(sink.scheduled.single.fireAt, DateTime(2026, 12, 5, 9, 0));
      expect(sink.scheduled.single.body, '还有 1 天');
    });
  });

  test(
    'payload keeps role, billing and unknown keys on a round trip through Item',
    () {
      final item = Item(
        id: 'x',
        type: calendarItemType,
        revision: 3,
        payload: {
          'title': '网盘',
          'schema': 1,
          'role': 'subscription',
          'all_day': true,
          'start_date': '2026-01-31',
          'timezone': 'Asia/Shanghai',
          'billing': {
            'cycle': 'monthly',
            'interval': 1,
            'interval_unit': 'month',
            'auto_renew': true,
            'amount': 18,
            'currency': 'CNY',
            'status': 'active',
          },
          'custom_flag': true,
        },
      );
      final entry = CalendarEntry.fromItem(item)!;
      expect(entry.role, CalendarRole.subscription);
      expect(entry.billing!.amount, 18);
      final payload = {...item.payload, ...entry.toPayload()};
      expect(payload['custom_flag'], isTrue);
      expect(payload['timezone'], 'Asia/Shanghai');
      expect(payload['role'], 'subscription');
    },
  );
}
