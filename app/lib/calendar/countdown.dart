/// Countdown / count-up copy and adaptive live remaining-time breakdown for
/// calendar schedules, important days, and countdown items.
library;

import '../l10n/strings.dart';
import '../sync/models.dart';
import 'dates.dart';
import 'lunar.dart';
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

class CountdownUnit {
  const CountdownUnit({
    required this.value,
    required this.label,
    this.pad2 = false,
  });

  final int value;
  final String label;
  final bool pad2;

  String get formatted => pad2 ? value.toString().padLeft(2, '0') : '$value';
}

class LiveCountdown {
  const LiveCountdown({
    required this.target,
    required this.isPast,
    required this.isReached,
    required this.totalSeconds,
    required this.years,
    required this.months,
    required this.totalMonths,
    required this.days,
    required this.hours,
    required this.minutes,
    required this.seconds,
    required this.units,
    required this.compactText,
    required this.statusLabel,
    this.age,
  });

  final DateTime target;
  final bool isPast;
  final bool isReached;
  final int totalSeconds;
  final int years;
  final int months;
  final int totalMonths;
  final int days;
  final int hours;
  final int minutes;
  final int seconds;

  /// Adaptive units dynamically pruned to the largest non-zero unit down to
  /// seconds (月/日/时/分/秒, or 年/月/日/时/分/秒 when >= 1 year).
  final List<CountdownUnit> units;

  /// Compact one-line summary (e.g. `剩余 2月 5天 08时 32分 14秒` or `剩余 15分 42秒`).
  final String compactText;

  /// Short prefix (`剩余` / `已过` / `就在此时`).
  final String statusLabel;

  final int? age;
}

/// Builds the 还有 N 天 / 就是今天 / 已经 N 天 line.
CountDisplay? countDisplay(CalendarEntry entry, DateTime today) {
  final start = entry.startDate;
  if (start == null) return null;
  final day = dateOnly(today);
  final origin = dateOnly(start);
  final yearly = entry.count?.repeatYearly == true ||
      entry.recur.freq == RecurFreq.yearly;
  final lunarYearly = yearly && entry.recur.lunar;
  final mode = entry.count?.mode ?? CountMode.both;
  late DateTime target;
  late int days;
  if (yearly) {
    target = lunarYearly
        ? _nextLunarAnniversary(origin, day)
        : nextAnniversary(origin, day);
    if (mode == CountMode.countup) {
      final last = target.isAtSameMomentAs(day)
          ? target
          : (lunarYearly
              ? _previousLunarAnniversary(origin, day)
              : _previousAnniversary(origin, day));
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
  final String label;
  if (days == 0) {
    label = tr('就是今天', 'Today');
  } else if (mode == CountMode.countup) {
    label = days > 0
        ? tr('已经 $days 天', '$days days elapsed')
        : tr('还有 ${-days} 天', 'In ${-days} days');
  } else {
    label = days > 0
        ? tr('还有 $days 天', 'In $days days')
        : tr('已经 ${-days} 天', '${-days} days ago');
  }
  int? age;
  if (entry.count?.showAge == true) {
    final ageTarget = yearly
        ? (lunarYearly ? _nextLunarAnniversary(origin, day) : nextAnniversary(origin, day))
        : (origin.isBefore(day) ? day : origin);
    age = _ageOn(origin, ageTarget);
  }
  return CountDisplay(target: target, days: days, label: label, age: age);
}

/// Computes exact second-precision target timestamp and adaptive
/// 年/月/日/时/分/秒 breakdown for live countdown display.
LiveCountdown? liveCountdown(CalendarEntry entry, DateTime now) {
  final start = entry.startDate;
  if (start == null) return null;

  final originDay = dateOnly(start);
  final hm = !entry.allDay ? parseHm(entry.startTime) : null;
  final targetHour = hm?.$1 ?? 0;
  final targetMinute = hm?.$2 ?? 0;

  DateTime atDate(DateTime d) => DateTime(d.year, d.month, d.day, targetHour, targetMinute);

  final yearly = entry.count?.repeatYearly == true ||
      entry.recur.freq == RecurFreq.yearly;
  final lunarYearly = yearly && entry.recur.lunar;
  final mode = entry.count?.mode ?? CountMode.countdown;

  late DateTime target;
  if (yearly) {
    final todayDay = dateOnly(now);
    final candidateDay = lunarYearly
        ? _nextLunarAnniversary(originDay, todayDay)
        : nextAnniversary(originDay, todayDay);
    var candidate = atDate(candidateDay);
    if (mode == CountMode.countup) {
      if (candidate.isAfter(now)) {
        candidate = atDate(
          lunarYearly
              ? _previousLunarAnniversary(originDay, todayDay)
              : _previousAnniversary(originDay, todayDay),
        );
      }
    } else {
      final passed = entry.allDay ? candidateDay.isBefore(todayDay) : candidate.isBefore(now);
      if (passed) {
        if (lunarYearly) {
          candidate = atDate(_nextLunarAnniversary(originDay, addDays(candidateDay, 1)));
        } else {
          final nextYear = candidateDay.year + 1;
          final clamped = originDay.day.clamp(1, daysInMonth(nextYear, originDay.month));
          candidate = atDate(DateTime(nextYear, originDay.month, clamped));
        }
      }
    }
    target = candidate;
  } else {
    target = atDate(originDay);
  }

  final isAllDayToday = entry.allDay && sameDay(dateOnly(target), now);
  final diffSeconds = isAllDayToday ? 0 : target.difference(now).inSeconds;
  final isReached = isAllDayToday || diffSeconds == 0;
  final isPast = !isAllDayToday && diffSeconds < 0;

  final from = isPast ? target : now;
  final to = isPast ? now : target;

  // Calendar-accurate month stepping from [from] to [to].
  var totalMonths = (to.year - from.year) * 12 + (to.month - from.month);
  var cursor = _addMonthsClamped(from, totalMonths);
  if (cursor.isAfter(to)) {
    totalMonths -= 1;
    cursor = _addMonthsClamped(from, totalMonths);
  }
  if (totalMonths < 0) {
    totalMonths = 0;
    cursor = from;
  }

  final rem = to.difference(cursor);
  final days = rem.inDays;
  final hours = rem.inHours % 24;
  final minutes = rem.inMinutes % 60;
  final seconds = rem.inSeconds % 60;
  final years = totalMonths ~/ 12;
  final months = totalMonths % 12;

  final en = AppI18n.isEn;
  final units = <CountdownUnit>[];
  if (!isReached) {
    if (years > 0) {
      units.add(CountdownUnit(value: years, label: en ? 'y' : '年'));
      units.add(CountdownUnit(value: months, label: en ? 'mo' : '月'));
      units.add(CountdownUnit(value: days, label: en ? 'd' : '天'));
      units.add(CountdownUnit(value: hours, label: en ? 'h' : '时', pad2: true));
      units.add(CountdownUnit(value: minutes, label: en ? 'm' : '分', pad2: true));
      units.add(CountdownUnit(value: seconds, label: en ? 's' : '秒', pad2: true));
    } else if (totalMonths > 0) {
      units.add(CountdownUnit(value: totalMonths, label: en ? 'mo' : '月'));
      units.add(CountdownUnit(value: days, label: en ? 'd' : '天'));
      units.add(CountdownUnit(value: hours, label: en ? 'h' : '时', pad2: true));
      units.add(CountdownUnit(value: minutes, label: en ? 'm' : '分', pad2: true));
      units.add(CountdownUnit(value: seconds, label: en ? 's' : '秒', pad2: true));
    } else if (days > 0) {
      units.add(CountdownUnit(value: days, label: en ? 'd' : '天'));
      units.add(CountdownUnit(value: hours, label: en ? 'h' : '时', pad2: true));
      units.add(CountdownUnit(value: minutes, label: en ? 'm' : '分', pad2: true));
      units.add(CountdownUnit(value: seconds, label: en ? 's' : '秒', pad2: true));
    } else if (hours > 0) {
      units.add(CountdownUnit(value: hours, label: en ? 'h' : '时', pad2: true));
      units.add(CountdownUnit(value: minutes, label: en ? 'm' : '分', pad2: true));
      units.add(CountdownUnit(value: seconds, label: en ? 's' : '秒', pad2: true));
    } else if (minutes > 0) {
      units.add(CountdownUnit(value: minutes, label: en ? 'm' : '分', pad2: true));
      units.add(CountdownUnit(value: seconds, label: en ? 's' : '秒', pad2: true));
    } else {
      units.add(CountdownUnit(value: seconds, label: en ? 's' : '秒', pad2: true));
    }
  }

  final statusLabel = isAllDayToday
      ? tr('就是今天', 'Today')
      : isReached
      ? tr('就在此时', 'Now')
      : (isPast ? tr('已过', 'Elapsed') : tr('剩余', 'In'));

  final compactText = isReached
      ? statusLabel
      : '$statusLabel ${units.map((u) => '${u.formatted}${u.label}').join(' ')}';

  int? age;
  if (entry.count?.showAge == true) {
    final day = dateOnly(now);
    age = _ageOn(originDay, yearly ? dateOnly(target) : (originDay.isBefore(day) ? day : originDay));
  }

  return LiveCountdown(
    target: target,
    isPast: isPast,
    isReached: isReached,
    totalSeconds: diffSeconds,
    years: years,
    months: months,
    totalMonths: totalMonths,
    days: days,
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    units: units,
    compactText: compactText,
    statusLabel: statusLabel,
    age: age,
  );
}

/// Active calendar items that have countdown enabled, sorted with nearest
/// upcoming targets first, then reached, then most recently elapsed.
List<CalendarEntry> activeCountdownEntries(Iterable<Item> items, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  final entries = <CalendarEntry>[
    for (final item in items)
      if (item.lifecycle == Lifecycle.active)
        if (CalendarEntry.fromItem(item) case final e?)
          if (e.countdownEnabled && e.startDate != null) e,
  ];
  entries.sort((a, b) {
    final ca = liveCountdown(a, clock);
    final cb = liveCountdown(b, clock);
    if (ca == null && cb == null) return a.title.compareTo(b.title);
    if (ca == null) return 1;
    if (cb == null) return -1;
    if (ca.isPast != cb.isPast) return ca.isPast ? 1 : -1;
    final sa = ca.isPast ? -ca.totalSeconds : ca.totalSeconds;
    final sb = cb.isPast ? -cb.totalSeconds : cb.totalSeconds;
    final c = sa.compareTo(sb);
    return c != 0 ? c : a.title.compareTo(b.title);
  });
  return entries;
}

DateTime _addMonthsClamped(DateTime dt, int deltaMonths) {
  final total = (dt.year * 12 + (dt.month - 1)) + deltaMonths;
  final y = total ~/ 12;
  final m = (total % 12) + 1;
  final d = dt.day.clamp(1, daysInMonth(y, m));
  return DateTime(y, m, d, dt.hour, dt.minute, dt.second, dt.millisecond, dt.microsecond);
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

DateTime _nextLunarAnniversary(DateTime origin, DateTime today) {
  final lunar = lunarOf(origin);
  if (lunar == null) return nextAnniversary(origin, today);
  final day = dateOnly(today);
  final baseYear = lunarOf(day)?.year ?? day.year;
  for (var y = baseYear - 1; y <= baseYear + 2; y++) {
    final hit = solarForLunarYear(y, lunar.month, lunar.day, leap: lunar.leap);
    if (hit != null && !hit.isBefore(day)) return hit;
  }
  return nextAnniversary(origin, today);
}

DateTime _previousLunarAnniversary(DateTime origin, DateTime today) {
  final lunar = lunarOf(origin);
  if (lunar == null) return _previousAnniversary(origin, today);
  final day = dateOnly(today);
  final baseYear = lunarOf(day)?.year ?? day.year;
  DateTime? best;
  for (var y = baseYear - 2; y <= baseYear + 1; y++) {
    final hit = solarForLunarYear(y, lunar.month, lunar.day, leap: lunar.leap);
    if (hit != null && !hit.isAfter(day)) {
      best = hit;
    }
  }
  return best ?? _previousAnniversary(origin, today);
}

int _ageOn(DateTime birth, DateTime on) {
  var years = on.year - birth.year;
  if (on.month < birth.month || (on.month == birth.month && on.day < birth.day)) {
    years -= 1;
  }
  return years < 0 ? 0 : years;
}

String ageLabel(int age) => tr('$age 岁', '$age yrs');
