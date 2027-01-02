import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../calendar/billing.dart';
import '../../calendar/countdown.dart';
import '../../calendar/dates.dart';
import '../../calendar/lunar.dart';
import '../../calendar/model.dart';
import '../../calendar/occurrences.dart';
import '../../l10n/strings.dart';
import '../../m3/pages/m3_schedule_page.dart';
import '../../sync/controller.dart';
import '../../sync/models.dart';
import '../../widgets/countdown_widgets.dart';
import '../../widgets/ui.dart';
import '../apple_components.dart';
import '../apple_theme.dart';

/// Authentic Apple Calendar workspace (macOS / iPadOS / iOS):
/// Apple red circular today indicator, sliding view switcher, lunar dates,
/// Day Inspector, Live Countdowns, Subscription Ledger, and Year overview.
class AppleSchedulePage extends StatefulWidget {
  const AppleSchedulePage({
    super.key,
    this.initialTab,
    required this.onOpenItem,
  });

  final M3ScheduleTab? initialTab;
  final void Function(Item item) onOpenItem;

  @override
  State<AppleSchedulePage> createState() => AppleSchedulePageState();
}

class AppleSchedulePageState extends State<AppleSchedulePage> {
  late M3ScheduleTab _tab = widget.initialTab ?? M3ScheduleTab.month;
  DateTime _focus = dateOnly(DateTime.now());
  DateTime _selected = dateOnly(DateTime.now());
  bool _showLunar = true;

  void setTab(M3ScheduleTab tab, {bool focusToday = false}) {
    if (!mounted) return;
    setState(() {
      _tab = tab;
      if (focusToday) {
        final now = dateOnly(DateTime.now());
        _focus = now;
        _selected = now;
      }
    });
  }

  void _shift(int delta) {
    setState(() {
      _focus = _tab == M3ScheduleTab.year
          ? DateTime(_focus.year + delta, _focus.month, 1)
          : addCalendarMonths(_focus, delta);
    });
  }

  void _goToday() {
    final now = dateOnly(DateTime.now());
    setState(() {
      _focus = now;
      _selected = now;
    });
  }

  Future<void> _createRole(SyncController sync, CalendarRole role) async {
    final baseDay = role == CalendarRole.countdown ? addDays(dateOnly(DateTime.now()), 1) : _selected;
    final title = switch (role) {
      CalendarRole.event => context.t('新的日程', 'New Event'),
      CalendarRole.countdown => context.t('新的倒计时', 'New Countdown'),
      CalendarRole.important => context.t('新的重要日期', 'New Milestone'),
      CalendarRole.subscription => context.t('新的周期订阅', 'New Subscription'),
    };
    final payload = <String, dynamic>{
      'start_date': formatIsoDate(baseDay),
      if (role != CalendarRole.subscription) 'end_date': formatIsoDate(baseDay),
      'all_day': true,
      'timezone': CalendarEntry.defaultTimezone,
      'reminders': const [0, 1, 7],
      if (role == CalendarRole.countdown) 'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
      if (role == CalendarRole.important) ...{
        'pinned': true,
        'recur': const RecurRule(freq: RecurFreq.yearly).toJson(),
        'count': const CountInfo(enabled: true, repeatYearly: true, showAge: true).toJson(),
      },
      if (role == CalendarRole.subscription)
        'billing': const BillingInfo(cycle: BillingCycle.monthly, currency: 'CNY').toJson(),
    };
    final item = await sync.createCalendar(title: title, role: role, payload: payload);
    if (mounted) widget.onOpenItem(item);
  }

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = AppleTokens.isCompact(context);
    final items = sync?.items.values ?? const <Item>[];

    final title = switch (_tab) {
      M3ScheduleTab.month => monthTitle(_focus),
      M3ScheduleTab.year => yearTitle(_focus),
      M3ScheduleTab.agenda => context.t('议程', 'Agenda'),
      M3ScheduleTab.countdowns => context.t('倒计时', 'Countdowns'),
      M3ScheduleTab.subscriptions => context.t('订阅账本', 'Subscriptions'),
    };

    final tabSwitcher = AppleSlidingSegmented<M3ScheduleTab>(
      selected: _tab,
      onSelected: (v) => setState(() => _tab = v),
      options: [
        AppleSegmentOption(value: M3ScheduleTab.month, label: context.t('月历', 'Month')),
        AppleSegmentOption(value: M3ScheduleTab.agenda, label: context.t('议程', 'Agenda')),
        AppleSegmentOption(value: M3ScheduleTab.countdowns, label: context.t('倒计时', 'Countdowns')),
        AppleSegmentOption(value: M3ScheduleTab.subscriptions, label: context.t('订阅', 'Subs')),
        AppleSegmentOption(value: M3ScheduleTab.year, label: context.t('年览', 'Year')),
      ],
    );

    final navRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: tt.headlineMedium?.copyWith(fontFeatures: AppleTokens.tabular)),
        if (_tab == M3ScheduleTab.month || _tab == M3ScheduleTab.year) ...[
          const SizedBox(width: 12),
          Container(
            height: 32,
            decoration: BoxDecoration(
              color: pal.fill,
              borderRadius: BorderRadius.circular(AppleTokens.rControl),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(AppleTokens.rControl)),
                  onTap: () => _shift(-1),
                  child: SizedBox(
                    width: 30,
                    height: 32,
                    child: Icon(CupertinoIcons.chevron_left, size: 15, color: pal.label),
                  ),
                ),
                InkWell(
                  onTap: _goToday,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Center(
                      child: OpticalText(
                        context.t('今天', 'Today'),
                        style: tt.labelMedium?.copyWith(color: pal.label, fontWeight: FontWeight.w500, height: 1.2),
                      ),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(AppleTokens.rControl)),
                  onTap: () => _shift(1),
                  child: SizedBox(
                    width: 30,
                    height: 32,
                    child: Icon(CupertinoIcons.chevron_right, size: 15, color: pal.label),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );

    final rightControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppleButton(
          tone: _showLunar ? AppleButtonTone.tinted : AppleButtonTone.gray,
          height: 32,
          label: context.t('农历', 'Lunar'),
          onPressed: () => setState(() => _showLunar = !_showLunar),
        ),
        if (sync != null) ...[
          const SizedBox(width: 8),
          PopupMenuButton<CalendarRole>(
            tooltip: context.t('新建日程', 'New event'),
            onSelected: (r) => unawaited(_createRole(sync, r)),
            itemBuilder: (ctx) => [
              PopupMenuItem(value: CalendarRole.event, child: OpticalText(ctx.t('新建普通日程', 'New event'))),
              PopupMenuItem(value: CalendarRole.countdown, child: OpticalText(ctx.t('新建倒计时', 'New countdown'))),
              PopupMenuItem(value: CalendarRole.important, child: OpticalText(ctx.t('新建重要日期', 'New milestone'))),
              PopupMenuItem(value: CalendarRole.subscription, child: OpticalText(ctx.t('新建周期订阅', 'New subscription'))),
            ],
            child: IgnorePointer(
              child: AppleButton(
                key: const Key('appleScheduleCreateBtn'),
                height: 32,
                icon: CupertinoIcons.plus,
                label: context.t('新建', 'New'),
                onPressed: () {},
              ),
            ),
          ),
        ],
      ],
    );

    return Column(
      key: const Key('applePageSchedule'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 28, compact ? 10 : 18, compact ? 16 : 28, 12),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: LayoutBuilder(
                builder: (_, hc) {
                  if (hc.maxWidth >= 920) {
                    return Row(
                      children: [
                        navRow,
                        const Spacer(),
                        tabSwitcher,
                        const Spacer(),
                        rightControls,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 8,
                        children: [navRow, rightControls],
                      ),
                      const SizedBox(height: 10),
                      tabSwitcher,
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        Expanded(
          child: switch (_tab) {
            M3ScheduleTab.month => _buildMonth(context, sync, items, compact),
            M3ScheduleTab.agenda => _buildAgenda(context, sync, items, compact),
            M3ScheduleTab.countdowns => _buildCountdowns(context, sync, items, compact),
            M3ScheduleTab.subscriptions => _buildSubscriptions(context, sync, items, compact),
            M3ScheduleTab.year => _buildYear(context, items, compact),
          },
        ),
      ],
    );
  }

  Widget _buildMonth(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = dateOnly(now);
    final gridStart = startOfWeek(startOfMonth(_focus));
    final days = [for (var i = 0; i < 42; i++) addDays(gridStart, i)];
    final occ = occurrencesInRange(items: items, start: days.first, end: days.last, today: now);
    final byDay = <String, List<CalendarOccurrence>>{};
    for (final o in occ) {
      byDay.putIfAbsent(formatIsoDate(o.date), () => []).add(o);
    }
    final selectedOcc = byDay[formatIsoDate(_selected)] ?? const [];

    final calGrid = AppleCard(
      padding: EdgeInsets.all(compact ? 10 : 16),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Center(
                      child: OpticalText(
                        localizedWeekHeaderLabel(i),
                        style: tt.labelMedium?.copyWith(color: pal.secondaryLabel),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Divider(height: 0.5, color: pal.separator),
          const SizedBox(height: 4),
          for (var w = 0; w < 6; w++)
            Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: () {
                      final day = days[w * 7 + d];
                      final inMonth = day.month == _focus.month;
                      final isToday = sameDay(day, today);
                      final isSel = sameDay(day, _selected);
                      final lunar = _showLunar ? lunarCellLabel(day) : null;
                      final dayItems = byDay[formatIsoDate(day)] ?? const [];
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() {
                          _selected = day;
                          if (!inMonth) _focus = day;
                        }),
                        child: Container(
                          height: compact ? 52 : 64,
                          margin: const EdgeInsets.all(1.5),
                          decoration: BoxDecoration(
                            color: isSel && !isToday ? pal.selected : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: isToday
                                    ? BoxDecoration(color: pal.red, shape: BoxShape.circle)
                                    : null,
                                child: OpticalText(
                                  '${day.day}',
                                  softWrap: false,
                                  overflow: TextOverflow.visible,
                                  style: tt.titleSmall?.copyWith(
                                    color: isToday
                                        ? Colors.white
                                        : (inMonth ? pal.label : pal.tertiaryLabel),
                                    height: 1.15,
                                    fontFeatures: AppleTokens.tabular,
                                  ),
                                ),
                              ),
                              if (lunar != null)
                                Text(
                                  lunar,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: tt.labelSmall?.copyWith(
                                    fontSize: 10,
                                    color: inMonth ? pal.secondaryLabel : pal.tertiaryLabel,
                                  ),
                                ),
                              const SizedBox(height: 2),
                              if (dayItems.isNotEmpty)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (var k = 0; k < dayItems.length.clamp(0, 3); k++)
                                      Container(
                                        width: 4.5,
                                        height: 4.5,
                                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                        decoration: BoxDecoration(
                                          color: k == 0 ? pal.accent : pal.orange,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    }(),
                  ),
              ],
            ),
        ],
      ),
    );

    final inspector = AppleCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sameDay(_selected, today) ? pal.red : pal.accentTint,
                  shape: BoxShape.circle,
                ),
                child: OpticalText(
                  '${_selected.day}',
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: tt.titleLarge?.copyWith(
                    color: sameDay(_selected, today) ? Colors.white : pal.accent,
                    height: 1.15,
                    fontFeatures: AppleTokens.tabular,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatIsoDate(_selected), style: tt.titleMedium?.copyWith(fontFeatures: AppleTokens.tabular)),
                    if (_showLunar && lunarCellLabel(_selected) != null)
                      Text('农历${lunarCellLabel(_selected)}', style: tt.bodySmall?.copyWith(color: pal.secondaryLabel)),
                  ],
                ),
              ),
              if (sync != null)
                IconButton(
                  tooltip: context.t('添加日程', 'Add event'),
                  icon: Icon(CupertinoIcons.plus_circle_fill, size: 24, color: pal.accent),
                  onPressed: () => unawaited(_createRole(sync, CalendarRole.event)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (selectedOcc.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                context.t('这天暂无日程安排', 'No events on this day'),
                style: tt.bodyMedium?.copyWith(color: pal.secondaryLabel),
              ),
            )
          else
            for (var i = 0; i < selectedOcc.length; i++) ...[
              if (i > 0) Divider(height: 14, color: pal.separator),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final item = sync?.items[selectedOcc[i].itemId];
                  if (item != null) widget.onOpenItem(item);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 3.5,
                        height: 32,
                        decoration: BoxDecoration(
                          color: selectedOcc[i].isTask ? pal.accent : pal.red,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(selectedOcc[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleSmall),
                            Text(
                              [
                                selectedOcc[i].allDay
                                    ? context.t('全天', 'All day')
                                    : (selectedOcc[i].startTime ?? context.t('全天', 'All day')),
                                selectedOcc[i].isTask
                                    ? context.t('任务', 'Reminder')
                                    : calendarRoleLabel(selectedOcc[i].role ?? CalendarRole.event),
                              ].join(' · '),
                              style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
                            ),
                          ],
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_forward, size: 14, color: pal.tertiaryLabel),
                    ],
                  ),
                ),
              ),
            ],
        ],
      ),
    );

    return LayoutBuilder(
      builder: (ctx, box) {
        final sideBySide = box.maxWidth >= 820;
        return ListView(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, AppleTokens.pageBottomPadding(context)),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: sideBySide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: calGrid),
                          const SizedBox(width: 16),
                          Expanded(flex: 4, child: inspector),
                        ],
                      )
                    : Column(
                        children: [calGrid, const SizedBox(height: 14), inspector],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAgenda(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final pal = ApplePalette.of(context);
    final now = DateTime.now();
    final today = dateOnly(now);
    final occ = occurrencesInRange(items: items, start: today, end: addDays(today, 30), today: now);
    if (occ.isEmpty) {
      return AppleEmptyState(
        icon: CupertinoIcons.calendar,
        title: context.t('未来 30 天暂无议程', 'No upcoming agenda'),
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, AppleTokens.pageBottomPadding(context)),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: AppleGroupedSection(
              children: [
                for (final o in occ.take(60))
                  AppleListRow(
                    leading: Container(
                      width: 3.5,
                      height: 28,
                      decoration: BoxDecoration(
                        color: o.isTask ? pal.accent : pal.red,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    title: o.title,
                    subtitle: '${formatIsoDate(o.date)} · ${o.allDay ? context.t('全天', 'All day') : (o.startTime ?? '')}',
                    showChevron: true,
                    onTap: () {
                      final item = sync?.items[o.itemId];
                      if (item != null) widget.onOpenItem(item);
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCountdowns(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final entries = activeCountdownEntries(items, now: DateTime.now());
    if (entries.isEmpty) {
      return AppleEmptyState(
        icon: CupertinoIcons.timer,
        title: context.t('还没有倒计时', 'No countdowns yet'),
        action: sync == null
            ? null
            : AppleButton(
                icon: CupertinoIcons.plus,
                label: context.t('新建倒计时', 'New Countdown'),
                onPressed: () => unawaited(_createRole(sync, CalendarRole.countdown)),
              ),
      );
    }
    return LiveCountdownTicker(
      builder: (ctx, tickNow) => ListView(
        padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, AppleTokens.pageBottomPadding(context)),
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Column(
                children: [
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    () {
                      final e = entries[i];
                      final live = liveCountdown(e, tickNow);
                      if (live == null) return const SizedBox.shrink();
                      return AppleCard(
                        onTap: () {
                          final item = sync?.items[e.id];
                          if (item != null) widget.onOpenItem(item);
                        },
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(e.title, style: tt.titleMedium),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${formatIsoDate(live.target)} · ${calendarRoleLabel(e.role)}',
                                    style: tt.bodySmall?.copyWith(color: pal.secondaryLabel, fontFeatures: AppleTokens.tabular),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              live.compactText,
                              style: tt.titleLarge?.copyWith(
                                color: live.isPast ? pal.secondaryLabel : pal.accent,
                                fontFeatures: AppleTokens.tabular,
                              ),
                            ),
                          ],
                        ),
                      );
                    }(),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptions(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final subs = [
      for (final i in items)
        if (i.lifecycle == Lifecycle.active) CalendarEntry.fromItem(i),
    ].whereType<CalendarEntry>().where((e) => e.role == CalendarRole.subscription).toList();
    final totals = subscriptionTotals(subs, now);

    if (subs.isEmpty) {
      return AppleEmptyState(
        icon: CupertinoIcons.arrow_2_circlepath,
        title: context.t('还没有周期订阅', 'No subscriptions yet'),
        action: sync == null
            ? null
            : AppleButton(
                icon: CupertinoIcons.plus,
                label: context.t('新建周期订阅', 'New Subscription'),
                onPressed: () => unawaited(_createRole(sync, CalendarRole.subscription)),
              ),
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, AppleTokens.pageBottomPadding(context)),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (totals.isNotEmpty) ...[
                  AppleCard(
                    color: pal.accent,
                    child: Wrap(
                      spacing: 24,
                      runSpacing: 12,
                      children: [
                        for (final t in totals)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.t('预估月均 (${t.currency})', 'Monthly (${t.currency})'),
                                style: tt.labelMedium?.copyWith(color: Colors.white.withValues(alpha: 0.82)),
                              ),
                              Text(
                                formatMoney(t.monthlyAverage, t.currency),
                                style: tt.headlineMedium?.copyWith(color: Colors.white, fontFeatures: AppleTokens.tabular),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                AppleGroupedSection(
                  children: [
                    for (final s in subs)
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.arrow_2_circlepath, color: pal.green),
                        title: s.title,
                        subtitle: () {
                          final next = subscriptionNextCharge(s, now);
                          return next == null
                              ? billingStatusLabel(subscriptionStatus(s, now))
                              : context.t('下次续费 ${formatIsoDate(next)}', 'Next ${formatIsoDate(next)}');
                        }(),
                        trailing: s.billing?.amount == null
                            ? null
                            : Text(
                                formatMoney(s.billing!.amount!, s.billing?.currency ?? 'CNY'),
                                style: tt.titleSmall?.copyWith(color: pal.accent, fontFeatures: AppleTokens.tabular),
                              ),
                        showChevron: true,
                        onTap: () {
                          final item = sync?.items[s.id];
                          if (item != null) widget.onOpenItem(item);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildYear(BuildContext context, Iterable<Item> items, bool compact) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final today = dateOnly(DateTime.now());
    return LayoutBuilder(
      builder: (ctx, box) {
        final cols = box.maxWidth >= 900 ? 4 : (box.maxWidth >= 560 ? 3 : 2);
        return ListView(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, AppleTokens.pageBottomPadding(context)),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  children: [
                    for (var row = 0; row < 12; row += cols) ...[
                      if (row > 0) const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var k = 0; k < cols; k++) ...[
                            if (k > 0) const SizedBox(width: 12),
                            Expanded(
                              child: row + k < 12
                                  ? () {
                                      final m = row + k + 1;
                                      final mStart = DateTime(_focus.year, m, 1);
                                      final gStart = startOfWeek(startOfMonth(mStart));
                                      final days = [for (var i = 0; i < 42; i++) addDays(gStart, i)];
                                      return AppleCard(
                                        padding: const EdgeInsets.all(12),
                                        onTap: () => setState(() {
                                          _focus = mStart;
                                          _selected = mStart;
                                          _tab = M3ScheduleTab.month;
                                        }),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              AppI18n.isEn ? shortMonthLabel(m) : '$m月',
                                              style: tt.titleSmall?.copyWith(color: pal.red),
                                            ),
                                            const SizedBox(height: 6),
                                            for (var w = 0; w < 6; w++)
                                              Row(
                                                children: [
                                                  for (var d = 0; d < 7; d++)
                                                    Expanded(
                                                      child: () {
                                                        final day = days[w * 7 + d];
                                                        final inM = day.month == m;
                                                        final isT = sameDay(day, today);
                                                        return Container(
                                                          height: 18,
                                                          alignment: Alignment.center,
                                                          decoration: isT
                                                              ? BoxDecoration(color: pal.red, shape: BoxShape.circle)
                                                              : null,
                                                          child: Text(
                                                            inM ? '${day.day}' : '',
                                                            style: TextStyle(
                                                              fontSize: 9.5,
                                                              color: isT ? Colors.white : pal.label,
                                                              fontFeatures: AppleTokens.tabular,
                                                            ),
                                                          ),
                                                        );
                                                      }(),
                                                    ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      );
                                    }()
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
