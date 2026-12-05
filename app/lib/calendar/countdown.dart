/// Countdown / count-up copy for important days and countdown items.
library;

import 'dates.dart';
import 'model.dart';
import 'recurrence.dart';

class CountDisplay {
  const CountDisplay({
    required this.target,
    required this.days,
    required this.label,
    this.age,
  });

  /// The date being counted to or from (the next anniversary when yearly).
  final DateTime target;
  final int days;
  final String label;
  final int? age;
}

/// Builds the 还有 N 天 / 就是今天 / 已经 N 天 line.
///
/// Yearly repeats count toward the upcoming anniversary (today inclusive).
/// [CountMode.countdown] still reports a past date as "已经 N 天" so a just-
/// passed birthday is readable; [CountMode.countup] counts from the original
/// (or last anniversary) even when the next one is in the future? For yearly
/// count-up we measure days since the most recent anniversary, or since
/// today when it is the anniversary.
CountDisplay? countDisplay(CalendarEntry entry, DateTime today) {
  final start = entry.startDate;
  if (start == null) return null;
  final day = dateOnly(today);
  final origin = dateOnly(start);
  final yearly = entry.count?.repeatYearly == true ||
      entry.recur.freq == RecurFreq.yearly ||
      (entry.role == CalendarRole.important && entry.recur.freq != RecurFreq.none);
  final mode = entry.count?.mode ?? CountMode.both;
  late DateTime target;
  late int days;
  if (yearly) {
    target = nextAnniversary(origin, day);
    if (mode == CountMode.countup) {
      // Days since the last anniversary (0 on the day).
      final last = target.isAtSameMomentAs(day) ? target : _previousAnniversary(origin, day);
      days = daysBetween(last, day);
      target = last;
    } else {
      days = daysBetween(day, target);
    }
  } else {
    target = origin;
    days = daysBetween(day, origin);
    if (mode == CountMode.countup) {
      days = daysBetween(origin, day);
    }
  }
  final label = days > 0
      ? (mode == CountMode.countup ? '已经 $days 天' : '还有 $days 天')
      : days == 0
          ? '就是今天'
          : '已经 ${-days} 天';
  int? age;
  if (entry.count?.showAge == true) {
    age = _ageOn(origin, yearly ? nextAnniversary(origin, day) : (origin.isBefore(day) ? day : origin));
  }
  return CountDisplay(target: target, days: days, label: label, age: age);
}

DateTime _previousAnniversary(DateTime original, DateTime today) {
  final day = dateOnly(today);
  final thisYear = DateTime(day.year, original.month, 1);
  final lastThis = daysInMonth(thisYear.year, original.month);
  final candidate = DateTime(thisYear.year, original.month, original.day < lastThis ? original.day : lastThis);
  if (!candidate.isAfter(day)) return candidate;
  final y = day.year - 1;
  final lastPrev = daysInMonth(y, original.month);
  return DateTime(y, original.month, original.day < lastPrev ? original.day : lastPrev);
}

int _ageOn(DateTime birth, DateTime on) {
  var years = on.year - birth.year;
  if (on.month < birth.month || (on.month == birth.month && on.day < birth.day)) {
    years -= 1;
  }
  return years < 0 ? 0 : years;
}

String ageLabel(int age) => '$age 岁';
