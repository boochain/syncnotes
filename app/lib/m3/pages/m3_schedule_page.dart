import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../calendar/billing.dart';
import '../../calendar/countdown.dart';
import '../../calendar/dates.dart';
import '../../calendar/lunar.dart';
import '../../calendar/model.dart';
import '../../calendar/occurrences.dart';
import '../../l10n/strings.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../widgets/countdown_widgets.dart';
import '../../widgets/ui.dart';
import '../m3_components.dart';
import '../m3_theme.dart';

enum M3ScheduleTab { month, agenda, countdowns, subscriptions, year }

/// Material 3 Expressive Calendar, Live Countdowns, and Subscription Ledger.
class M3SchedulePage extends StatefulWidget {
  const M3SchedulePage({
    super.key,
    this.initialTab,
    required this.onOpenItem,
  });

  final M3ScheduleTab? initialTab;
  final void Function(Item item) onOpenItem;

  @override
  State<M3SchedulePage> createState() => M3SchedulePageState();
}

class M3SchedulePageState extends State<M3SchedulePage> {
  late M3ScheduleTab _tab = widget.initialTab ?? M3ScheduleTab.month;
  DateTime _focus = dateOnly(DateTime.now());
  DateTime _selected = dateOnly(DateTime.now());
  bool _showLunar = true;
  String _cdStatus = 'all'; // all | upcoming | past | pinned
  CalendarRole? _cdRole;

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
      if (_tab == M3ScheduleTab.year) {
        _focus = DateTime(_focus.year + delta, _focus.month, 1);
      } else {
        _focus = addCalendarMonths(_focus, delta);
      }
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
      CalendarRole.event => context.t('新的日程', 'New event'),
      CalendarRole.countdown => context.t('新的倒计时', 'New countdown'),
      CalendarRole.important => context.t('新的重要日期', 'New important date'),
      CalendarRole.subscription => context.t('新的周期订阅', 'New subscription'),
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
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = M3Tokens.isCompact(context);
    final items = sync?.items.values ?? const <Item>[];
    final title = switch (_tab) {
      M3ScheduleTab.month => monthTitle(_focus),
      M3ScheduleTab.year => yearTitle(_focus),
      M3ScheduleTab.agenda => context.t('议程', 'Agenda'),
      M3ScheduleTab.countdowns => context.t('倒计时', 'Countdowns'),
      M3ScheduleTab.subscriptions => context.t('订阅账本', 'Subscriptions'),
    };

    final tabSwitcher = M3EConnectedButtonGroup<M3ScheduleTab>(
      selected: _tab,
      onSelected: (v) => setState(() => _tab = v),
      tonal: true,
      options: [
        M3EButtonOption(value: M3ScheduleTab.month, label: context.t('月历', 'Month')),
        M3EButtonOption(value: M3ScheduleTab.agenda, label: context.t('议程', 'Agenda')),
        M3EButtonOption(value: M3ScheduleTab.countdowns, label: context.t('倒计时', 'Countdowns')),
        M3EButtonOption(value: M3ScheduleTab.subscriptions, label: context.t('订阅', 'Subs')),
        M3EButtonOption(value: M3ScheduleTab.year, label: context.t('年览', 'Year')),
      ],
    );

    final navTitleRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: tt.headlineMedium?.copyWith(fontFeatures: M3Tokens.tabular)),
        if (_tab == M3ScheduleTab.month || _tab == M3ScheduleTab.year) ...[
          const SizedBox(width: 12),
          IconButton.filledTonal(
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            onPressed: () => _shift(-1),
          ),
          const SizedBox(width: 4),
          OutlinedButton(
            onPressed: _goToday,
            child: OpticalText(context.t('今天', 'Today')),
          ),
          const SizedBox(width: 4),
          IconButton.filledTonal(
            icon: const Icon(Icons.chevron_right_rounded, size: 20),
            onPressed: () => _shift(1),
          ),
        ],
      ],
    );

    final rightControls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilterChip(
          selected: _showLunar,
          label: OpticalText(context.t('农历', 'Lunar')),
          onSelected: (v) => setState(() => _showLunar = v),
        ),
        if (sync != null) ...[
          const SizedBox(width: 8),
          M3ESplitButton<CalendarRole>(
            key: const Key('m3ScheduleCreateBtn'),
            icon: Icons.add_rounded,
            label: context.t('新建', 'New'),
            onPrimaryPressed: () => unawaited(
              _createRole(
                sync,
                switch (_tab) {
                  M3ScheduleTab.countdowns => CalendarRole.countdown,
                  M3ScheduleTab.subscriptions => CalendarRole.subscription,
                  _ => CalendarRole.event,
                },
              ),
            ),
            menuTooltip: context.t('选择新建日程类型', 'Choose schedule type'),
            menuItems: [
              PopupMenuItem(value: CalendarRole.event, child: Text(context.t('新建普通日程', 'New event'))),
              PopupMenuItem(value: CalendarRole.countdown, child: Text(context.t('新建倒计时', 'New countdown'))),
              PopupMenuItem(value: CalendarRole.important, child: Text(context.t('新建重要日期', 'New important date'))),
              PopupMenuItem(value: CalendarRole.subscription, child: Text(context.t('新建周期订阅', 'New subscription'))),
            ],
            onMenuSelected: (r) => unawaited(_createRole(sync, r)),
          ),
        ],
      ],
    );

    return Column(
      key: const Key('m3PageSchedule'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 28, compact ? 12 : 20, compact ? 16 : 28, 12),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: LayoutBuilder(
                builder: (_, hc) {
                  // Authentic Google Calendar Desktop single-row toolbar on wide screens
                  if (hc.maxWidth >= 980) {
                    return Row(
                      children: [
                        navTitleRow,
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
                        spacing: 12,
                        runSpacing: 10,
                        children: [navTitleRow, rightControls],
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: tabSwitcher,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        Expanded(
          child: switch (_tab) {
            M3ScheduleTab.month => _buildMonthView(context, scheme, sync, items, compact),
            M3ScheduleTab.agenda => _buildAgendaView(context, sync, items, compact),
            M3ScheduleTab.countdowns => _buildCountdownsView(context, sync, items, compact),
            M3ScheduleTab.subscriptions => _buildSubscriptionsView(context, sync, items, compact),
            M3ScheduleTab.year => _buildYearView(context, compact),
          },
        ),
      ],
    );
  }

  Widget _buildMonthView(
    BuildContext context,
    ColorScheme scheme,
    SyncController? sync,
    Iterable<Item> items,
    bool compact,
  ) {
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = dateOnly(now);
    final gridStart = startOfWeek(startOfMonth(_focus));
    final days = [for (var i = 0; i < 42; i++) addDays(gridStart, i)];
    final allOcc = occurrencesInRange(items: items, start: days.first, end: days.last, today: now);
    final byDay = <String, List<CalendarOccurrence>>{};
    for (final o in allOcc) {
      byDay.putIfAbsent(formatIsoDate(o.date), () => []).add(o);
    }
    final selectedKey = formatIsoDate(_selected);
    final selectedOcc = byDay[selectedKey] ?? const <CalendarOccurrence>[];

    final monthCard = M3ExpressiveCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Center(
                      child: Text(
                        localizedWeekHeaderLabel(i),
                        style: tt.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const Divider(height: 8),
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
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() {
                          _selected = day;
                          if (!inMonth) _focus = day;
                        }),
                        child: Container(
                          height: compact ? 54 : 68,
                          margin: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: isSel && !isToday
                                ? scheme.secondaryContainer.withValues(alpha: 0.72)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: isToday
                                    ? BoxDecoration(color: scheme.primary, shape: BoxShape.circle)
                                    : null,
                                child: OpticalText(
                                  '${day.day}',
                                  softWrap: false,
                                  overflow: TextOverflow.visible,
                                  style: tt.titleSmall?.copyWith(
                                    color: isToday
                                        ? scheme.onPrimary
                                        : (inMonth
                                            ? scheme.onSurface
                                            : scheme.onSurfaceVariant.withValues(alpha: 0.45)),
                                    height: 1.15,
                                    fontFeatures: M3Tokens.tabular,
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
                                    color: scheme.onSurfaceVariant.withValues(alpha: inMonth ? 0.78 : 0.4),
                                  ),
                                ),
                              const SizedBox(height: 2),
                              if (dayItems.isNotEmpty)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (var k = 0; k < dayItems.length.clamp(0, 3); k++)
                                      Container(
                                        width: 5,
                                        height: 5,
                                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                        decoration: BoxDecoration(
                                          color: k == 0 ? scheme.primary : scheme.tertiary,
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

    final dayAgenda = M3ExpressiveCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sameDay(_selected, today) ? scheme.primary : scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: OpticalText(
                  '${_selected.day}',
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: tt.titleLarge?.copyWith(
                    color: sameDay(_selected, today) ? scheme.onPrimary : scheme.onSecondaryContainer,
                    height: 1.15,
                    fontFeatures: M3Tokens.tabular,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatIsoDate(_selected), style: tt.titleMedium?.copyWith(fontFeatures: M3Tokens.tabular)),
                    if (_showLunar && lunarCellLabel(_selected) != null)
                      Text(
                        '农历${lunarCellLabel(_selected)}',
                        style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              if (sync != null)
                IconButton.filledTonal(
                  tooltip: context.t('在这天新建日程', 'Add event on this day'),
                  icon: const Icon(Icons.add_rounded, size: 19),
                  onPressed: () => unawaited(_createRole(sync, CalendarRole.event)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (selectedOcc.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                context.t('这天暂无日程安排', 'No plans on this day'),
                style: tt.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            for (var i = 0; i < selectedOcc.length; i++) ...[
              if (i > 0) const Divider(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 4,
                  height: 36,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                title: Text(selectedOcc[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [
                    selectedOcc[i].allDay
                        ? context.t('全天', 'All day')
                        : (selectedOcc[i].startTime ?? context.t('全天', 'All day')),
                    selectedOcc[i].isTask
                        ? context.t('任务', 'Task')
                        : calendarRoleLabel(selectedOcc[i].role ?? CalendarRole.event),
                  ].join(' · '),
                ),
                onTap: () {
                  final item = sync?.items[selectedOcc[i].itemId];
                  if (item != null) widget.onOpenItem(item);
                },
              ),
            ],
        ],
      ),
    );

    return LayoutBuilder(
      builder: (ctx, box) {
        final sideBySide = box.maxWidth >= 860;
        return ListView(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, M3Tokens.pageBottomPadding(context)),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: sideBySide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: monthCard),
                          const SizedBox(width: 16),
                          Expanded(flex: 4, child: dayAgenda),
                        ],
                      )
                    : Column(
                        children: [
                          monthCard,
                          const SizedBox(height: 14),
                          dayAgenda,
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAgendaView(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final now = DateTime.now();
    final today = dateOnly(now);
    final occ = occurrencesInRange(items: items, start: today, end: addDays(today, 30), today: now);
    if (occ.isEmpty) {
      return M3EmptyState(
        icon: Icons.event_available_rounded,
        title: context.t('未来 30 天暂无日程', 'No events in the next 30 days'),
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, M3Tokens.pageBottomPadding(context)),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: M3GroupedList(
              title: context.t('未来 30 天 · ${occ.length} 项', 'Next 30 days · ${occ.length}'),
              children: [
                for (final o in occ)
                  ListTile(
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                      child: Text(
                        '${o.date.day}',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(fontFeatures: M3Tokens.tabular),
                      ),
                    ),
                    title: Text(o.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '${formatIsoDate(o.date)} · ${o.allDay ? context.t('全天', 'All day') : (o.startTime ?? '')} · ${o.isTask ? context.t('任务', 'Task') : calendarRoleLabel(o.role ?? CalendarRole.event)}',
                    ),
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

  Widget _buildCountdownsView(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return LiveCountdownTicker(
      builder: (ctx, now) {
        final all = activeCountdownEntries(items, now: now);
        final filtered = all.where((e) {
          final live = liveCountdown(e, now);
          if (live == null) return false;
          if (_cdStatus == 'upcoming' && live.isPast) return false;
          if (_cdStatus == 'past' && !live.isPast) return false;
          if (_cdStatus == 'pinned' && !e.pinned) return false;
          if (_cdRole != null && e.role != _cdRole) return false;
          return true;
        }).toList();

        return ListView(
          key: const Key('m3CountdownsList'),
          padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, M3Tokens.pageBottomPadding(context)),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        M3EFilterGroup<String>(
                          selected: _cdStatus,
                          onSelected: (id) => setState(() => _cdStatus = id),
                          options: [
                            M3EButtonOption(value: 'all', label: context.t('全部', 'All')),
                            M3EButtonOption(value: 'upcoming', label: context.t('进行中', 'Upcoming')),
                            M3EButtonOption(value: 'past', label: context.t('已过', 'Past')),
                            M3EButtonOption(value: 'pinned', label: context.t('已置顶', 'Pinned')),
                          ],
                        ),
                        M3EFilterGroup<CalendarRole?>(
                          selected: _cdRole,
                          onSelected: (r) => setState(() => _cdRole = r),
                          options: [
                            M3EButtonOption(value: null, label: context.t('全部类型', 'All types')),
                            for (final r in [
                              CalendarRole.event,
                              CalendarRole.countdown,
                              CalendarRole.important,
                              CalendarRole.subscription,
                            ])
                              M3EButtonOption(value: r, label: calendarRoleLabel(r)),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (filtered.isEmpty)
                      M3EmptyState(
                        icon: Icons.timer_outlined,
                        title: context.t('没有符合条件的倒计时', 'No countdowns found'),
                        message: context.t('在任意日程或新建菜单中开启「倒计时」即可自动在此实时读秒。', 'Enable countdown on any event or create a new countdown.'),
                      )
                    else
                      for (var i = 0; i < filtered.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        () {
                          final e = filtered[i];
                          final live = liveCountdown(e, now)!;
                          final hero = i == 0 && !live.isPast;
                          return M3ExpressiveCard(
                            color: hero ? scheme.primaryContainer : null,
                            padding: const EdgeInsets.all(20),
                            onTap: () {
                              final item = sync?.items[e.id];
                              if (item != null) widget.onOpenItem(item);
                            },
                            child: compact
                                ? Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        e.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: tt.titleMedium?.copyWith(
                                          color: hero ? scheme.onPrimaryContainer : scheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${formatIsoDate(live.target)} · ${calendarRoleLabel(e.role)}',
                                        style: tt.bodySmall?.copyWith(
                                          color: hero
                                              ? scheme.onPrimaryContainer.withValues(alpha: 0.78)
                                              : scheme.onSurfaceVariant,
                                          fontFeatures: M3Tokens.tabular,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        live.compactText,
                                        style: tt.headlineSmall?.copyWith(
                                          color: live.isPast
                                              ? scheme.onSurfaceVariant
                                              : (hero ? scheme.onPrimaryContainer : scheme.primary),
                                          fontFeatures: M3Tokens.tabular,
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              e.title,
                                              style: tt.titleMedium?.copyWith(
                                                color: hero ? scheme.onPrimaryContainer : scheme.onSurface,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              '${formatIsoDate(live.target)} · ${calendarRoleLabel(e.role)}',
                                              style: tt.bodySmall?.copyWith(
                                                color: hero
                                                    ? scheme.onPrimaryContainer.withValues(alpha: 0.78)
                                                    : scheme.onSurfaceVariant,
                                                fontFeatures: M3Tokens.tabular,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        live.compactText,
                                        style: tt.headlineSmall?.copyWith(
                                          color: live.isPast
                                              ? scheme.onSurfaceVariant
                                              : (hero ? scheme.onPrimaryContainer : scheme.primary),
                                          fontFeatures: M3Tokens.tabular,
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
        );
      },
    );
  }

  Widget _buildSubscriptionsView(BuildContext context, SyncController? sync, Iterable<Item> items, bool compact) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final subs = [
      for (final item in items)
        if (item.lifecycle == Lifecycle.active) CalendarEntry.fromItem(item),
    ].whereType<CalendarEntry>().where((e) => e.role == CalendarRole.subscription).toList();
    final totals = subscriptionTotals(subs, now);

    return ListView(
      padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 4, compact ? 16 : 28, M3Tokens.pageBottomPadding(context)),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (totals.isNotEmpty) ...[
                  M3ExpressiveCard(
                    color: scheme.secondaryContainer.withValues(alpha: 0.65),
                    child: Wrap(
                      spacing: 24,
                      runSpacing: 12,
                      children: [
                        for (final t in totals)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${t.currency} · ${t.count} ${context.t('项', 'subs')}', style: tt.labelMedium),
                              const SizedBox(height: 4),
                              Text(
                                '${formatMoney(t.monthlyAverage, t.currency)} / ${context.t('月', 'mo')}',
                                style: tt.headlineSmall?.copyWith(fontFeatures: M3Tokens.tabular),
                              ),
                              Text(
                                '${context.t('年均', 'Yearly')} ${formatMoney(t.yearlyAverage, t.currency)}',
                                style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: M3Tokens.tabular),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (subs.isEmpty)
                  M3EmptyState(
                    icon: Icons.autorenew_rounded,
                    title: context.t('还没有周期订阅', 'No subscriptions tracked'),
                  )
                else
                  M3GroupedList(
                    title: context.t('全部订阅 · ${subs.length}', 'All subscriptions · ${subs.length}'),
                    children: [
                      for (final s in subs)
                        ListTile(
                          leading: const Icon(Icons.autorenew_rounded),
                          title: Text(s.title),
                          subtitle: Text(
                            () {
                              final next = subscriptionNextCharge(s, now);
                              return next == null
                                  ? billingStatusLabel(subscriptionStatus(s, now))
                                  : '${context.t('下次扣费', 'Next')} ${formatIsoDate(next)} · ${billingStatusLabel(subscriptionStatus(s, now))}';
                            }(),
                          ),
                          trailing: s.billing?.amount == null
                              ? null
                              : Text(
                                  formatMoney(s.billing!.amount!, s.billing?.currency ?? 'CNY'),
                                  style: tt.titleSmall?.copyWith(color: scheme.primary, fontFeatures: M3Tokens.tabular),
                                ),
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

  Widget _buildYearView(BuildContext context, bool compact) {
    final tt = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: GridView.builder(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 28, 8, compact ? 16 : 28, M3Tokens.pageBottomPadding(context)),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: compact ? 180 : 240,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.45,
          ),
          itemCount: 12,
          itemBuilder: (ctx, i) {
            final m = i + 1;
            final isCur = _focus.year == DateTime.now().year && m == DateTime.now().month;
            return M3ExpressiveCard(
              color: isCur ? Theme.of(ctx).colorScheme.primaryContainer : null,
              onTap: () => setState(() {
                _focus = DateTime(_focus.year, m, 1);
                _tab = M3ScheduleTab.month;
              }),
              child: Center(
                child: Text(
                  shortMonthLabel(m),
                  style: tt.headlineSmall?.copyWith(
                    color: isCur ? Theme.of(ctx).colorScheme.onPrimaryContainer : null,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Brand-new Material 3 Expressive Schedule / Countdown / Subscription Editor.
class M3ScheduleEditorPage extends StatefulWidget {
  const M3ScheduleEditorPage({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;

  @override
  State<M3ScheduleEditorPage> createState() => M3ScheduleEditorPageState();
}

class M3ScheduleEditorPageState extends State<M3ScheduleEditorPage> {
  static const _stdCurrencies = ['CNY', 'USD', 'HKD', 'EUR', 'GBP', 'JPY', 'TWD'];

  late final CalendarEntry _orig = CalendarEntry.fromItem(widget.item) ??
      CalendarEntry(
        id: widget.item.id,
        title: widget.item.displayTitle,
        role: CalendarRole.event,
        startDate: dateOnly(DateTime.now()),
        allDay: true,
        timezone: CalendarEntry.defaultTimezone,
      );
  late final TextEditingController _title = TextEditingController(text: _orig.title);
  late final TextEditingController _notes = TextEditingController(text: _orig.notes);
  late final TextEditingController _amount = TextEditingController(
    text: _orig.billing?.amount == null ? '' : _orig.billing!.amount!.toString(),
  );
  late CalendarRole _role = _orig.role;
  late DateTime _start = _orig.startDate ?? dateOnly(DateTime.now());
  late DateTime? _end = _orig.endDate;
  late String? _startTime = _orig.startTime;
  late String? _endTime = _orig.endTime;
  late bool _allDay = _orig.allDay;
  late bool _pinned = _orig.pinned;
  late bool _countdownOn = _orig.countdownEnabled;
  late BillingCycle _cycle = _orig.billing?.cycle ?? BillingCycle.monthly;
  late String _currency = (_orig.billing?.currency ?? 'CNY').toUpperCase();
  Timer? _debounce;
  bool _dirty = false;
  bool _closing = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _title.dispose();
    _notes.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _mark() {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted && !_closing) unawaited(flush());
    });
  }

  static TimeOfDay _parseTod(String? hhmm, {int fallbackHour = 9}) {
    if (hhmm != null) {
      final parts = hhmm.split(':');
      if (parts.length == 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
          return TimeOfDay(hour: h, minute: m);
        }
      }
    }
    return TimeOfDay(hour: fallbackHour, minute: 0);
  }

  static String _formatTod(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  CalendarEntry _buildCurrentEntry() {
    final cleanTitle = _title.text.trim().isEmpty ? tr('未命名日程', 'Untitled') : _title.text.trim();
    final cleanNotes = _notes.text.trim();
    final parsedAmt = double.tryParse(_amount.text.trim());
    final effectiveEnd = _role == CalendarRole.subscription
        ? null
        : (_end != null && _end!.isBefore(_start) ? _start : _end);
    final baseCount = _orig.count ??
        CountInfo(
          enabled: _countdownOn,
          mode: CountMode.countdown,
          repeatYearly: _role == CalendarRole.important,
          showAge: _role == CalendarRole.important,
        );
    final nextCount = baseCount.copyWith(enabled: _countdownOn);
    final nextBilling = _role == CalendarRole.subscription
        ? (_orig.billing ?? const BillingInfo()).copyWith(
            cycle: _cycle,
            amount: parsedAmt,
            clearAmount: parsedAmt == null,
            currency: _currency,
          )
        : null;
    return _orig.copyWith(
      title: cleanTitle,
      role: _role,
      startDate: _start,
      endDate: effectiveEnd,
      clearEnd: effectiveEnd == null,
      allDay: _allDay,
      startTime: _allDay ? null : _startTime,
      clearStartTime: _allDay || _startTime == null,
      endTime: _allDay ? null : _endTime,
      clearEndTime: _allDay || _endTime == null,
      pinned: _pinned,
      notes: cleanNotes.isEmpty ? null : cleanNotes,
      clearNotes: cleanNotes.isEmpty,
      count: nextCount,
      billing: nextBilling,
      clearBilling: nextBilling == null,
    );
  }

  Future<void> flush() async {
    _debounce?.cancel();
    if (!_dirty) return;
    _dirty = false;
    final entry = _buildCurrentEntry();
    final payload = entry.toPayload();
    payload['title'] = entry.title;
    payload['text'] = entry.title;
    payload['notes'] = entry.notes;
    payload['end_date'] = entry.endDate == null ? null : formatIsoDate(entry.endDate!);
    if (entry.billing == null) payload['billing'] = null;
    await widget.sync.enqueueUpdate(widget.item.id, payload: payload);
  }

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    _debounce?.cancel();
    await flush();
    if (mounted) widget.onClose();
  }

  Future<void> _delete() async {
    if (_closing) return;
    final ok = await showM3ConfirmDialog(
      context: context,
      icon: Icons.delete_outline_rounded,
      destructive: true,
      title: context.t('移入回收站', 'Move to Trash'),
      message: context.t('确定要将这条日程移入回收站吗？', 'Move this schedule item to Trash?'),
      confirmLabel: context.t('移入回收站', 'Move to Trash'),
    );
    if (!ok || !mounted || _closing) return;
    _closing = true;
    _debounce?.cancel();
    _dirty = false;
    await widget.sync.trashItem(widget.item.id);
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final previewEntry = _buildCurrentEntry();
    final currencies = <String>[
      ..._stdCurrencies,
      if (!_stdCurrencies.contains(_currency)) _currency,
    ];

    return Scaffold(
      key: const Key('m3ScheduleEditor'),
      appBar: AppBar(
        leading: IconButton(
          key: const Key('m3ScheduleEditorBack'),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => unawaited(close()),
        ),
        title: Text(calendarRoleLabel(_role)),
        actions: [
          FilledButton.tonal(
            key: const Key('m3ScheduleEditorDone'),
            onPressed: () => unawaited(close()),
            child: OpticalText(context.t('保存', 'Save')),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: context.t('置顶', 'Pin'),
            icon: Icon(_pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: _pinned ? scheme.primary : null),
            onPressed: () => setState(() {
              _pinned = !_pinned;
              _mark();
            }),
          ),
          IconButton(
            tooltip: context.t('移入回收站', 'Trash'),
            icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
            onPressed: () => unawaited(_delete()),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: M3EConnectedButtonGroup<CalendarRole>(
                      selected: _role,
                      tonal: true,
                      onSelected: (r) => setState(() {
                        _role = r;
                        if (_role == CalendarRole.countdown) _countdownOn = true;
                        _mark();
                      }),
                      options: [
                        M3EButtonOption(value: CalendarRole.event, label: context.t('日程', 'Event')),
                        M3EButtonOption(value: CalendarRole.countdown, label: context.t('倒计时', 'Countdown')),
                        M3EButtonOption(value: CalendarRole.important, label: context.t('重要日', 'Important')),
                        M3EButtonOption(value: CalendarRole.subscription, label: context.t('订阅', 'Sub')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  M3ExpressiveCard(
                    child: Column(
                      children: [
                        TextField(
                          controller: _title,
                          onChanged: (_) {
                            _mark();
                            if (_countdownOn) setState(() {});
                          },
                          style: tt.headlineSmall,
                          decoration: InputDecoration(
                            hintText: context.t('输入标题…', 'Title…'),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _notes,
                          onChanged: (_) => _mark(),
                          maxLines: null,
                          minLines: 2,
                          decoration: InputDecoration(
                            hintText: context.t('添加备注…', 'Notes…'),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  M3GroupedList(
                    title: context.t('时间与倒计时', 'Time & Countdown'),
                    children: [
                      ListTile(
                        leading: const Icon(Icons.calendar_today_outlined),
                        title: Text(_role == CalendarRole.subscription ? context.t('起算日期', 'Start date') : context.t('开始日期', 'Start date')),
                        subtitle: Text(formatIsoDate(_start)),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _start,
                            firstDate: DateTime(1970),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null && mounted) {
                            final nextStart = dateOnly(picked);
                            final delta = daysBetween(_start, nextStart);
                            setState(() {
                              _start = nextStart;
                              if (_end != null) _end = addDays(_end!, delta);
                              _mark();
                            });
                          }
                        },
                      ),
                      if (_role != CalendarRole.subscription)
                        ListTile(
                          leading: const Icon(Icons.event_outlined),
                          title: Text(context.t('结束日期', 'End date')),
                          subtitle: Text(_end == null ? formatIsoDate(_start) : formatIsoDate(_end!)),
                          trailing: (_end != null && !sameDay(_end!, _start))
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () => setState(() {
                                    _end = _start;
                                    _mark();
                                  }),
                                )
                              : const Icon(Icons.chevron_right_rounded),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: (_end != null && !_end!.isBefore(_start)) ? _end! : _start,
                              firstDate: _start,
                              lastDate: DateTime(2100),
                            );
                            if (picked != null && mounted) {
                              setState(() {
                                _end = dateOnly(picked);
                                _mark();
                              });
                            }
                          },
                        ),
                      SwitchListTile(
                        secondary: const Icon(Icons.wb_sunny_outlined),
                        title: Text(context.t('全天', 'All day')),
                        value: _allDay,
                        onChanged: (v) => setState(() {
                          _allDay = v;
                          if (!v && _startTime == null) _startTime = '09:00';
                          _mark();
                        }),
                      ),
                      if (!_allDay) ...[
                        ListTile(
                          leading: const Icon(Icons.schedule_rounded),
                          title: Text(context.t('开始时间', 'Start time')),
                          subtitle: Text(_startTime ?? '09:00'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: _parseTod(_startTime, fallbackHour: 9),
                            );
                            if (picked != null && mounted) {
                              setState(() {
                                _startTime = _formatTod(picked);
                                _mark();
                              });
                            }
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.access_time_filled_outlined),
                          title: Text(context.t('结束时间', 'End time')),
                          subtitle: Text(_endTime ?? context.t('未设置', 'None')),
                          trailing: _endTime == null
                              ? const Icon(Icons.chevron_right_rounded)
                              : IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () => setState(() {
                                    _endTime = null;
                                    _mark();
                                  }),
                                ),
                          onTap: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: _parseTod(_endTime ?? _startTime, fallbackHour: 10),
                            );
                            if (picked != null && mounted) {
                              setState(() {
                                _endTime = _formatTod(picked);
                                _mark();
                              });
                            }
                          },
                        ),
                      ],
                      SwitchListTile(
                        secondary: const Icon(Icons.timer_outlined),
                        title: Text(context.t('开启倒计时', 'Enable countdown')),
                        subtitle: Text(context.t('在「今日」与「倒计时」工作区实时读秒显示', 'Show live ticking readout in Today & Countdowns')),
                        value: _countdownOn,
                        onChanged: (v) => setState(() {
                          _countdownOn = v;
                          _mark();
                        }),
                      ),
                      if (_countdownOn) CountdownEditorPreview(entry: previewEntry),
                    ],
                  ),
                  if (_role == CalendarRole.subscription) ...[
                    const SizedBox(height: 16),
                    M3GroupedList(
                      title: context.t('订阅账单', 'Subscription Billing'),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _amount,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => _mark(),
                                  decoration: InputDecoration(
                                    labelText: context.t('金额', 'Amount'),
                                    prefixIcon: const Icon(Icons.payments_outlined),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              DropdownButton<String>(
                                value: _currency,
                                items: [
                                  for (final code in currencies)
                                    DropdownMenuItem(
                                      value: code,
                                      child: Text(switch (code) {
                                        'CNY' => 'CNY ¥',
                                        'USD' => 'USD \$',
                                        'EUR' => 'EUR €',
                                        'GBP' => 'GBP £',
                                        'JPY' => 'JPY ¥',
                                        _ => code,
                                      }),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() {
                                      _currency = v;
                                      _mark();
                                    });
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final c in [BillingCycle.monthly, BillingCycle.quarterly, BillingCycle.yearly, BillingCycle.weekly])
                                ChoiceChip(
                                  label: OpticalText(billingCycleLabel(c)),
                                  selected: _cycle == c,
                                  onSelected: (_) => setState(() {
                                    _cycle = c;
                                    _mark();
                                  }),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
