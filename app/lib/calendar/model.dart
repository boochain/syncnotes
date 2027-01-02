/// Calendar item model for first-class `type=calendar` syncnotes-9 records.
///
/// Unknown payload keys are preserved. Title lives on the item, not only in
/// the payload. This calendar does not talk to the device calendar.
library;

import '../l10n/strings.dart';
import '../sync/models.dart';
import 'dates.dart';

const calendarItemType = 'calendar';

enum CalendarRole { event, subscription, important, countdown }

enum RecurFreq { none, daily, weekly, monthly, yearly }

enum BillingCycle { weekly, monthly, quarterly, yearly, custom, once }

enum BillingStatus { active, trial, paused, cancelled, expired, pending }

enum CountMode { both, countdown, countup }

CalendarRole? parseCalendarRole(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'event' || '普通日程' || '日程' => CalendarRole.event,
    'subscription' || 'sub' || '会员订阅' || '订阅' => CalendarRole.subscription,
    'important' || '重要日期' || '重要' => CalendarRole.important,
    'countdown' || '倒数日' || '倒数' || '倒计时' || 'countup' => CalendarRole.countdown,
    _ => null,
  };
}

String calendarRoleWire(CalendarRole role) => switch (role) {
      CalendarRole.event => 'event',
      CalendarRole.subscription => 'subscription',
      CalendarRole.important => 'important',
      CalendarRole.countdown => 'countdown',
    };

String calendarRoleLabel(CalendarRole role) => switch (role) {
      CalendarRole.event => tr('普通日程', 'Event'),
      CalendarRole.subscription => tr('会员订阅', 'Subscription'),
      CalendarRole.important => tr('重要日期', 'Important Date'),
      CalendarRole.countdown => tr('倒计时', 'Countdown'),
    };

RecurFreq parseRecurFreq(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'daily' || 'day' => RecurFreq.daily,
    'weekly' || 'week' => RecurFreq.weekly,
    'monthly' || 'month' => RecurFreq.monthly,
    'yearly' || 'year' || 'annual' => RecurFreq.yearly,
    _ => RecurFreq.none,
  };
}

String recurFreqWire(RecurFreq freq) => switch (freq) {
      RecurFreq.none => 'none',
      RecurFreq.daily => 'daily',
      RecurFreq.weekly => 'weekly',
      RecurFreq.monthly => 'monthly',
      RecurFreq.yearly => 'yearly',
    };

BillingCycle parseBillingCycle(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'weekly' || 'week' => BillingCycle.weekly,
    'quarterly' || 'quarter' => BillingCycle.quarterly,
    'yearly' || 'year' || 'annual' => BillingCycle.yearly,
    'custom' => BillingCycle.custom,
    'once' || 'one_time' || 'one-time' => BillingCycle.once,
    _ => BillingCycle.monthly,
  };
}

String billingCycleWire(BillingCycle cycle) => switch (cycle) {
      BillingCycle.weekly => 'weekly',
      BillingCycle.monthly => 'monthly',
      BillingCycle.quarterly => 'quarterly',
      BillingCycle.yearly => 'yearly',
      BillingCycle.custom => 'custom',
      BillingCycle.once => 'once',
    };

String billingCycleLabel(BillingCycle cycle) => switch (cycle) {
      BillingCycle.weekly => tr('每周', 'Weekly'),
      BillingCycle.monthly => tr('每月', 'Monthly'),
      BillingCycle.quarterly => tr('每季', 'Quarterly'),
      BillingCycle.yearly => tr('每年', 'Yearly'),
      BillingCycle.custom => tr('自定义', 'Custom'),
      BillingCycle.once => tr('一次性', 'One-time'),
    };

BillingStatus parseBillingStatus(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'trial' || '试用' => BillingStatus.trial,
    'paused' || '已暂停' || 'pause' => BillingStatus.paused,
    'cancelled' || 'canceled' || '已取消' => BillingStatus.cancelled,
    'expired' || '已到期' => BillingStatus.expired,
    'pending' || '待续' => BillingStatus.pending,
    _ => BillingStatus.active,
  };
}

String billingStatusWire(BillingStatus status) => switch (status) {
      BillingStatus.active => 'active',
      BillingStatus.trial => 'trial',
      BillingStatus.paused => 'paused',
      BillingStatus.cancelled => 'cancelled',
      BillingStatus.expired => 'expired',
      BillingStatus.pending => 'pending',
    };

String billingStatusLabel(BillingStatus status) => switch (status) {
      BillingStatus.active => tr('使用中', 'Active'),
      BillingStatus.trial => tr('试用', 'Trial'),
      BillingStatus.paused => tr('已暂停', 'Paused'),
      BillingStatus.cancelled => tr('已取消', 'Cancelled'),
      BillingStatus.expired => tr('已到期', 'Expired'),
      BillingStatus.pending => tr('待续', 'Pending'),
    };

CountMode parseCountMode(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'countdown' => CountMode.countdown,
    'countup' => CountMode.countup,
    _ => CountMode.both,
  };
}

String countModeWire(CountMode mode) => switch (mode) {
      CountMode.both => 'both',
      CountMode.countdown => 'countdown',
      CountMode.countup => 'countup',
    };

class RecurRule {
  const RecurRule({this.freq = RecurFreq.none, this.interval = 1, this.until, this.lunar = false});

  final RecurFreq freq;
  final int interval;
  final DateTime? until;

  /// Yearly repeat follows the lunar month and day (农历生日), not the Gregorian date.
  final bool lunar;

  bool get isRecurring => freq != RecurFreq.none;

  static RecurRule fromJson(Object? raw) {
    if (raw is! Map) return const RecurRule();
    final map = raw.cast<String, dynamic>();
    final calendar = (map['calendar'] ?? '').toString();
    return RecurRule(
      freq: parseRecurFreq(map['freq'] as String?),
      interval: _positiveInt(map['interval']) ?? 1,
      until: parseIsoDate(map['until'] as String?),
      lunar: map['lunar'] == true || calendar == 'lunar',
    );
  }

  Map<String, dynamic> toJson() => {
        'freq': recurFreqWire(freq),
        'interval': interval <= 0 ? 1 : interval,
        if (until != null) 'until': formatIsoDate(until!),
        if (lunar) 'calendar': 'lunar',
      };
}

class BillingInfo {
  const BillingInfo({
    this.cycle = BillingCycle.monthly,
    this.interval = 1,
    this.intervalUnit = IntervalUnit.month,
    this.autoRenew = true,
    this.amount,
    this.currency,
    this.status = BillingStatus.active,
    this.trialEnds,
    this.lastPaid,
    this.url,
  });

  final BillingCycle cycle;
  final int interval;
  final IntervalUnit intervalUnit;
  final bool autoRenew;
  final double? amount;
  final String? currency;
  final BillingStatus status;
  final DateTime? trialEnds;
  final DateTime? lastPaid;
  final String? url;

  bool get isSilent =>
      status == BillingStatus.paused ||
      status == BillingStatus.cancelled ||
      status == BillingStatus.expired;

  static BillingInfo fromJson(Object? raw) {
    if (raw is! Map) return const BillingInfo();
    final map = raw.cast<String, dynamic>();
    return BillingInfo(
      cycle: parseBillingCycle(map['cycle'] as String?),
      interval: _positiveInt(map['interval']) ?? 1,
      intervalUnit: parseIntervalUnit(map['interval_unit'] as String?) ?? IntervalUnit.month,
      autoRenew: map['auto_renew'] != false,
      amount: _parseAmount(map['amount']),
      currency: _cleanString(map['currency'])?.toUpperCase(),
      status: parseBillingStatus(map['status'] as String?),
      trialEnds: parseIsoDate(map['trial_ends'] as String?),
      lastPaid: parseIsoDate(map['last_paid'] as String?),
      url: _cleanString(map['url']),
    );
  }

  Map<String, dynamic> toJson() => {
        'cycle': billingCycleWire(cycle),
        'interval': interval <= 0 ? 1 : interval,
        'interval_unit': intervalUnitWire(intervalUnit),
        'auto_renew': autoRenew,
        if (amount != null) 'amount': amount,
        if (currency != null) 'currency': currency,
        'status': billingStatusWire(status),
        if (trialEnds != null) 'trial_ends': formatIsoDate(trialEnds!),
        if (lastPaid != null) 'last_paid': formatIsoDate(lastPaid!),
        if (url != null) 'url': url,
      };

  BillingInfo copyWith({
    BillingCycle? cycle,
    int? interval,
    IntervalUnit? intervalUnit,
    bool? autoRenew,
    double? amount,
    String? currency,
    BillingStatus? status,
    DateTime? trialEnds,
    DateTime? lastPaid,
    String? url,
    bool clearAmount = false,
    bool clearCurrency = false,
    bool clearTrial = false,
    bool clearLastPaid = false,
    bool clearUrl = false,
  }) {
    return BillingInfo(
      cycle: cycle ?? this.cycle,
      interval: interval ?? this.interval,
      intervalUnit: intervalUnit ?? this.intervalUnit,
      autoRenew: autoRenew ?? this.autoRenew,
      amount: clearAmount ? null : (amount ?? this.amount),
      currency: clearCurrency ? null : (currency ?? this.currency),
      status: status ?? this.status,
      trialEnds: clearTrial ? null : (trialEnds ?? this.trialEnds),
      lastPaid: clearLastPaid ? null : (lastPaid ?? this.lastPaid),
      url: clearUrl ? null : (url ?? this.url),
    );
  }
}

class CountInfo {
  const CountInfo({
    this.enabled = true,
    this.mode = CountMode.both,
    this.repeatYearly = false,
    this.showAge = false,
  });

  final bool enabled;
  final CountMode mode;
  final bool repeatYearly;
  final bool showAge;

  static CountInfo fromJson(Object? raw) {
    if (raw is! Map) return const CountInfo();
    final map = raw.cast<String, dynamic>();
    return CountInfo(
      enabled: map['enabled'] != false,
      mode: parseCountMode(map['mode'] as String?),
      repeatYearly: map['repeat_yearly'] == true,
      showAge: map['show_age'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'mode': countModeWire(mode),
        'repeat_yearly': repeatYearly,
        'show_age': showAge,
      };

  CountInfo copyWith({
    bool? enabled,
    CountMode? mode,
    bool? repeatYearly,
    bool? showAge,
  }) =>
      CountInfo(
        enabled: enabled ?? this.enabled,
        mode: mode ?? this.mode,
        repeatYearly: repeatYearly ?? this.repeatYearly,
        showAge: showAge ?? this.showAge,
      );
}

/// A first-class calendar record parsed from a sync item.
class CalendarEntry {
  CalendarEntry({
    required this.id,
    required this.title,
    required this.role,
    this.allDay = true,
    this.startDate,
    this.endDate,
    this.startTime,
    this.endTime,
    this.timezone = defaultTimezone,
    this.notes,
    this.color,
    this.pinned = false,
    this.category,
    this.reminders = const [0, 1, 7],
    this.recur = const RecurRule(),
    this.billing,
    this.count,
    this.viewedMode = 'global',
    this.item,
  });

  static const defaultTimezone = 'Asia/Shanghai';

  final String id;
  final String title;
  final CalendarRole role;
  final bool allDay;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? startTime;
  final String? endTime;
  final String timezone;
  final String? notes;
  final String? color;
  final bool pinned;
  final String? category;
  final List<int> reminders;
  final RecurRule recur;
  final BillingInfo? billing;
  final CountInfo? count;
  final String viewedMode;
  final Item? item;

  bool get isCalendar => true;

  /// True when this calendar entry should appear in live countdown surfaces
  /// (either a dedicated countdown/important entry, or an ordinary schedule
  /// with countdown explicitly enabled).
  bool get countdownEnabled =>
      count?.enabled ?? (role == CalendarRole.countdown || role == CalendarRole.important);

  static CalendarEntry? fromItem(Item item) {
    if (item.type != calendarItemType && item.type != 'event') return null;
    if (item.lifecycle == Lifecycle.purged) return null;
    final p = item.payload;
    final role = parseCalendarRole(p['role'] as String?) ?? CalendarRole.event;
    final title = _itemTitle(item);
    final reminders = _parseReminders(p['reminders']);
    final fallbackText = _cleanString(p['text']);
    final notes = _cleanString(p['notes']) ??
        _cleanString(p['body']) ??
        (fallbackText != null && fallbackText != title ? fallbackText : null);
    return CalendarEntry(
      id: item.id,
      title: title,
      role: role,
      allDay: p['all_day'] != false,
      startDate: parseIsoDate(p['start_date'] as String?),
      endDate: parseIsoDate(p['end_date'] as String?),
      startTime: _cleanTime(p['start_time'] as String?),
      endTime: _cleanTime(p['end_time'] as String?),
      timezone: (_cleanString(p['timezone']) ?? defaultTimezone),
      notes: notes,
      color: _cleanString(p['color']),
      pinned: p['pinned'] == true,
      category: _cleanString(p['category']),
      reminders: reminders,
      recur: RecurRule.fromJson(p['recur']),
      billing: role == CalendarRole.subscription ? BillingInfo.fromJson(p['billing']) : null,
      count: (role == CalendarRole.countdown || role == CalendarRole.important)
          ? CountInfo.fromJson(p['count'])
          : (p['count'] is Map ? CountInfo.fromJson(p['count']) : null),
      viewedMode: (_cleanString(p['viewed_mode']) ?? 'global'),
      item: item,
    );
  }

  /// Payload written on create or a full replace. Unknown keys are merged by
  /// the caller when updating an existing item.
  Map<String, dynamic> toPayload() {
    return {
      'schema': 1,
      'role': calendarRoleWire(role),
      'all_day': allDay,
      if (startDate != null) 'start_date': formatIsoDate(startDate!),
      if (endDate != null) 'end_date': formatIsoDate(endDate!),
      'start_time': startTime,
      'end_time': endTime,
      'timezone': timezone.isEmpty ? defaultTimezone : timezone,
      if (notes != null) 'notes': notes,
      if (color != null) 'color': color,
      'pinned': pinned,
      if (category != null) 'category': category,
      'reminders': List<int>.from(reminders),
      'recur': recur.toJson(),
      if (billing != null) 'billing': billing!.toJson(),
      if (count != null) 'count': count!.toJson(),
      'viewed_mode': viewedMode,
    };
  }

  CalendarEntry copyWith({
    String? title,
    CalendarRole? role,
    bool? allDay,
    DateTime? startDate,
    DateTime? endDate,
    String? startTime,
    String? endTime,
    String? timezone,
    String? notes,
    String? color,
    bool? pinned,
    String? category,
    List<int>? reminders,
    RecurRule? recur,
    BillingInfo? billing,
    CountInfo? count,
    bool clearEnd = false,
    bool clearStartTime = false,
    bool clearEndTime = false,
    bool clearNotes = false,
    bool clearColor = false,
    bool clearCategory = false,
    bool clearBilling = false,
    bool clearCount = false,
  }) {
    return CalendarEntry(
      id: id,
      title: title ?? this.title,
      role: role ?? this.role,
      allDay: allDay ?? this.allDay,
      startDate: startDate ?? this.startDate,
      endDate: clearEnd ? null : (endDate ?? this.endDate),
      startTime: clearStartTime ? null : (startTime ?? this.startTime),
      endTime: clearEndTime ? null : (endTime ?? this.endTime),
      timezone: timezone ?? this.timezone,
      notes: clearNotes ? null : (notes ?? this.notes),
      color: clearColor ? null : (color ?? this.color),
      pinned: pinned ?? this.pinned,
      category: clearCategory ? null : (category ?? this.category),
      reminders: reminders ?? this.reminders,
      recur: recur ?? this.recur,
      billing: clearBilling ? null : (billing ?? this.billing),
      count: clearCount ? null : (count ?? this.count),
      viewedMode: viewedMode,
      item: item,
    );
  }
}

String _itemTitle(Item item) {
  final p = item.payload;
  for (final key in const ['title', 'name', 'text']) {
    final v = _cleanString(p[key]);
    if (v != null) return v;
  }
  return '';
}

List<int> _parseReminders(Object? raw) {
  if (raw is! List) return const [0, 1, 7];
  final out = <int>[];
  for (final e in raw) {
    final n = e is int ? e : (e is num ? e.toInt() : int.tryParse('$e'));
    if (n == null || n < 0 || n > 3650) continue;
    if (!out.contains(n)) out.add(n);
  }
  out.sort();
  return out;
}

String? _cleanTime(String? raw) {
  final hm = parseHm(raw);
  if (hm == null) return null;
  return formatHm(hm.$1, hm.$2);
}

String? _cleanString(Object? raw) {
  if (raw is! String) return null;
  final s = raw.trim();
  return s.isEmpty ? null : s;
}

int? _positiveInt(Object? raw) {
  if (raw is int) return raw > 0 ? raw : null;
  if (raw is num) return raw.toInt() > 0 ? raw.toInt() : null;
  return int.tryParse('$raw')?.clamp(1, 1 << 20);
}

double? _parseAmount(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  return double.tryParse('$raw');
}
