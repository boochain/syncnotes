import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../calendar/billing.dart';
import '../calendar/colors.dart';
import '../calendar/countdown.dart';
import '../calendar/dates.dart';
import '../calendar/lunar.dart';
import '../calendar/model.dart';
import '../calendar/occurrences.dart';
import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/actions.dart';
import '../tasks/lists.dart';
import '../tasks/model.dart';
import '../tasks/plan.dart';
import '../tasks/progress.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/countdown_widgets.dart';
import '../widgets/progress_ring.dart';
import '../widgets/stage.dart';
import '../widgets/ui.dart';
import 'calendar_page.dart';
import 'inbox_actions.dart';
import 'task_quick_add.dart';

const _tabularFigures = <FontFeature>[FontFeature.tabularFigures()];

/// Comprehensive Planning Dashboard ("总览"): brings together today's schedule,
/// live countdowns, focus tasks, subscriptions, and recent notes on one calm,
/// spacious Apple/Things 3 command center where every card and section jumps
/// directly to its dedicated detail view.
class OverviewPage extends StatelessWidget {
  const OverviewPage({
    super.key,
    required this.onOpenCalendarView,
    required this.onOpenTasksList,
    required this.onOpenInbox,
    required this.onOpenPage,
    required this.onOpenTask,
    required this.onOpenCalendar,
  });

  final void Function(CalendarViewKind view, {bool focusToday}) onOpenCalendarView;
  final void Function(SmartList list) onOpenTasksList;
  final VoidCallback onOpenInbox;
  final void Function(Item page) onOpenPage;
  final void Function(Item task) onOpenTask;
  final void Function(Item item) onOpenCalendar;

  String _todayLine(DateTime now) {
    if (AppI18n.isEn) {
      const weekEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
      return '${shortMonthLabel(now.month)} ${now.day}, ${weekEn[now.weekday - 1]}';
    }
    const week = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final lunar = lunarCellLabel(now);
    return '${now.month}月${now.day}日 ${week[now.weekday - 1]}${lunar == null ? '' : ' · 农历$lunar'}';
  }

  Future<void> _createTask(BuildContext context, SyncController sync) async {
    final quick = await promptQuickTask(context);
    if (quick == null || quick.title.isEmpty || !context.mounted) return;
    final item = await sync.createTask(title: quick.title);
    if (quick.dueAt != null || quick.importance != TaskImportance.none || quick.recur != null) {
      final task = TaskRecord.fromItem(item);
      if (quick.dueAt != null) {
        task.dueAt = quick.dueAt;
        task.allDay = quick.allDay;
      }
      task.importance = quick.importance;
      if (quick.recur != null) setTaskRecur(task, quick.recur!);
      await sync.enqueueUpdate(item.id, payload: task.toPayload());
    }
    if (context.mounted && quick.openEditor) onOpenTask(item);
  }

  Future<void> _createCalendar(BuildContext context, SyncController sync, CalendarRole role) async {
    final today = dateOnly(DateTime.now());
    final start = role == CalendarRole.countdown ? addDays(today, 1) : today;
    final title = switch (role) {
      CalendarRole.event => tr('新的日程', 'New event'),
      CalendarRole.subscription => tr('新的订阅', 'New subscription'),
      CalendarRole.important => tr('新的重要日期', 'New important date'),
      CalendarRole.countdown => tr('新的倒计时', 'New countdown'),
    };
    final payload = <String, dynamic>{
      'start_date': formatIsoDate(start),
      if (role != CalendarRole.subscription) 'end_date': formatIsoDate(start),
      'all_day': true,
      'timezone': CalendarEntry.defaultTimezone,
      'reminders': const [0, 1, 7],
      if (role == CalendarRole.important) ...{
        'pinned': true,
        'recur': const RecurRule(freq: RecurFreq.yearly).toJson(),
        'count': const CountInfo(repeatYearly: true, showAge: true).toJson(),
      },
      if (role == CalendarRole.countdown) 'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
      if (role == CalendarRole.subscription)
        'billing': const BillingInfo(cycle: BillingCycle.monthly, currency: 'CNY').toJson(),
    };
    final item = await sync.createCalendar(title: title, role: role, payload: payload);
    if (context.mounted) onOpenCalendar(item);
  }

  Future<void> _createPage(BuildContext context, SyncController sync) async {
    final name = await promptText(
      context: context,
      title: context.t('新建页面', 'New page'),
      label: context.t('标题', 'Title'),
      fieldKey: const Key('noteTitleField'),
      submitKey: const Key('noteCreateSubmit'),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    final item = await sync.createNote(title: name);
    if (context.mounted) onOpenPage(item);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final hPad = wide ? PageInsets.desktop : PageInsets.mobile;
    final now = DateTime.now();
    final today = dateOnly(now);

    final allItems = sync?.items.values ?? const <Item>[];
    final byTaskId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final taskCounts = overviewCounts(byTaskId, now: now);
    final openTasks = byTaskId.values.where((t) => t.isOpen).length;
    final focusTasks = <TaskRecord>[
      ...selectTasks(byId: byTaskId, list: SmartList.overdue, now: now),
      ...selectTasks(byId: byTaskId, list: SmartList.today, now: now),
      ...selectTasks(byId: byTaskId, list: SmartList.inProgress, now: now),
      ...selectTasks(byId: byTaskId, list: SmartList.incomplete, now: now),
    ];
    final seenTask = <String>{};
    final uniqueFocusTasks = <TaskRecord>[
      for (final t in focusTasks)
        if (seenTask.add(t.id)) t,
    ];

    final todayOcc = occurrencesInRange(
      items: allItems,
      start: today,
      end: today,
      today: now,
    ).where((o) => !o.isTask && o.role != CalendarRole.subscription).toList();
    final upcomingOcc = todayOcc.isNotEmpty
        ? const <CalendarOccurrence>[]
        : occurrencesInRange(
            items: allItems,
            start: addDays(today, 1),
            end: addDays(today, 7),
            today: now,
          ).where((o) => !o.isTask && o.role != CalendarRole.subscription).toList();
    final scheduleOcc = todayOcc.isNotEmpty ? todayOcc : upcomingOcc;
    final showingUpcoming = todayOcc.isEmpty && upcomingOcc.isNotEmpty;

    final countdowns = activeCountdownEntries(allItems, now: now);
    final upcomingCountdowns = countdowns.where((e) => !(liveCountdown(e, now)?.isPast ?? false)).toList();

    final subscriptions = [
      for (final item in allItems)
        if (item.lifecycle == Lifecycle.active) CalendarEntry.fromItem(item),
    ].whereType<CalendarEntry>().where((e) => e.role == CalendarRole.subscription).toList()
      ..sort((a, b) {
        final na = subscriptionNextCharge(a, now);
        final nb = subscriptionNextCharge(b, now);
        if (na == null && nb == null) return a.title.compareTo(b.title);
        if (na == null) return 1;
        if (nb == null) return -1;
        return na.compareTo(nb);
      });
    final subTotals = subscriptionTotals(subscriptions, now);
    final activeSubCount = subscriptions.where((s) {
      final st = subscriptionStatus(s, now);
      return st == BillingStatus.active || st == BillingStatus.trial || st == BillingStatus.pending;
    }).length;

    final recentPages = [
      for (final item in allItems)
        if (item.lifecycle == Lifecycle.active && isNoteType(item.type) && !isTemplate(item)) item,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final createBtn = sync == null
        ? null
        : PopupMenuButton<String>(
            key: const Key('overviewCreate'),
            tooltip: context.t('快速新建', 'Quick create'),
            position: PopupMenuPosition.under,
            offset: const Offset(0, 6),
            onSelected: (v) {
              switch (v) {
                case 'task':
                  unawaited(_createTask(context, sync));
                case 'event':
                  unawaited(_createCalendar(context, sync, CalendarRole.event));
                case 'countdown':
                  unawaited(_createCalendar(context, sync, CalendarRole.countdown));
                case 'subscription':
                  unawaited(_createCalendar(context, sync, CalendarRole.subscription));
                case 'page':
                  unawaited(_createPage(context, sync));
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'task',
                child: Row(children: [Icon(AppIcons.tasks(), size: 16), const SizedBox(width: 10), Text(tr('新建任务', 'New task'))]),
              ),
              PopupMenuItem(
                value: 'event',
                child: Row(children: [Icon(AppIcons.calendar(), size: 16), const SizedBox(width: 10), Text(tr('新建日程', 'New event'))]),
              ),
              PopupMenuItem(
                value: 'countdown',
                child: Row(children: [Icon(AppIcons.inProgress, size: 16), const SizedBox(width: 10), Text(tr('新建倒计时', 'New countdown'))]),
              ),
              PopupMenuItem(
                value: 'subscription',
                child: Row(children: [Icon(AppIcons.pin, size: 16), const SizedBox(width: 10), Text(tr('新建订阅', 'New subscription'))]),
              ),
              const PopupMenuDivider(height: 8),
              PopupMenuItem(
                value: 'page',
                child: Row(children: [Icon(AppIcons.page, size: 16), const SizedBox(width: 10), Text(tr('新建页面', 'New page'))]),
              ),
            ],
            child: PrimaryActionChip(label: context.t('新建', 'New'), compact: !wide, menu: true),
          );

    return PageFrame(
      pageKey: const Key('pageOverview'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CenteredHeader(
            title: context.t('总览', 'Overview'),
            showTitle: wide,
            status: Text(_todayLine(now), maxLines: 1, overflow: TextOverflow.ellipsis),
            action: wide ? createBtn : null,
            controls: const [],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final twoCol = constraints.maxWidth >= 820;
                final fourKpi = constraints.maxWidth >= 680;
                final kpis = <Widget>[
                  _KpiCard(
                    key: const Key('overviewKpi-today'),
                    icon: AppIcons.calendar(),
                    accent: colors.accent,
                    label: context.t('今日日程', 'Today'),
                    value: '${todayOcc.length}',
                    detail: todayOcc.isEmpty
                        ? context.t('今日暂无安排', 'Clear schedule')
                        : todayOcc.first.title,
                    onTap: () => onOpenCalendarView(CalendarViewKind.month, focusToday: true),
                  ),
                  _KpiCard(
                    key: const Key('overviewKpi-tasks'),
                    icon: AppIcons.tasks(),
                    accent: taskCounts.overdue > 0 ? colors.danger : colors.accent,
                    label: context.t('待办任务', 'Tasks'),
                    value: '$openTasks',
                    detail: taskCounts.overdue > 0
                        ? context.t('${taskCounts.overdue} 项已逾期', '${taskCounts.overdue} overdue')
                        : context.t('今日 ${taskCounts.today} 项', '${taskCounts.today} due today'),
                    detailColor: taskCounts.overdue > 0 ? colors.danger : null,
                    onTap: () => onOpenTasksList(taskCounts.overdue > 0 ? SmartList.overdue : SmartList.today),
                  ),
                  _KpiCard(
                    key: const Key('overviewKpi-countdowns'),
                    icon: AppIcons.inProgress,
                    accent: colors.isDark ? const Color(0xFFBF5AF2) : const Color(0xFFAF52DE),
                    label: context.t('倒计时', 'Countdowns'),
                    value: '${upcomingCountdowns.length}',
                    detailWidget: upcomingCountdowns.isEmpty
                        ? Text(
                            context.t('全部 ${countdowns.length} 项', '${countdowns.length} total'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.style.copyWith(color: colors.text2),
                          )
                        : LiveCountdownTicker(
                            builder: (ctx, tickNow) {
                              final nearest = upcomingCountdowns.first;
                              final live = liveCountdown(nearest, tickNow);
                              return Text(
                                live == null ? nearest.title : '${nearest.title} · ${live.compactText}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.style.copyWith(
                                  color: colors.text2,
                                  fontFeatures: _tabularFigures,
                                ),
                              );
                            },
                          ),
                    onTap: () => onOpenCalendarView(CalendarViewKind.countdowns),
                  ),
                  _KpiCard(
                    key: const Key('overviewKpi-subscriptions'),
                    icon: AppIcons.bookmarkAdd,
                    accent: colors.warning,
                    label: context.t('周期订阅', 'Subscriptions'),
                    value: '$activeSubCount',
                    detail: subTotals.isEmpty
                        ? context.t('跟踪续费与开销', 'Track renewals')
                        : context.t(
                            '本月 ${formatMoney(subTotals.first.thisMonthDue, subTotals.first.currency)}',
                            'This mo ${formatMoney(subTotals.first.thisMonthDue, subTotals.first.currency)}',
                          ),
                    onTap: () => onOpenCalendarView(CalendarViewKind.subscriptions),
                  ),
                ];

                final scheduleCard = _DashboardSectionCard(
                  key: const Key('overviewSection-schedule'),
                  title: showingUpcoming
                      ? context.t('未来 7 天日程', 'Next 7 Days')
                      : context.t('今日日程', "Today's Schedule"),
                  count: scheduleOcc.length,
                  linkLabel: context.t('查看日历', 'Calendar'),
                  onOpenSection: () => onOpenCalendarView(CalendarViewKind.month, focusToday: true),
                  onAdd: sync == null ? null : () => unawaited(_createCalendar(context, sync, CalendarRole.event)),
                  emptyText: context.t('未来 7 天暂无日程安排', 'No events scheduled in the next 7 days'),
                  children: [
                    for (final o in scheduleOcc.take(5))
                      _DashboardRow(
                        stripeColor: calendarColor(o.color, o.role ?? CalendarRole.event, colors),
                        title: o.title,
                        subtitle: showingUpcoming
                            ? [
                                AppI18n.isEn ? '${shortMonthLabel(o.date.month)} ${o.date.day}' : '${o.date.month}月${o.date.day}日',
                                o.allDay ? tr('全天', 'All day') : (o.startTime ?? ''),
                              ].where((s) => s.isNotEmpty).join(' · ')
                            : (o.allDay ? tr('全天', 'All day') : (o.startTime ?? '')),
                        trailing: Text(
                          calendarRoleLabel(o.role ?? CalendarRole.event),
                          style: AppText.caption.style.copyWith(color: colors.text3),
                        ),
                        onTap: () {
                          final item = sync?.items[o.itemId];
                          if (item != null) onOpenCalendar(item);
                        },
                      ),
                  ],
                );

                final countdownCard = _DashboardSectionCard(
                  key: const Key('overviewSection-countdowns'),
                  title: context.t('倒计时', 'Countdowns'),
                  count: countdowns.length,
                  linkLabel: context.t('全部倒计时', 'All countdowns'),
                  onOpenSection: () => onOpenCalendarView(CalendarViewKind.countdowns),
                  onAdd: sync == null ? null : () => unawaited(_createCalendar(context, sync, CalendarRole.countdown)),
                  emptyText: context.t('还没有开启倒计时的项目', 'No active countdowns yet'),
                  children: countdowns.isEmpty
                      ? const []
                      : [
                          LiveCountdownTicker(
                            builder: (ctx, tickNow) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = 0; i < countdowns.take(4).length; i++) ...[
                                  if (i > 0)
                                    Divider(height: 1, indent: Space.l, endIndent: Space.l, color: colors.separator),
                                  _OverviewCountdownRow(
                                    entry: countdowns[i],
                                    now: tickNow,
                                    onTap: () {
                                      final item = sync?.items[countdowns[i].id];
                                      if (item != null) onOpenCalendar(item);
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                );

                final tasksCard = _DashboardSectionCard(
                  key: const Key('overviewSection-tasks'),
                  title: context.t('重点任务', 'Focus Tasks'),
                  count: openTasks,
                  linkLabel: context.t('全部任务', 'All tasks'),
                  onOpenSection: () => onOpenTasksList(SmartList.overview),
                  onAdd: sync == null ? null : () => unawaited(_createTask(context, sync)),
                  emptyText: context.t('当前没有未完成任务', 'All caught up on tasks'),
                  children: [
                    for (final task in uniqueFocusTasks.take(5))
                      _DashboardRow(
                        leading: ProgressRing(value: taskProgress(task.id, byTaskId), size: 18),
                        title: task.title.isEmpty ? tr('（无标题）', '(Untitled)') : task.title,
                        subtitle: [
                          if (task.dueAt != null) _dueCaption(task, now),
                          if (task.importance != TaskImportance.none) importanceLabel(task.importance),
                        ].join(' · '),
                        subtitleColor: taskHealth(task.id, byTaskId) == TaskHealth.overdue ? colors.danger : null,
                        trailing: AlignedChevron(size: 16, color: colors.text3),
                        onTap: () {
                          final item = sync?.items[task.id];
                          if (item != null) onOpenTask(item);
                        },
                      ),
                  ],
                );

                final subsCard = _DashboardSectionCard(
                  key: const Key('overviewSection-subscriptions'),
                  title: context.t('周期订阅', 'Subscriptions'),
                  count: subscriptions.length,
                  linkLabel: context.t('全部订阅', 'All subs'),
                  onOpenSection: () => onOpenCalendarView(CalendarViewKind.subscriptions),
                  onAdd: sync == null ? null : () => unawaited(_createCalendar(context, sync, CalendarRole.subscription)),
                  emptyText: context.t('还没有记录订阅', 'No subscriptions tracked'),
                  children: [
                    for (final sub in subscriptions.take(4))
                      _DashboardRow(
                        stripeColor: calendarColor(sub.color, sub.role, colors),
                        title: sub.title,
                        subtitle: () {
                          final next = subscriptionNextCharge(sub, now);
                          final status = subscriptionStatus(sub, now);
                          return [
                            billingStatusLabel(status),
                            if (next != null) tr('下次 ${formatIsoDate(next)}', 'Next ${formatIsoDate(next)}'),
                          ].join(' · ');
                        }(),
                        trailing: sub.billing?.amount == null
                            ? null
                            : Text(
                                formatMoney(sub.billing!.amount!, sub.billing?.currency ?? 'CNY'),
                                style: AppText.bodyStrong.style.copyWith(
                                  color: colors.text2,
                                  fontFeatures: _tabularFigures,
                                ),
                              ),
                        onTap: () {
                          final item = sync?.items[sub.id];
                          if (item != null) onOpenCalendar(item);
                        },
                      ),
                  ],
                );

                final notesCard = _DashboardSectionCard(
                  key: const Key('overviewSection-notes'),
                  title: context.t('最近笔记', 'Recent Notes'),
                  count: recentPages.length,
                  linkLabel: context.t('收件箱', 'Inbox'),
                  onOpenSection: onOpenInbox,
                  onAdd: sync == null ? null : () => unawaited(_createPage(context, sync)),
                  emptyText: context.t('还没有笔记页面', 'No pages yet'),
                  children: [
                    for (final page in recentPages.take(4))
                      _DashboardRow(
                        leading: Icon(
                          AppIcons.resolvePageIcon(page.payload['icon'] as String?) ?? AppIcons.page,
                          size: 16,
                          color: colors.text2,
                        ),
                        title: page.displayTitle,
                        trailing: Text(
                          relativeTime(DateTime.fromMillisecondsSinceEpoch(page.updatedAt), now: now),
                          style: AppText.caption.style.copyWith(color: colors.text3),
                        ),
                        onTap: () => onOpenPage(page),
                      ),
                  ],
                );

                return ListView(
                  padding: EdgeInsets.fromLTRB(hPad, wide ? Space.l : Space.m, hPad, Space.xxxl),
                  children: [
                    Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (fourKpi)
                              Row(
                                children: [
                                  for (var i = 0; i < kpis.length; i++) ...[
                                    if (i > 0) const SizedBox(width: Space.m),
                                    Expanded(child: kpis[i]),
                                  ],
                                ],
                              )
                            else
                              Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(child: kpis[0]),
                                      const SizedBox(width: Space.s + 2),
                                      Expanded(child: kpis[1]),
                                    ],
                                  ),
                                  const SizedBox(height: Space.s + 2),
                                  Row(
                                    children: [
                                      Expanded(child: kpis[2]),
                                      const SizedBox(width: Space.s + 2),
                                      Expanded(child: kpis[3]),
                                    ],
                                  ),
                                ],
                              ),
                            const SizedBox(height: Space.l),
                            if (twoCol) ...[
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        scheduleCard,
                                        const SizedBox(height: Space.l),
                                        tasksCard,
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: Space.l),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        countdownCard,
                                        const SizedBox(height: Space.l),
                                        subsCard,
                                        const SizedBox(height: Space.l),
                                        notesCard,
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ] else ...[
                              scheduleCard,
                              const SizedBox(height: Space.m),
                              countdownCard,
                              const SizedBox(height: Space.m),
                              tasksCard,
                              const SizedBox(height: Space.m),
                              subsCard,
                              const SizedBox(height: Space.m),
                              notesCard,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _dueCaption(TaskRecord task, DateTime now) {
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
    final diff = daysBetween(dateOnly(now), dateOnly(due));
    if (diff == 0) return tr('今天截止', 'Due today');
    if (diff == 1) return tr('明天截止', 'Due tomorrow');
    if (diff < 0) return tr('已逾期 ${-diff} 天', '${-diff}d overdue');
    return formatIsoDate(due);
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    super.key,
    required this.icon,
    required this.accent,
    required this.label,
    required this.value,
    this.detail,
    this.detailWidget,
    this.detailColor,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String label;
  final String value;
  final String? detail;
  final Widget? detailWidget;
  final Color? detailColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.m + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: accent),
                  const SizedBox(width: Space.xs + 2),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(color: colors.text2, fontWeight: FontWeight.w500),
                    ),
                  ),
                  AlignedChevron(size: 14, color: colors.text3),
                ],
              ),
              const SizedBox(height: Space.s),
              Text(
                value,
                maxLines: 1,
                style: AppText.headline.style.copyWith(
                  color: colors.text,
                  fontSize: 24,
                  height: 1.15,
                  fontFeatures: _tabularFigures,
                ),
              ),
              const SizedBox(height: 4),
              detailWidget ??
                  Text(
                    detail ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.style.copyWith(color: detailColor ?? colors.text2),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardSectionCard extends StatelessWidget {
  const _DashboardSectionCard({
    super.key,
    required this.title,
    required this.count,
    required this.linkLabel,
    required this.onOpenSection,
    this.onAdd,
    required this.emptyText,
    required this.children,
  });

  final String title;
  final int count;
  final String linkLabel;
  final VoidCallback onOpenSection;
  final VoidCallback? onAdd;
  final String emptyText;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.m, Space.s + 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(title, style: AppText.bodyStrong.style.copyWith(color: colors.text, fontSize: 14.5)),
                const SizedBox(width: Space.xs + 2),
                Text(
                  '$count',
                  style: AppText.caption.style.copyWith(color: colors.text3, fontFeatures: _tabularFigures),
                ),
                const Spacer(),
                if (onAdd != null)
                  IconButton(
                    tooltip: tr('新建', 'New'),
                    onPressed: onAdd,
                    icon: Icon(AppIcons.add, size: 15, color: colors.text2),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(26),
                      fixedSize: const Size.square(26),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                const SizedBox(width: Space.xs),
                InkWell(
                  borderRadius: BorderRadius.circular(Radii.extraSmall),
                  onTap: onOpenSection,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OpticalText(
                          linkLabel,
                          style: AppText.caption.buttonStyle.copyWith(color: colors.accent),
                        ),
                        const SizedBox(width: 1),
                        Icon(AppIcons.chevronRight, size: 13, color: colors.accent),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.separator),
          if (children.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xl),
              child: Text(
                emptyText,
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
            )
          else
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: Space.l, endIndent: Space.l, color: colors.separator),
              children[i],
            ],
        ],
      ),
    );
  }
}

class _DashboardRow extends StatelessWidget {
  const _DashboardRow({
    this.leading,
    this.stripeColor,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    required this.onTap,
  });

  final Widget? leading;
  final Color? stripeColor;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s + 3),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stripeColor != null)
                SizedBox(
                  width: 20,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8.25, vertical: 2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: stripeColor,
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                    ),
                  ),
                )
              else if (leading != null)
                SizedBox(width: 20, child: Center(child: leading)),
              const SizedBox(width: Space.s + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body.style.copyWith(color: colors.text),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.style.copyWith(color: subtitleColor ?? colors.text2),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: Space.m),
                Center(child: trailing!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewCountdownRow extends StatelessWidget {
  const _OverviewCountdownRow({
    required this.entry,
    required this.now,
    required this.onTap,
  });

  final CalendarEntry entry;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final live = liveCountdown(entry, now);
    if (live == null) return const SizedBox.shrink();
    final accent = calendarColor(entry.color, entry.role, colors);
    return _DashboardRow(
      stripeColor: live.isPast ? colors.text3 : accent,
      title: entry.title,
      subtitle: '${formatIsoDate(live.target)} · ${calendarRoleLabel(entry.role)}',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: live.isPast ? colors.fill : accent.withValues(alpha: colors.isDark ? 0.16 : 0.10),
          borderRadius: BorderRadius.circular(Radii.small),
        ),
        child: Text(
          live.compactText,
          maxLines: 1,
          style: AppText.caption.style.copyWith(
            color: live.isPast ? colors.text3 : accent,
            fontWeight: FontWeight.w600,
            fontFeatures: _tabularFigures,
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}
