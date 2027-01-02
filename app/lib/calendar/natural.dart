import 'dates.dart';
import 'model.dart';

/// A calendar draft parsed from one Chinese/mixed sentence.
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

/// Parse phrases such as "下周五网飞续费", "明天下午3点开会", "2026-12-30 15:30 评审",
/// or "产品评审 明天 14:00". Returns null when no date clue is present.
ParsedEvent? parseNaturalEvent(String input, {DateTime? today}) {
  final raw = input.trim();
  if (raw.isEmpty) return null;
  final now = dateOnly(today ?? DateTime.now());
  DateTime? date;
  var rest = raw;
  var monthly = false;

  String stripMatch(String src, RegExpMatch m) =>
      '${src.substring(0, m.start)} ${src.substring(m.end)}'.replaceAll(RegExp(r'\s+'), ' ').trim();

  // 1. Explicit YYYY-MM-DD / YYYY/MM/DD
  final isoRe = RegExp(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})');
  final isoHit = isoRe.firstMatch(rest);
  if (isoHit != null) {
    final y = int.parse(isoHit.group(1)!);
    final m = int.parse(isoHit.group(2)!);
    final d = int.parse(isoHit.group(3)!);
    if (y >= 1900 && y <= 2100 && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      final last = daysInMonth(y, m);
      date = DateTime(y, m, d > last ? last : d);
      rest = stripMatch(rest, isoHit);
    }
  }

  // 2. Relative Chinese days ("今天 / 明天 / 后天 / 大后天") anywhere in phrase
  if (date == null) {
    final relative = RegExp(r'(大后天|后天|明天|今天)');
    final relativeHit = relative.firstMatch(rest);
    if (relativeHit != null) {
      date = addDays(now, switch (relativeHit.group(1)) {
        '明天' => 1,
        '后天' => 2,
        '大后天' => 3,
        _ => 0,
      });
      rest = stripMatch(rest, relativeHit);
    }
  }

  // 3. Weekday ("下周五 / 本周三 / 星期一")
  if (date == null) {
    final week = RegExp(r'(下个?|下|本|这)?(周|星期)([一二三四五六日天])');
    final weekHit = week.firstMatch(rest);
    if (weekHit != null) {
      final prefix = weekHit.group(1) ?? '';
      final weekday = _weekdays[weekHit.group(3)]!;
      final monday = addDays(now, -(now.weekday - 1));
      final base = prefix.startsWith('下') ? addDays(monday, 7) : monday;
      date = addDays(base, weekday - 1);
      if (prefix.isEmpty && date.isBefore(now)) {
        date = addDays(date, 7);
      }
      rest = stripMatch(rest, weekHit);
    }
  }

  // 4. Month + day ("3月5日 / 每月3月5号 / 12/30")
  if (date == null) {
    final monthDay = RegExp(r'(每月)?(\d{1,2})月(\d{1,2})[日号]?');
    final monthHit = monthDay.firstMatch(rest);
    if (monthHit != null) {
      monthly = monthHit.group(1) != null;
      final month = int.parse(monthHit.group(2)!);
      final day = int.parse(monthHit.group(3)!);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        final last = daysInMonth(now.year, month);
        date = DateTime(now.year, month, day > last ? last : day);
        if (date.isBefore(now)) date = DateTime(now.year + 1, month, day > last ? last : day);
        rest = stripMatch(rest, monthHit);
      }
    }
  }

  // 5. Monthly day ("每月15号")
  if (date == null) {
    final dayOnly = RegExp(r'每月(\d{1,2})[日号]');
    final dayHit = dayOnly.firstMatch(rest);
    if (dayHit != null) {
      monthly = true;
      final day = int.parse(dayHit.group(1)!).clamp(1, 31);
      final last = daysInMonth(now.year, now.month);
      var candidate = DateTime(now.year, now.month, day > last ? last : day);
      if (candidate.isBefore(now)) {
        final next = addCalendarMonths(DateTime(now.year, now.month, 1), 1);
        final lastNext = daysInMonth(next.year, next.month);
        candidate = DateTime(next.year, next.month, day > lastNext ? lastNext : day);
      }
      date = candidate;
      rest = stripMatch(rest, dayHit);
    }
  }

  // 6. Short slash date ("12/30")
  if (date == null) {
    final slashRe = RegExp(r'(?<!\d)(\d{1,2})/(\d{1,2})(?!\d)');
    final slashHit = slashRe.firstMatch(rest);
    if (slashHit != null) {
      final month = int.parse(slashHit.group(1)!);
      final day = int.parse(slashHit.group(2)!);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        final last = daysInMonth(now.year, month);
        date = DateTime(now.year, month, day > last ? last : day);
        if (date.isBefore(now)) date = DateTime(now.year + 1, month, day > last ? last : day);
        rest = stripMatch(rest, slashHit);
      }
    }
  }

  if (date == null) return null;

  // Clock time: support both Chinese "下午3点半/15点20分" AND digital "15:30 / 下午3:30"
  String? time;
  final clockZh = RegExp(r'(凌晨|上午|中午|下午|傍晚|晚上)?(\d{1,2})点(半|\d{1,2}分)?');
  final clockHit = clockZh.firstMatch(rest);
  if (clockHit != null) {
    var hour = int.parse(clockHit.group(2)!);
    final period = clockHit.group(1);
    if ((period == '下午' || period == '傍晚' || period == '晚上') && hour < 12) hour += 12;
    if (period == '中午' && hour < 11) hour += 12;
    if ((period == '上午' || period == '凌晨') && hour == 12) hour = 0;
    var minute = 0;
    final tail = clockHit.group(3);
    if (tail == '半') minute = 30;
    if (tail != null && tail.endsWith('分')) minute = int.parse(tail.replaceAll('分', ''));
    if (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
      time = '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
      rest = stripMatch(rest, clockHit);
    }
  } else {
    final clockDig = RegExp(r'(凌晨|上午|中午|下午|傍晚|晚上)?(\d{1,2})[:：](\d{2})');
    final digHit = clockDig.firstMatch(rest);
    if (digHit != null) {
      var hour = int.parse(digHit.group(2)!);
      final minute = int.parse(digHit.group(3)!);
      final period = digHit.group(1);
      if ((period == '下午' || period == '傍晚' || period == '晚上') && hour < 12) hour += 12;
      if (period == '中午' && hour < 11) hour += 12;
      if ((period == '上午' || period == '凌晨') && hour == 12) hour = 0;
      if (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
        time = '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
        rest = stripMatch(rest, digHit);
      }
    }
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
    rest = stripMatch(rest, moneyHit);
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
