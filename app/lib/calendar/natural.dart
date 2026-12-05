import 'dates.dart';
import 'model.dart';

/// A calendar draft parsed from one Chinese sentence.
class ParsedEvent {
  const ParsedEvent({
    required this.title,
    required this.role,
    required this.date,
    this.time,
    this.amount,
    this.currency,
    this.recur = const RecurRule(),
  });

  final String title;
  final CalendarRole role;
  final DateTime date;
  final String? time;
  final double? amount;
  final String? currency;
  final RecurRule recur;
}

final _weekdays = {'一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '日': 7, '天': 7};

/// Parse phrases such as "下周五网飞续费" or "明天下午3点开会".
/// Returns null when no date clue is present.
ParsedEvent? parseNaturalEvent(String input, {DateTime? today}) {
  final raw = input.trim();
  if (raw.isEmpty) return null;
  final now = dateOnly(today ?? DateTime.now());
  DateTime? date;
  var rest = raw;

  final relative = RegExp(r'^(今天|明天|后天|大后天)');
  final relativeHit = relative.firstMatch(rest);
  if (relativeHit != null) {
    date = now.add(Duration(days: switch (relativeHit.group(1)) {
      '明天' => 1,
      '后天' => 2,
      '大后天' => 3,
      _ => 0,
    }));
    rest = rest.substring(relativeHit.end);
  }

  final week = RegExp(r'^(下个?|下|本|这)?(周|星期)([一二三四五六日天])');
  final weekHit = week.firstMatch(rest);
  if (weekHit != null) {
    final prefix = weekHit.group(1) ?? '';
    final weekday = _weekdays[weekHit.group(3)]!;
    final monday = now.subtract(Duration(days: now.weekday - 1));
    final base = prefix.startsWith('下') ? monday.add(const Duration(days: 7)) : monday;
    date = base.add(Duration(days: weekday - 1));
    rest = rest.substring(weekHit.end);
  }

  final monthDay = RegExp(r'^(每月)?(\d{1,2})月(\d{1,2})[日号]?');
  final monthHit = monthDay.firstMatch(rest);
  var monthly = false;
  if (monthHit != null) {
    monthly = monthHit.group(1) != null;
    final month = int.parse(monthHit.group(2)!);
    final day = int.parse(monthHit.group(3)!);
    if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
      final last = daysInMonth(now.year, month);
      date = DateTime(now.year, month, day > last ? last : day);
      if (date.isBefore(now)) date = DateTime(now.year + 1, month, day > last ? last : day);
    }
    rest = rest.substring(monthHit.end);
  }

  final dayOnly = RegExp(r'^每月(\d{1,2})[日号]');
  final dayHit = dayOnly.firstMatch(rest);
  if (dayHit != null) {
    monthly = true;
    final day = int.parse(dayHit.group(1)!);
    final last = daysInMonth(now.year, now.month);
    var candidate = DateTime(now.year, now.month, day > last ? last : day);
    if (candidate.isBefore(now)) {
      final next = addCalendarMonths(DateTime(now.year, now.month, 1), 1);
      final lastNext = daysInMonth(next.year, next.month);
      candidate = DateTime(next.year, next.month, day > lastNext ? lastNext : day);
    }
    date = candidate;
    rest = rest.substring(dayHit.end);
  }

  if (date == null) return null;

  String? time;
  final clock = RegExp(r'(上午|下午|晚上)?(\d{1,2})点(半|\d{1,2}分)?');
  final clockHit = clock.firstMatch(rest);
  if (clockHit != null) {
    var hour = int.parse(clockHit.group(2)!);
    final period = clockHit.group(1);
    if ((period == '下午' || period == '晚上') && hour < 12) hour += 12;
    if (period == '上午' && hour == 12) hour = 0;
    var minute = 0;
    final tail = clockHit.group(3);
    if (tail == '半') minute = 30;
    if (tail != null && tail.endsWith('分')) minute = int.parse(tail.replaceAll('分', ''));
    time = '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
    rest = rest.replaceFirst(clockHit.group(0)!, '');
  }

  double? amount;
  String? currency;
  final money = RegExp(r'(\d+(?:\.\d+)?)\s*(元|块|人民币|美元|美金|欧元|英镑|日元|港币|新台币)');
  final moneyHit = money.firstMatch(rest);
  if (moneyHit != null) {
    amount = double.parse(moneyHit.group(1)!);
    currency = switch (moneyHit.group(2)) {
      '美元' || '美金' => 'USD',
      '欧元' => 'EUR',
      '英镑' => 'GBP',
      '日元' => 'JPY',
      '港币' => 'HKD',
      '新台币' => 'TWD',
      _ => 'CNY',
    };
    rest = rest.replaceFirst(moneyHit.group(0)!, '');
  }

  rest = rest.replaceAll(RegExp(r'^[的\s]+|[的\s]+$'), '').trim();
  final subscription = rest.contains('续费') || rest.contains('订阅') || monthly || amount != null;
  final title = rest.isEmpty ? (subscription ? '订阅' : '日程') : rest;
  return ParsedEvent(
    title: title,
    role: subscription ? CalendarRole.subscription : CalendarRole.event,
    date: date,
    time: time,
    amount: amount,
    currency: currency,
    recur: monthly ? const RecurRule(freq: RecurFreq.monthly) : const RecurRule(),
  );
}
