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
import 'studio_schedule_editor.dart';
import '../../sync/controller.dart';
import '../../sync/models.dart';
import '../../widgets/countdown_widgets.dart';
import '../../widgets/ui.dart';
import '../studio_primitives.dart';
import '../studio_theme.dart';

enum StudioCalTab { month, agenda, countdowns, subscriptions, year }

/// Full-Bleed Notion Calendar × Apple Calendar Workspace:
/// - Desktop (>= 860px): 100% edge-to-edge 6-row grid filling every vertical pixel
///   with REAL READABLE EVENT TITLE PILLS inside day cells (not tiny mystery dots!),
///   plus a crisp 316px right Day & Event Inspector.
/// - Mobile (< 860px): Compact month grid on top + scrollable Day Agenda below.
class StudioCalendarView extends StatefulWidget {
  const StudioCalendarView({
    super.key,
    required this.onOpenCalendarItem,
  });

  final void Function(Item item) onOpenCalendarItem;

  @override
  State<StudioCalendarView> createState() => StudioCalendarViewState();
}

class StudioCalendarViewState extends State<StudioCalendarView> {
  StudioCalTab _tab = StudioCalTab.month;
  DateTime _focus = dateOnly(DateTime.now());
  DateTime _selected = dateOnly(DateTime.now());
  bool _showLunar = true;

  void _shift(int delta) {
    setState(() {
      _focus = _tab == StudioCalTab.year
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
    if (mounted) widget.onOpenCalendarItem(item);
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final sync = AppScope.maybeOf(context);
    final compact = StudioTokens.isCompact(context);
    final items = sync?.items.values ?? const <Item>[];

    final title = switch (_tab) {
      StudioCalTab.month => monthTitle(_focus),
      StudioCalTab.year => yearTitle(_focus),
      StudioCalTab.agenda => context.t('议程', 'Agenda'),
      StudioCalTab.countdowns => context.t('倒计时', 'Countdowns'),
      StudioCalTab.subscriptions => context.t('订阅账本', 'Subscriptions'),
    };

    final navControls = (_tab == StudioCalTab.month || _tab == StudioCalTab.year)
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              StudioIconButton(icon: CupertinoIcons.chevron_left, size: 28, iconSize: 14, onPressed: () => _shift(-1)),
              StudioButton(
                variant: StudioBtnVariant.ghost,
                height: 28,
                label: context.t('今天', 'Today'),
                onPressed: _goToday,
              ),
              StudioIconButton(icon: CupertinoIcons.chevron_right, size: 28, iconSize: 14, onPressed: () => _shift(1)),
            ],
          )
        : null;

    final switcher = StudioSegmented<StudioCalTab>(
      selected: _tab,
      onSelected: (v) => setState(() => _tab = v),
      options: [
        StudioOption(value: StudioCalTab.month, label: context.t('月历', 'Month')),
        StudioOption(value: StudioCalTab.agenda, label: context.t('议程', 'Agenda')),
        StudioOption(value: StudioCalTab.countdowns, label: context.t('倒计时', 'Countdowns')),
        StudioOption(value: StudioCalTab.subscriptions, label: context.t('订阅', 'Subs')),
        StudioOption(value: StudioCalTab.year, label: context.t('年览', 'Year')),
      ],
    );

    final createBtn = sync == null
        ? const SizedBox.shrink()
        : PopupMenuButton<CalendarRole>(
            tooltip: context.t('新建日程类型', 'Create schedule item'),
            onSelected: (r) => unawaited(_createRole(sync, r)),
            itemBuilder: (ctx) => [
              PopupMenuItem(value: CalendarRole.event, child: OpticalText(ctx.t('新建普通日程', 'New event'))),
              PopupMenuItem(value: CalendarRole.countdown, child: OpticalText(ctx.t('新建倒计时', 'New countdown'))),
              PopupMenuItem(value: CalendarRole.important, child: OpticalText(ctx.t('新建重要日期', 'New milestone'))),
              PopupMenuItem(value: CalendarRole.subscription, child: OpticalText(ctx.t('新建周期订阅', 'New subscription'))),
            ],
            child: IgnorePointer(
              child: StudioButton(
                key: const Key('studioCalCreateBtn'),
                height: 30,
                icon: CupertinoIcons.plus,
                label: context.t('新建', 'New'),
                onPressed: () {},
              ),
            ),
          );

    return Column(
      key: const Key('studioPageCalendar'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact)
          StudioPaneHeader(
            title: title,
            center: switcher,
            trailing: [
              ?navControls,
              StudioButton(
                variant: _showLunar ? StudioBtnVariant.subtle : StudioBtnVariant.ghost,
                height: 30,
                label: context.t('农历', 'Lunar'),
                onPressed: () => setState(() => _showLunar = !_showLunar),
              ),
              createBtn,
            ],
          )
        else
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.divider))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.ink, fontFeatures: StudioTokens.tabular)),
                    const Spacer(),
                    ?navControls,
                  ],
                ),
                const SizedBox(height: 8),
                switcher,
              ],
            ),
          ),
        Expanded(
          child: switch (_tab) {
            StudioCalTab.month => _buildMonth(context, sync, items, compact),
            StudioCalTab.agenda => _buildAgenda(context, sync, items, compact),
            StudioCalTab.countdowns => _buildCountdowns(context, sync, items, compact),
            StudioCalTab.subscriptions => _buildSubscriptions(context, sync, items, compact),
            StudioCalTab.year => _buildYear(context, compact),
          },
        ),
      ],
    );
  }

  Widget _buildMonth(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final p = StudioPalette.of(context);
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

    return LayoutBuilder(
      builder: (ctx, box) {
        final fullBleedDesktop = box.maxWidth >= StudioTokens.splitDetailBreak;

        final dayInspector = Container(
          color: fullBleedDesktop ? p.listPane : p.canvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatIsoDate(_selected),
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink, fontFeatures: StudioTokens.tabular),
                          ),
                          if (_showLunar && lunarCellLabel(_selected) != null)
                            Text(
                              '农历${lunarCellLabel(_selected)}',
                              style: TextStyle(fontSize: 12, color: p.ink3),
                            ),
                        ],
                      ),
                    ),
                    if (sync != null && fullBleedDesktop)
                      StudioIconButton(
                        tooltip: context.t('添加日程', 'Add event'),
                        icon: CupertinoIcons.plus,
                        active: true,
                        onPressed: () => unawaited(_createRole(sync, CalendarRole.event)),
                      ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.divider),
              Expanded(
                child: selectedOcc.isEmpty
                    ? StudioEmpty(
                        icon: CupertinoIcons.calendar,
                        title: context.t('当日暂无日程', 'No events on this day'),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          10,
                          12,
                          compact ? StudioTokens.mobileTabHeight + MediaQuery.paddingOf(context).bottom + 20 : 20,
                        ),
                        itemCount: selectedOcc.length,
                        separatorBuilder: (_, _) => Divider(height: 1, color: p.divider),
                        itemBuilder: (_, idx) {
                          final o = selectedOcc[idx];
                          return InkWell(
                            borderRadius: BorderRadius.circular(p.controlRadius),
                            hoverColor: p.hover,
                            onTap: () {
                              final it = sync?.items[o.itemId];
                              if (it != null) widget.onOpenCalendarItem(it);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 3,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: o.isTask ? p.ink2 : p.accent,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          o.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink),
                                        ),
                                        Text(
                                          [
                                            o.allDay ? context.t('全天', 'All day') : (o.startTime ?? ''),
                                            o.isTask ? context.t('待办', 'Task') : calendarRoleLabel(o.role ?? CalendarRole.event),
                                          ].where((s) => s.isNotEmpty).join(' · '),
                                          style: TextStyle(fontSize: 11.5, color: p.ink3),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(CupertinoIcons.chevron_forward, size: 13, color: p.ink3),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );

        if (fullBleedDesktop) {
          // 100% FULL-BLEED Notion Calendar / Apple Calendar edge-to-edge month grid!
          final weekHeader = Container(
            height: 30,
            decoration: BoxDecoration(
              color: p.canvas,
              border: Border(bottom: BorderSide(color: p.divider)),
            ),
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: OpticalText(
                        localizedWeekHeaderLabel(i),
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.ink3),
                      ),
                    ),
                  ),
              ],
            ),
          );

          final fullGrid = Column(
            children: [
              weekHeader,
              for (var w = 0; w < 6; w++)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var d = 0; d < 7; d++)
                        Expanded(
                          child: () {
                            final day = days[w * 7 + d];
                            final inMonth = day.month == _focus.month;
                            final isToday = sameDay(day, today);
                            final isSel = sameDay(day, _selected);
                            final lunar = _showLunar ? lunarCellLabel(day) : null;
                            final dayEvents = byDay[formatIsoDate(day)] ?? const [];
                            return InkWell(
                              onTap: () => setState(() {
                                _selected = day;
                                if (!inMonth) _focus = day;
                              }),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(6, 5, 6, 4),
                                decoration: BoxDecoration(
                                  color: isSel && !isToday
                                      ? p.selected.withValues(alpha: 0.45)
                                      : (inMonth ? p.canvas : p.listPane.withValues(alpha: 0.55)),
                                  border: Border(
                                    right: d < 6 ? BorderSide(color: p.divider) : BorderSide.none,
                                    bottom: w < 5 ? BorderSide(color: p.divider) : BorderSide.none,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 24,
                                          height: 24,
                                          alignment: Alignment.center,
                                          decoration: isToday ? BoxDecoration(color: p.accent, shape: BoxShape.circle) : null,
                                          child: OpticalText(
                                            '${day.day}',
                                            softWrap: false,
                                            overflow: TextOverflow.visible,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                                              color: isToday ? p.onAccent : (inMonth ? p.ink : p.ink3),
                                              height: 1.15,
                                              fontFeatures: StudioTokens.tabular,
                                            ),
                                          ),
                                        ),
                                        const Spacer(),
                                        if (lunar != null)
                                          Text(
                                            lunar,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: inMonth ? p.ink3 : p.ink3.withValues(alpha: 0.5),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    // REAL READABLE EVENT PILLS directly inside desktop day cells!
                                    for (final ev in dayEvents.take(3))
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 2),
                                        child: GestureDetector(
                                          onTap: () {
                                            final it = sync?.items[ev.itemId];
                                            if (it != null) widget.onOpenCalendarItem(it);
                                          },
                                          child: Container(
                                            height: 19,
                                            padding: const EdgeInsets.symmetric(horizontal: 5),
                                            decoration: BoxDecoration(
                                              color: ev.isTask ? p.fill : p.accentSoft,
                                              borderRadius: BorderRadius.circular(4),
                                              border: Border(
                                                left: BorderSide(
                                                  color: ev.isTask ? p.ink2 : p.accent,
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                            alignment: Alignment.centerLeft,
                                            child: OpticalText(
                                              ev.title,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                                color: ev.isTask ? p.ink2 : p.accent,
                                                height: 1.15,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (dayEvents.length > 3)
                                      Text(
                                        '+${dayEvents.length - 3}',
                                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: p.ink3),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }(),
                        ),
                    ],
                  ),
                ),
            ],
          );

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: fullGrid),
              VerticalDivider(width: 1, thickness: 1, color: p.divider),
              SizedBox(width: 300, child: dayInspector),
            ],
          );
        }

        // Mobile / Tablet: Compact Month Grid on Top + Selected Day Agenda Below
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: Center(
                            child: Text(
                              localizedWeekHeaderLabel(i),
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3),
                            ),
                          ),
                        ),
                    ],
                  ),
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
                              final hasEv = (byDay[formatIsoDate(day)] ?? const []).isNotEmpty;
                              return InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() {
                                  _selected = day;
                                  if (!inMonth) _focus = day;
                                }),
                                child: SizedBox(
                                  height: 44,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        width: 26,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: isToday
                                            ? BoxDecoration(color: p.accent, shape: BoxShape.circle)
                                            : isSel
                                                ? BoxDecoration(color: p.selected, shape: BoxShape.circle)
                                                : null,
                                        child: OpticalText(
                                          '${day.day}',
                                          softWrap: false,
                                          overflow: TextOverflow.visible,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: isToday || isSel ? FontWeight.w600 : FontWeight.w400,
                                            color: isToday ? p.onAccent : (inMonth ? p.ink : p.ink3),
                                            height: 1.15,
                                            fontFeatures: StudioTokens.tabular,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Container(
                                        width: 4,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: hasEv ? p.accent : Colors.transparent,
                                          shape: BoxShape.circle,
                                        ),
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
            ),
            Divider(height: 1, color: p.divider),
            Expanded(child: dayInspector),
          ],
        );
      },
    );
  }

  Widget _buildAgenda(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final p = StudioPalette.of(context);
    final now = DateTime.now();
    final today = dateOnly(now);
    final occ = occurrencesInRange(items: items, start: today, end: addDays(today, 30), today: now);
    if (occ.isEmpty) {
      return StudioEmpty(icon: CupertinoIcons.calendar, title: context.t('未来 30 天暂无议程', 'No upcoming events'));
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 32,
        14,
        compact ? 16 : 32,
        compact ? StudioTokens.mobileTabHeight + MediaQuery.paddingOf(context).bottom + 24 : 32,
      ),
      itemCount: occ.take(60).length,
      separatorBuilder: (_, _) => Divider(height: 1, color: p.divider),
      itemBuilder: (_, idx) {
        final o = occ[idx];
        return InkWell(
          onTap: () {
            final it = sync?.items[o.itemId];
            if (it != null) widget.onOpenCalendarItem(it);
          },
          hoverColor: p.hover,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    formatIsoDate(o.date),
                    style: TextStyle(fontSize: 12.5, color: p.ink3, fontFeatures: StudioTokens.tabular),
                  ),
                ),
                Container(width: 3, height: 18, decoration: BoxDecoration(color: o.isTask ? p.ink2 : p.accent, borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(o.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: p.ink)),
                ),
                Text(
                  o.allDay ? context.t('全天', 'All day') : (o.startTime ?? ''),
                  style: TextStyle(fontSize: 12, color: p.ink3, fontFeatures: StudioTokens.tabular),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCountdowns(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final p = StudioPalette.of(context);
    final entries = activeCountdownEntries(items, now: DateTime.now());
    if (entries.isEmpty) {
      return StudioEmpty(
        icon: CupertinoIcons.timer,
        title: context.t('还没有倒计时', 'No countdowns'),
        action: sync == null
            ? null
            : StudioButton(
                icon: CupertinoIcons.plus,
                label: context.t('新建倒计时', 'New Countdown'),
                onPressed: () => unawaited(_createRole(sync, CalendarRole.countdown)),
              ),
      );
    }
    return LiveCountdownTicker(
      builder: (_, tickNow) => ListView.separated(
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 32,
          14,
          compact ? 16 : 32,
          compact ? StudioTokens.mobileTabHeight + MediaQuery.paddingOf(context).bottom + 24 : 32,
        ),
        itemCount: entries.length,
        separatorBuilder: (_, _) => Divider(height: 1, color: p.divider),
        itemBuilder: (_, idx) {
          final e = entries[idx];
          final live = liveCountdown(e, tickNow);
          if (live == null) return const SizedBox.shrink();
          return InkWell(
            onTap: () {
              final it = sync?.items[e.id];
              if (it != null) widget.onOpenCalendarItem(it);
            },
            hoverColor: p.hover,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink)),
                        const SizedBox(height: 3),
                        Text(
                          '${formatIsoDate(live.target)} · ${calendarRoleLabel(e.role)}',
                          style: TextStyle(fontSize: 12, color: p.ink3, fontFeatures: StudioTokens.tabular),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    live.compactText,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: live.isPast ? p.ink3 : p.accent,
                      fontFeatures: StudioTokens.tabular,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSubscriptions(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final p = StudioPalette.of(context);
    final now = DateTime.now();
    final subs = [
      for (final i in items)
        if (i.lifecycle == Lifecycle.active) CalendarEntry.fromItem(i),
    ].whereType<CalendarEntry>().where((e) => e.role == CalendarRole.subscription).toList();
    final totals = subscriptionTotals(subs, now);
    if (subs.isEmpty) {
      return StudioEmpty(
        icon: CupertinoIcons.arrow_2_circlepath,
        title: context.t('还没有周期订阅', 'No subscriptions'),
        action: sync == null
            ? null
            : StudioButton(
                icon: CupertinoIcons.plus,
                label: context.t('新建订阅', 'New Subscription'),
                onPressed: () => unawaited(_createRole(sync, CalendarRole.subscription)),
              ),
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 32,
        16,
        compact ? 16 : 32,
        compact ? StudioTokens.mobileTabHeight + MediaQuery.paddingOf(context).bottom + 24 : 32,
      ),
      children: [
        if (totals.isNotEmpty) ...[
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              for (final t in totals)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t('月均支出 (${t.currency})', 'Monthly (${t.currency})'),
                      style: TextStyle(fontSize: 12, color: p.ink3),
                    ),
                    Text(
                      formatMoney(t.monthlyAverage, t.currency),
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: p.ink, fontFeatures: StudioTokens.tabular),
                    ),
                  ],
                ),
            ],
          ),
          Divider(height: 28, color: p.divider),
        ],
        for (var i = 0; i < subs.length; i++) ...[
          if (i > 0) Divider(height: 1, color: p.divider),
          InkWell(
            onTap: () {
              final it = sync?.items[subs[i].id];
              if (it != null) widget.onOpenCalendarItem(it);
            },
            hoverColor: p.hover,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(subs[i].title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.ink)),
                        Text(
                          () {
                            final next = subscriptionNextCharge(subs[i], now);
                            return next == null
                                ? billingStatusLabel(subscriptionStatus(subs[i], now))
                                : context.t('下次续费 ${formatIsoDate(next)}', 'Next ${formatIsoDate(next)}');
                          }(),
                          style: TextStyle(fontSize: 12, color: p.ink3, fontFeatures: StudioTokens.tabular),
                        ),
                      ],
                    ),
                  ),
                  if (subs[i].billing?.amount != null)
                    Text(
                      formatMoney(subs[i].billing!.amount!, subs[i].billing?.currency ?? 'CNY'),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink, fontFeatures: StudioTokens.tabular),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildYear(BuildContext context, bool compact) {
    final p = StudioPalette.of(context);
    final today = dateOnly(DateTime.now());
    return LayoutBuilder(
      builder: (_, box) {
        final cols = box.maxWidth >= 900 ? 4 : (box.maxWidth >= 560 ? 3 : 2);
        return ListView(
          padding: EdgeInsets.fromLTRB(
            compact ? 14 : 24,
            14,
            compact ? 14 : 24,
            compact ? StudioTokens.mobileTabHeight + MediaQuery.paddingOf(context).bottom + 24 : 24,
          ),
          children: [
            for (var row = 0; row < 12; row += cols) ...[
              if (row > 0) const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var k = 0; k < cols; k++) ...[
                    if (k > 0) const SizedBox(width: 16),
                    Expanded(
                      child: row + k < 12
                          ? () {
                              final m = row + k + 1;
                              final mStart = DateTime(_focus.year, m, 1);
                              final gStart = startOfWeek(startOfMonth(mStart));
                              final days = [for (var i = 0; i < 42; i++) addDays(gStart, i)];
                              return InkWell(
                                borderRadius: BorderRadius.circular(p.cardRadius),
                                onTap: () => setState(() {
                                  _focus = mStart;
                                  _selected = mStart;
                                  _tab = StudioCalTab.month;
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        AppI18n.isEn ? shortMonthLabel(m) : '$m月',
                                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.accent),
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
                                                    decoration: isT ? BoxDecoration(color: p.accent, shape: BoxShape.circle) : null,
                                                    child: Text(
                                                      inM ? '${day.day}' : '',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: isT ? p.onAccent : p.ink,
                                                        fontFeatures: StudioTokens.tabular,
                                                      ),
                                                    ),
                                                  );
                                                }(),
                                              ),
                                          ],
                                        ),
                                    ],
                                  ),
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
        );
      },
    );
  }
}

/// Clean schedule editor host delegating to [StudioScheduleEditor].
class StudioScheduleEditorHost extends StatelessWidget {
  const StudioScheduleEditorHost({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return StudioScheduleEditor(sync: sync, item: item, onClose: onClose);
  }
}
