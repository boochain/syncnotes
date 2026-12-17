/// Date helpers for the independent SyncNotes calendar.
///
/// All-day dates are Gregorian YYYY-MM-DD strings and must not be converted
/// through a timezone-aware timestamp. Weeks start on Monday (ISO-8601).
library;

import '../l10n/strings.dart';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// [d] moved by [days] calendar days, keeping the wall-clock time.
/// `d.add(Duration(days: n))` adds 24-hour blocks, so across a DST change it
/// lands on 23:00 the day before (a month grid then repeats a date) or 01:00.
DateTime addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days, d.hour, d.minute, d.second, d.millisecond, d.microsecond);

DateTime today([DateTime Function()? now]) => dateOnly((now ?? DateTime.now)());

String formatIsoDate(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// Parses a Gregorian YYYY-MM-DD date. Returns null if the value is missing or invalid.
DateTime? parseIsoDate(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m == null) return null;
  final year = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  if (month < 1 || month > 12) return null;
  final last = DateTime(year, month + 1, 0).day;
  if (day < 1 || day > last) return null;
  return DateTime(year, month, day);
}

/// Parses a 24-hour HH:MM time. Returns (hour, minute) or null.
(int, int)? parseHm(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return (h, min);
}

String formatHm(int hour, int minute) {
  return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

/// Monday of the week that contains [d].
DateTime startOfWeek(DateTime d) {
  final day = dateOnly(d);
  return addDays(day, -((day.weekday + 6) % 7));
}

DateTime endOfWeek(DateTime d) => addDays(startOfWeek(d), 6);

DateTime startOfMonth(DateTime d) => DateTime(d.year, d.month, 1);

DateTime endOfMonth(DateTime d) => DateTime(d.year, d.month + 1, 0);

/// Six Monday-aligned weeks that fill a month grid (42 days).
List<DateTime> monthGrid(DateTime month) {
  final start = startOfWeek(startOfMonth(month));
  return List.generate(42, (i) => addDays(start, i));
}

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// Adds calendar months, clamping to the last day of the destination month.
/// January 31 plus one month is February 28 or 29.
/// January 15 minus one month is December 15 of the previous year.
///
/// Dart's `%` keeps the sign of the dividend, so a hand-rolled month index
/// underflows an extra year when [months] is negative. [DateTime]'s
/// constructor normalizes month 0 and below, which is what month navigation uses.
DateTime addCalendarMonths(DateTime d, int months) {
  final shifted = DateTime(d.year, d.month + months, 1);
  final last = daysInMonth(shifted.year, shifted.month);
  final day = d.day < last ? d.day : last;
  return DateTime(shifted.year, shifted.month, day);
}

DateTime addCalendarYears(DateTime d, int years) =>
    addCalendarMonths(d, years * 12);

DateTime addInterval(DateTime d, int interval, IntervalUnit unit) {
  final n = interval <= 0 ? 1 : interval;
  return switch (unit) {
    // Calendar days, not 24-hour durations: across a DST change `add` lands
    // on 23:00 or 01:00 and can repeat or skip a day.
    IntervalUnit.day => DateTime(d.year, d.month, d.day + n),
    IntervalUnit.week => DateTime(d.year, d.month, d.day + 7 * n),
    IntervalUnit.month => addCalendarMonths(d, n),
    IntervalUnit.year => addCalendarYears(d, n),
  };
}

enum IntervalUnit { day, week, month, year }

IntervalUnit? parseIntervalUnit(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'day' || 'days' || 'd' => IntervalUnit.day,
    'week' || 'weeks' || 'w' => IntervalUnit.week,
    'month' || 'months' || 'm' => IntervalUnit.month,
    'year' || 'years' || 'y' => IntervalUnit.year,
    _ => null,
  };
}

String intervalUnitWire(IntervalUnit unit) => switch (unit) {
  IntervalUnit.day => 'day',
  IntervalUnit.week => 'week',
  IntervalUnit.month => 'month',
  IntervalUnit.year => 'year',
};

/// Whole calendar days from [a] to [b]. Counted on UTC dates: local midnights
/// are 23 or 25 hours apart across a DST change, which `difference().inDays`
/// would round down to a day too few.
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

bool dateInRange(DateTime day, DateTime start, DateTime end) {
  final d = dateOnly(day);
  return !d.isBefore(dateOnly(start)) && !d.isAfter(dateOnly(end));
}

const weekDayLabels = ['一', '二', '三', '四', '五', '六', '日'];
const weekDayLabelsEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNamesShortEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String localizedWeekHeaderLabel(int index) =>
    AppI18n.isEn ? weekDayLabelsEn[index] : '周${weekDayLabels[index]}';

String shortMonthLabel(int month) =>
    AppI18n.isEn ? _monthNamesShortEn[(month - 1).clamp(0, 11)] : '$month月';

String monthTitle(DateTime d) =>
    AppI18n.isEn ? '${_monthNamesShortEn[d.month - 1]} ${d.year}' : '${d.year}年${d.month}月';

String yearTitle(DateTime d) => AppI18n.isEn ? '${d.year}' : '${d.year}年';
