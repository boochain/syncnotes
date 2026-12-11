import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/lunar.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/recurrence.dart';

void main() {
  test('monthly and yearly rules stay on the anchor day after a short month', () {
    final monthly = expandRecurrence(
      start: DateTime(2026, 1, 31),
      rule: const RecurRule(freq: RecurFreq.monthly),
      rangeStart: DateTime(2026, 1, 1),
      rangeEnd: DateTime(2026, 5, 31),
    );
    expect(monthly, [
      DateTime(2026, 1, 31),
      DateTime(2026, 2, 28),
      DateTime(2026, 3, 31),
      DateTime(2026, 4, 30),
      DateTime(2026, 5, 31),
    ]);
    final leapDay = expandRecurrence(
      start: DateTime(2024, 2, 29),
      rule: const RecurRule(freq: RecurFreq.yearly),
      rangeStart: DateTime(2024, 1, 1),
      rangeEnd: DateTime(2028, 12, 31),
    );
    expect(leapDay.last, DateTime(2028, 2, 29));
    expect(leapDay[1], DateTime(2025, 2, 28));

    final bill = billingDatesInRange(
      anchor: DateTime(2026, 1, 31),
      billing: const BillingInfo(cycle: BillingCycle.monthly),
      start: DateTime(2026, 3, 1),
      end: DateTime(2026, 3, 31),
    );
    expect(bill, [DateTime(2026, 3, 31)]);
    expect(
      nextBillingDate(anchor: DateTime(2026, 1, 31), billing: const BillingInfo(), from: DateTime(2026, 3, 1)),
      DateTime(2026, 3, 31),
    );
  });

  test('a daily rule that started years ago still appears', () {
    final hits = expandRecurrence(
      start: DateTime(2012, 1, 1),
      rule: const RecurRule(freq: RecurFreq.daily),
      rangeStart: DateTime(2026, 12, 1),
      rangeEnd: DateTime(2026, 12, 7),
    );
    expect(hits, hasLength(7));
    expect(hits.first, DateTime(2026, 12, 1));
    final bills = billingDatesInRange(
      anchor: DateTime(2010, 1, 1),
      billing: const BillingInfo(cycle: BillingCycle.custom, intervalUnit: IntervalUnit.day),
      start: DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 3),
    );
    expect(bills, hasLength(3));
  });

  test('nextLunarDate matches a day-by-day search', () {
    // Brute force over every day for two decades, for dates every year has.
    for (final (month, day) in [(1, 1), (8, 15), (11, 20), (12, 8), (12, 23)]) {
      var after = DateTime(2005, 1, 1);
      while (after.isBefore(DateTime(2025, 1, 1))) {
        DateTime? expected;
        for (var d = DateTime(after.year, after.month, after.day + 1);; d = DateTime(d.year, d.month, d.day + 1)) {
          final l = lunarOf(d)!;
          if (l.month == month && l.day == day && !l.leap) {
            expected = d;
            break;
          }
        }
        expect(nextLunarDate(month: month, day: day, leap: false, after: after), expected,
            reason: 'lunar $month/$day after $after');
        after = DateTime(after.year, after.month, after.day + 23);
      }
    }
  });

  test('lunar birthdays in a leap month or on day 30 still happen every year', () {
    // 2023 has a leap second month (闰二月).
    DateTime? leapBirthday;
    for (var d = DateTime(2023, 3, 1); d.isBefore(DateTime(2023, 6, 1)); d = DateTime(d.year, d.month, d.day + 1)) {
      final l = lunarOf(d)!;
      if (l.leap && l.month == 2 && l.day == 5) leapBirthday = d;
    }
    expect(leapBirthday, isNotNull);
    final hits = expandRecurrence(
      start: leapBirthday!,
      rule: const RecurRule(freq: RecurFreq.yearly, lunar: true),
      rangeStart: DateTime(2023, 1, 1),
      rangeEnd: DateTime(2027, 12, 31),
    );
    expect(hits, hasLength(5));
    for (final hit in hits.skip(1)) {
      final l = lunarOf(hit)!;
      expect((l.month, l.day), (2, 5));
    }

    // Find a 30-day lunar month whose next-year counterpart is short.
    DateTime? thirtieth;
    for (var d = DateTime(2020, 1, 1); thirtieth == null; d = DateTime(d.year, d.month, d.day + 1)) {
      final l = lunarOf(d)!;
      if (l.day == 30 && !l.leap && solarForLunarYear(l.year + 1, l.month, 30) != null) {
        final next = solarForLunarYear(l.year + 1, l.month, 30)!;
        if (lunarOf(next)!.day == 29) thirtieth = d;
      }
    }
    final yearly = expandRecurrence(
      start: thirtieth,
      rule: const RecurRule(freq: RecurFreq.yearly, lunar: true),
      rangeStart: thirtieth,
      rangeEnd: DateTime(thirtieth.year + 3, 12, 31),
    );
    expect(lunarOf(yearly[1])!.day, 29, reason: 'short month uses its last day');
    final back = yearly.skip(2).map((d) => lunarOf(d)!.day);
    expect(back.any((day) => day == 30), isTrue, reason: 'later long months return to 三十');
  });

  test('day intervals count calendar days', () {
    expect(addInterval(DateTime(2026, 3, 7), 1, IntervalUnit.day), DateTime(2026, 3, 8));
    expect(addInterval(DateTime(2026, 10, 31), 2, IntervalUnit.week), DateTime(2026, 11, 14));
    expect(dateOnly(DateTime(2026, 3, 8, 23)), DateTime(2026, 3, 8));
  });

  test('lunarOf labels the months after a leap month correctly', () {
    String label(DateTime d) {
      final l = lunarOf(d)!;
      return '${l.monthName}${l.dayName}';
    }

    expect(label(DateTime(2025, 10, 6)), '八月十五'); // 2025 has 闰六月
    expect(label(DateTime(2023, 3, 22)), '闰二月初一');
    expect(label(DateTime(2023, 4, 20)), '三月初一');
    expect(label(DateTime(2023, 9, 29)), '八月十五');
    expect(label(DateTime(2020, 6, 21)), '五月初一'); // after 闰四月
    expect(label(DateTime(2026, 2, 17)), '正月初一');
  });

  test('month grids stay on midnight across a DST change (run with TZ=America/New_York)', () {
    for (final month in [DateTime(2026, 3), DateTime(2026, 11), DateTime(2026, 10)]) {
      final grid = monthGrid(month);
      for (var i = 1; i < grid.length; i++) {
        expect(grid[i].hour, 0, reason: '${grid[i]}');
        expect(grid[i], DateTime(grid[0].year, grid[0].month, grid[0].day + i));
      }
    }
    expect(addDays(DateTime(2026, 11, 1, 9, 30), 1), DateTime(2026, 11, 2, 9, 30));
  });
}
