/// Gregorian ↔ lunar conversion for 1900–2100, including yearly lunar birthdays.
library;

import 'dates.dart';

class LunarDate {
  const LunarDate({
    required this.year,
    required this.month,
    required this.day,
    required this.leap,
  });

  final int year;
  final int month;
  final int day;
  final bool leap;

  String get monthName {
    const names = ['正月', '二月', '三月', '四月', '五月', '六月', '七月', '八月', '九月', '十月', '冬月', '腊月'];
    final base = (month >= 1 && month <= 12) ? names[month - 1] : '$month月';
    return leap ? '闰$base' : base;
  }

  String get dayName {
    const prefix = ['初', '十', '廿', '卅'];
    if (day == 10) return '初十';
    if (day == 20) return '二十';
    if (day == 30) return '三十';
    return '${prefix[day ~/ 10]}${const ['日', '一', '二', '三', '四', '五', '六', '七', '八', '九'][day % 10]}';
  }

  /// Compact label for a month-grid cell: month name on the first day, else the lunar day.
  String get cellLabel => day == 1 ? monthName : dayName;
}

/// Returns a lunar date, or null when [solar] is outside 1900-01-31..2100-12-31.
LunarDate? lunarOf(DateTime solar) {
  final d = dateOnly(solar);
  if (d.isBefore(_base) || d.isAfter(_end)) return null;
  var offset = _dayIndex(d);
  var lunarYear = 1900;
  for (; lunarYear <= 2100; lunarYear++) {
    final size = _yearDays(lunarYear);
    if (offset < size) break;
    offset -= size;
  }
  if (lunarYear > 2100) return null;
  // Walk the months in order; a leap month follows the ordinary month of the
  // same number. The previous loop cleared its leap flag one month too early
  // and re-entered the leap month, so every date after a 闰月 was mislabelled.
  final leap = _leapMonth(lunarYear);
  for (var month = 1; month <= 12; month++) {
    final size = _monthDays(lunarYear, month);
    if (offset < size) return LunarDate(year: lunarYear, month: month, day: offset + 1, leap: false);
    offset -= size;
    if (leap == month) {
      final leapSize = _leapDays(lunarYear);
      if (offset < leapSize) return LunarDate(year: lunarYear, month: month, day: offset + 1, leap: true);
      offset -= leapSize;
    }
  }
  return null;
}

String? lunarCellLabel(DateTime solar) => lunarOf(solar)?.cellLabel;

/// Gregorian date of a lunar month/day in [year], or null when that day does not exist.
DateTime? solarOfLunar({
  required int year,
  required int month,
  required int day,
  bool leap = false,
}) {
  if (year < 1900 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 30) return null;
  final start = DateTime(year, 1, 1);
  final end = DateTime(year, 12, 31);
  for (var cursor = start; !cursor.isAfter(end); cursor = cursor.add(const Duration(days: 1))) {
    final lunar = lunarOf(cursor);
    if (lunar == null) continue;
    if (lunar.month == month && lunar.day == day && lunar.leap == leap) return cursor;
  }
  return null;
}

/// The next lunar anniversary strictly after [after]. See [solarForLunarYear]
/// for how a leap-month or day-30 anniversary falls back in other years.
DateTime? nextLunarDate({
  required int month,
  required int day,
  required bool leap,
  required DateTime after,
}) {
  final start = dateOnly(after);
  final from = lunarOf(start)?.year ?? (start.year < 1900 ? 1900 : 2101);
  for (var year = from - 1; year <= 2100; year++) {
    final hit = solarForLunarYear(year, month, day, leap: leap);
    if (hit != null && hit.isAfter(start)) return hit;
  }
  return null;
}

/// Gregorian date of lunar [month]/[day] in lunar year [lunarYear]
/// (1900–2100), computed directly from the table.
///
/// Anniversaries follow the usual convention: a birthday in a leap month is
/// kept in the ordinary month of years without that leap month, and day 30
/// becomes the month's last day (29) when that month is short. Without this a
/// 闰月 birthday showed up about once every 19 years and a 三十 birthday
/// skipped every short year.
DateTime? solarForLunarYear(int lunarYear, int month, int day, {bool leap = false}) {
  if (lunarYear < 1900 || lunarYear > 2100 || month < 1 || month > 12 || day < 1 || day > 30) return null;
  var offset = 0;
  for (var y = 1900; y < lunarYear; y++) {
    offset += _yearDays(y);
  }
  final leapMonth = _leapMonth(lunarYear);
  for (var m = 1; m < month; m++) {
    offset += _monthDays(lunarYear, m);
    if (leapMonth == m) offset += _leapDays(lunarYear);
  }
  int length;
  if (leap && leapMonth == month) {
    offset += _monthDays(lunarYear, month);
    length = _leapDays(lunarYear);
  } else {
    length = _monthDays(lunarYear, month);
  }
  final d = day > length ? length : day;
  final hit = DateTime(_base.year, _base.month, _base.day + offset + d - 1);
  return hit.isAfter(_end) ? null : hit;
}

/// Whole days from 1900-01-31, counted on UTC dates so a DST change in the
/// device's zone cannot shorten a day and shift every lunar date by one.
int _dayIndex(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1900, 1, 31)).inDays;

// 1900-01-31 is 农历一九〇〇年正月初一.
final _base = DateTime(1900, 1, 31);
final _end = DateTime(2100, 12, 31);

// Encoded lunar years 1900–2100, same public layout used by many Chinese calendars:
// bits 0–3 leap month, bits 4–15 month lengths, bit 16 leap-month length.
const _info = <int>[
  0x04bd8, 0x04ae0, 0x0a570, 0x054d5, 0x0d260, 0x0d950, 0x16554, 0x056a0, 0x09ad0, 0x055d2, // 1900
  0x04ae0, 0x0a5b6, 0x0a4d0, 0x0d250, 0x1d255, 0x0b540, 0x0d6a0, 0x0ada2, 0x095b0, 0x14977, // 1910
  0x04970, 0x0a4b0, 0x0b4b5, 0x06a50, 0x06d40, 0x1ab54, 0x02b60, 0x09570, 0x052f2, 0x04970, // 1920
  0x06566, 0x0d4a0, 0x0ea50, 0x06e95, 0x05ad0, 0x02b60, 0x186e3, 0x092e0, 0x1c8d7, 0x0c950, // 1930
  0x0d4a0, 0x1d8a6, 0x0b550, 0x056a0, 0x1a5b4, 0x025d0, 0x092d0, 0x0d2b2, 0x0a950, 0x0b557, // 1940
  0x06ca0, 0x0b550, 0x15355, 0x04da0, 0x0a5d0, 0x14573, 0x052d0, 0x0a9a8, 0x0e950, 0x06aa0, // 1950
  0x0aea6, 0x0ab50, 0x04b60, 0x0aae4, 0x0a570, 0x05260, 0x0f263, 0x0d950, 0x05b57, 0x056a0, // 1960
  0x096d0, 0x04dd5, 0x04ad0, 0x0a4d0, 0x0d4d4, 0x0d250, 0x0d558, 0x0b540, 0x0b5a0, 0x195a6, // 1970
  0x095b0, 0x049b0, 0x0a974, 0x0a4b0, 0x0b27a, 0x06a50, 0x06d40, 0x0af46, 0x0ab60, 0x09570, // 1980
  0x04af5, 0x04970, 0x064b0, 0x074a3, 0x0ea50, 0x06b58, 0x05c50, 0x0ab60, 0x096d5, 0x092e0, // 1990
  0x0c960, 0x0d954, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, 0x092d0, 0x0cab5, // 2000
  0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930, // 2010
  0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0, 0x0d260, 0x0ea65, 0x0d530, // 2020
  0x05aa0, 0x076a3, 0x096d0, 0x04bd7, 0x04ad0, 0x0a4d0, 0x1d0b6, 0x0d250, 0x0d520, 0x0dd45, // 2030
  0x0b5a0, 0x056d0, 0x055b2, 0x049b0, 0x0a577, 0x0a4b0, 0x0aa50, 0x1b255, 0x06d20, 0x0ada0, // 2040
  0x14b63, 0x09370, 0x049f8, 0x04970, 0x064b0, 0x168a6, 0x0ea50, 0x06b20, 0x1a6c4, 0x0aae0, // 2050
  0x0a2e0, 0x0d2e3, 0x0c960, 0x0d557, 0x0d4a0, 0x0da50, 0x05d55, 0x056a0, 0x0a6d0, 0x055d4, // 2060
  0x052d0, 0x0a9b8, 0x0a950, 0x0b4a0, 0x0b6a6, 0x0ad50, 0x055a0, 0x0aba4, 0x0a5b0, 0x052b0, // 2070
  0x0b273, 0x06930, 0x07337, 0x06aa0, 0x0ad50, 0x14b55, 0x04b60, 0x0a570, 0x054e4, 0x0d160, // 2080
  0x0e968, 0x0d520, 0x0daa0, 0x16aa6, 0x056d0, 0x04ae0, 0x0a9d4, 0x0a2d0, 0x0d150, 0x0f252, // 2090
  0x0d520, // 2100
];

int _yearCode(int year) => _info[year - 1900];

int _leapMonth(int year) => _yearCode(year) & 0xf;

int _leapDays(int year) {
  if (_leapMonth(year) == 0) return 0;
  return (_yearCode(year) & 0x10000) != 0 ? 30 : 29;
}

int _monthDays(int year, int month) => (_yearCode(year) & (0x10000 >> month)) != 0 ? 30 : 29;

int _yearDays(int year) {
  var sum = 348;
  for (var i = 0x8000; i > 0x8; i >>= 1) {
    if ((_yearCode(year) & i) != 0) sum++;
  }
  return sum + _leapDays(year);
}
