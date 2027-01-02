import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../calendar/billing.dart';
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
import '../widgets/stage.dart';
import '../widgets/ui.dart';
import 'calendar_page.dart';
import 'inbox_actions.dart';
import 'task_quick_add.dart';

const _tabularFigures = <FontFeature>[FontFeature.tabularFigures()];

/// Calm editorial Morning Briefing Dashboard ("总览"), translated directly from
/// Stitch `SyncNotes Calm Workspace` (`Overview.html` & `MobileOverviewInbox.html`):
/// - No cramped 4-box KPI grid, no colored pills/chips, no rainbow icons.
/// - Single refined blue accent + tabular numerals + balanced 2-row bento grid.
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

  String _dateLine(DateTime now) {
    if (AppI18n.isEn) {
      const weekEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
      return '${shortMonthLabel(now.month)} ${now.day}, ${now.year} · ${weekEn[now.weekday - 1]}';
    }
    const week = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    final lunar = lunarCellLabel(now);
    return '${now.year}年${now.month}月${now.day}日 ${week[now.weekday - 1]}${lunar == null ? '' : ' · 农历$lunar'}';
  }

  String _greeting(DateTime now, String? username) {
    final h = now.hour;
    final cleanName = username?.trim();
    final hasName = cleanName != null && cleanName.isNotEmpty && cleanName != '—';
    if (AppI18n.isEn) {
      final sal = h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening');
      return hasName ? '$sal, $cleanName' : sal;
    }
    final sal = h < 6
        ? '夜深了'
        : h < 12
        ? '早安'
        : h < 18
        ? '下午好'
        : '晚上好';
    return hasName ? '$sal，$cleanName' : sal;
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
    final doneTasks = byTaskId.values.where((t) => t.isDone).length;
    final totalTasks = openTasks + doneTasks;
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
    final recentDoneTasks = byTaskId.values.where((t) => t.isDone).take(1).toList();
    final displayTasks = <TaskRecord>[
      ...uniqueFocusTasks.take(4),
      if (uniqueFocusTasks.length < 4) ...recentDoneTasks,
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

    // Publish mobile app bar subtitle seamlessly while keeping desktop editorial hero.
    final mobileScope = wide ? null : ShellStatusScope.maybeOf(context);
    final mobileStatus = Text(_dateLine(now), maxLines: 1, overflow: TextOverflow.ellipsis);

    Widget summaryMetric({
      required Key key,
      required String label,
      required VoidCallback onTap,
      Color? color,
    }) => InkWell(
      key: key,
      borderRadius: BorderRadius.circular(Radii.extraSmall),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Text(
          label,
          style: AppText.body.style.copyWith(
            color: color ?? colors.text2,
            fontSize: 13.5,
            fontFeatures: _tabularFigures,
          ),
        ),
      ),
    );

    final briefingHeader = Padding(
      padding: EdgeInsets.only(bottom: wide ? Space.xl : Space.l),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (wide) ...[
                  Text(
                    _dateLine(now),
                    style: AppText.caption.style.copyWith(
                      color: colors.text3,
                      fontFeatures: _tabularFigures,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                ],
                Text(
                  _greeting(now, sync?.session?.username),
                  key: const Key('pageTitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.display.style.copyWith(
                    color: colors.text,
                    fontSize: wide ? 26 : 22,
                    height: 1.25,
                    letterSpacing: -0.35,
                  ),
                ),
                const SizedBox(height: Space.xs + 2),
                Wrap(
                  spacing: Space.xs,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    summaryMetric(
                      key: const Key('overviewKpi-today'),
                      label: context.isEn ? '${todayOcc.length} events today' : '今日 ${todayOcc.length} 场日程',
                      onTap: () => onOpenCalendarView(CalendarViewKind.month, focusToday: true),
                    ),
                    Text('·', style: AppText.body.style.copyWith(color: colors.text3)),
                    summaryMetric(
                      key: const Key('overviewKpi-tasks'),
                      label: taskCounts.overdue > 0
                          ? context.t('$openTasks 项待办（${taskCounts.overdue} 逾期）', '$openTasks tasks (${taskCounts.overdue} overdue)')
                          : context.t('$openTasks 项焦点任务', '$openTasks open tasks'),
                      color: taskCounts.overdue > 0 ? colors.danger : null,
                      onTap: () => onOpenTasksList(taskCounts.overdue > 0 ? SmartList.overdue : SmartList.today),
                    ),
                    Text('·', style: AppText.body.style.copyWith(color: colors.text3)),
                    summaryMetric(
                      key: const Key('overviewKpi-countdowns'),
                      label: context.t('${upcomingCountdowns.length} 项倒计时', '${upcomingCountdowns.length} countdowns'),
                      onTap: () => onOpenCalendarView(CalendarViewKind.countdowns),
                    ),
                    Text('·', style: AppText.body.style.copyWith(color: colors.text3)),
                    summaryMetric(
                      key: const Key('overviewKpi-subscriptions'),
                      label: context.t('$activeSubCount 项订阅', '$activeSubCount subscriptions'),
                      onTap: () => onOpenCalendarView(CalendarViewKind.subscriptions),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (wide && createBtn != null) ...[
            const SizedBox(width: Space.l),
            Padding(padding: const EdgeInsets.only(bottom: 2), child: createBtn),
          ],
        ],
      ),
    );

    final scheduleCard = _BentoCard(
      key: const Key('overviewSection-schedule'),
      icon: AppIcons.calendar(),
      title: showingUpcoming
          ? context.t('未来 7 天日程', 'Next 7 Days')
          : context.t('今日日程', "Today's Schedule"),
      trailingLabel: context.t('查看日历', 'Calendar'),
      onTrailingTap: () => onOpenCalendarView(CalendarViewKind.month, focusToday: true),
      emptyText: context.t('未来 7 天暂无日程安排', 'No events scheduled in the next 7 days'),
      children: [
        for (final o in scheduleOcc.take(5))
          _ScheduleRow(
            timeLabel: showingUpcoming
                ? (AppI18n.isEn ? '${shortMonthLabel(o.date.month)} ${o.date.day}' : '${o.date.month}/${o.date.day}')
                : (o.allDay ? tr('全天', 'All day') : (o.startTime ?? tr('全天', 'All day'))),
            accentTime: !showingUpcoming,
            title: o.title,
            subtitle: o.subtitle?.trim().isNotEmpty == true
                ? o.subtitle!.trim()
                : (showingUpcoming && !o.allDay && o.startTime != null ? o.startTime : null),
            trailing: calendarRoleLabel(o.role ?? CalendarRole.event),
            onTap: () {
              final item = sync?.items[o.itemId];
              if (item != null) onOpenCalendar(item);
            },
          ),
      ],
    );

    final countdownCard = _BentoCard(
      key: const Key('overviewSection-countdowns'),
      icon: AppIcons.inProgress,
      title: context.t('重要倒计时', 'Countdowns'),
      trailingLabel: context.t('管理', 'Manage'),
      onTrailingTap: () => onOpenCalendarView(CalendarViewKind.countdowns),
      emptyText: context.t('还没有开启倒计时的项目', 'No active countdowns yet'),
      children: countdowns.isEmpty
          ? const []
          : [
              LiveCountdownTicker(
                builder: (ctx, tickNow) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < countdowns.take(3).length; i++) ...[
                      if (i > 0) Divider(height: 1, indent: Space.xl, endIndent: Space.xl, color: colors.separator),
                      _EditorialCountdownRow(
                        entry: countdowns[i],
                        now: tickNow,
                        featured: i == 0,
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

    final tasksCard = _BentoCard(
      key: const Key('overviewSection-tasks'),
      icon: AppIcons.tasks(),
      title: context.t('焦点任务', 'Focus Tasks'),
      metaRight: totalTasks > 0 ? '$doneTasks / $totalTasks' : null,
      onHeaderTap: () => onOpenTasksList(SmartList.overview),
      emptyText: context.t('当前没有未完成任务', 'All caught up on tasks'),
      children: [
        for (final task in displayTasks)
          _FocusTaskRow(
            title: task.title.isEmpty ? tr('（无标题）', '(Untitled)') : task.title,
            done: task.isDone,
            dueLabel: task.dueAt != null ? _shortDue(task, now) : null,
            overdue: !task.isDone && taskHealth(task.id, byTaskId) == TaskHealth.overdue,
            isToday: !task.isDone && task.dueAt != null && daysBetween(today, dateOnly(DateTime.fromMillisecondsSinceEpoch(task.dueAt!))) == 0,
            onTap: () {
              final item = sync?.items[task.id];
              if (item != null) onOpenTask(item);
            },
          ),
      ],
    );

    final monthlyHeader = subTotals.isEmpty
        ? null
        : '${formatMoney(subTotals.first.monthlyAverage, subTotals.first.currency)} / ${tr('月', 'mo')}';
    final subsCard = _BentoCard(
      key: const Key('overviewSection-subscriptions'),
      icon: AppIcons.sync,
      title: context.t('周期订阅', 'Subscriptions'),
      metaRight: monthlyHeader,
      onHeaderTap: () => onOpenCalendarView(CalendarViewKind.subscriptions),
      emptyText: context.t('还没有记录订阅', 'No subscriptions tracked'),
      children: [
        for (final sub in subscriptions.take(4))
          _SubscriptionRow(
            title: sub.title,
            subtitle: () {
              final next = subscriptionNextCharge(sub, now);
              final status = subscriptionStatus(sub, now);
              return next != null
                  ? tr('下次 ${formatIsoDate(next)}', 'Next ${formatIsoDate(next)}')
                  : billingStatusLabel(status);
            }(),
            amount: sub.billing?.amount == null
                ? null
                : formatMoney(sub.billing!.amount!, sub.billing?.currency ?? 'CNY'),
            onTap: () {
              final item = sync?.items[sub.id];
              if (item != null) onOpenCalendar(item);
            },
          ),
      ],
    );

    final notesCard = _BentoCard(
      key: const Key('overviewSection-notes'),
      icon: AppIcons.page,
      title: context.t('最近笔记', 'Recent Notes'),
      trailingLabel: context.t('全部笔记', 'All'),
      onTrailingTap: onOpenInbox,
      emptyText: context.t('还没有笔记页面', 'No pages yet'),
      children: [
        for (final page in recentPages.take(4))
          _RecentNoteRow(
            title: page.displayTitle,
            preview: _notePreview(page),
            time: relativeTime(DateTime.fromMillisecondsSinceEpoch(page.updatedAt), now: now),
            onTap: () => onOpenPage(page),
          ),
      ],
    );

    return PageFrame(
      pageKey: const Key('pageOverview'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mobileScope != null) _MobileStatusBridge(notifier: mobileScope, status: mobileStatus),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final desktopBento = constraints.maxWidth >= 900;
                final twoCol = constraints.maxWidth >= 680 && !desktopBento;
                return ListView(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    wide ? Space.xxl : Space.l,
                    hPad,
                    Space.xxxl,
                  ),
                  children: [
                    Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            briefingHeader,
                            if (desktopBento) ...[
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(flex: 7, child: scheduleCard),
                                    const SizedBox(width: Space.xl),
                                    Expanded(flex: 5, child: countdownCard),
                                  ],
                                ),
                              ),
                              const SizedBox(height: Space.xl),
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: tasksCard),
                                    const SizedBox(width: Space.xl),
                                    Expanded(child: subsCard),
                                    const SizedBox(width: Space.xl),
                                    Expanded(child: notesCard),
                                  ],
                                ),
                              ),
                            ] else if (twoCol) ...[
                              scheduleCard,
                              const SizedBox(height: Space.l),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: countdownCard),
                                  const SizedBox(width: Space.l),
                                  Expanded(child: tasksCard),
                                ],
                              ),
                              const SizedBox(height: Space.l),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: subsCard),
                                  const SizedBox(width: Space.l),
                                  Expanded(child: notesCard),
                                ],
                              ),
                            ] else ...[
                              countdownCard,
                              const SizedBox(height: Space.m + 2),
                              scheduleCard,
                              const SizedBox(height: Space.m + 2),
                              tasksCard,
                              const SizedBox(height: Space.m + 2),
                              subsCard,
                              const SizedBox(height: Space.m + 2),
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

  String? _notePreview(Item page) {
    final title = page.displayTitle.trim();
    for (final raw in page.bodyText.split('\n')) {
      final line = raw.trim();
      if (line.isNotEmpty && line != title) return line;
    }
    return null;
  }

  String _shortDue(TaskRecord task, DateTime now) {
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
    final diff = daysBetween(dateOnly(now), dateOnly(due));
    if (diff == 0) return tr('今天', 'Today');
    if (diff == 1) return tr('明天', 'Tomorrow');
    if (diff < 0) return tr('逾期 ${-diff}天', '${-diff}d late');
    return '${due.month}/${due.day}';
  }
}

class _MobileStatusBridge extends StatefulWidget {
  const _MobileStatusBridge({required this.notifier, required this.status});
  final PhoneStatusController notifier;
  final Widget status;

  @override
  State<_MobileStatusBridge> createState() => _MobileStatusBridgeState();
}

class _MobileStatusBridgeState extends State<_MobileStatusBridge> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.notifier.claim(this, widget.status);
    });
  }

  @override
  void didUpdateWidget(covariant _MobileStatusBridge oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.notifier.updateIfOwner(this, widget.status);
    });
  }

  @override
  void dispose() {
    final n = widget.notifier;
    WidgetsBinding.instance.addPostFrameCallback((_) => n.release(this));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _BentoCard extends StatelessWidget {
  const _BentoCard({
    super.key,
    required this.icon,
    required this.title,
    this.trailingLabel,
    this.onTrailingTap,
    this.metaRight,
    this.onHeaderTap,
    required this.emptyText,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String? trailingLabel;
  final VoidCallback? onTrailingTap;
  final String? metaRight;
  final VoidCallback? onHeaderTap;
  final String emptyText;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.m),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: colors.text2),
          const SizedBox(width: Space.s),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.bodyStrong.style.copyWith(color: colors.text, fontSize: 15),
            ),
          ),
          if (metaRight != null)
            Text(
              metaRight!,
              style: AppText.caption.style.copyWith(
                color: colors.text3,
                fontFeatures: _tabularFigures,
              ),
            ),
          if (trailingLabel != null && onTrailingTap != null)
            InkWell(
              borderRadius: BorderRadius.circular(Radii.extraSmall),
              onTap: onTrailingTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: OpticalText(
                  trailingLabel!,
                  style: AppText.caption.buttonStyle.copyWith(
                    color: colors.accent,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onHeaderTap != null)
            InkWell(onTap: onHeaderTap, child: header)
          else
            header,
          if (children.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xxl),
              child: Text(
                emptyText,
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: Space.xl, endIndent: Space.xl, color: colors.separator),
                    children[i],
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ScheduleRow extends StatelessWidget {
  const _ScheduleRow({
    required this.timeLabel,
    required this.accentTime,
    required this.title,
    this.subtitle,
    required this.trailing,
    required this.onTap,
  });

  final String timeLabel;
  final bool accentTime;
  final String title;
  final String? subtitle;
  final String trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.m),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              child: Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  timeLabel,
                  maxLines: 1,
                  style: AppText.caption.style.copyWith(
                    color: accentTime ? colors.accent : colors.text2,
                    fontWeight: FontWeight.w500,
                    fontFeatures: _tabularFigures,
                  ),
                ),
              ),
            ),
            const SizedBox(width: Space.s),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.style.copyWith(color: colors.text),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(color: colors.text3),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Space.m),
            Text(
              trailing,
              style: AppText.caption.style.copyWith(color: colors.text3),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorialCountdownRow extends StatelessWidget {
  const _EditorialCountdownRow({
    required this.entry,
    required this.now,
    required this.featured,
    required this.onTap,
  });

  final CalendarEntry entry;
  final DateTime now;
  final bool featured;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final live = liveCountdown(entry, now);
    if (live == null) return const SizedBox.shrink();
    final dateStr = formatIsoDate(live.target);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.style.copyWith(color: colors.text),
                  ),
                ),
                const SizedBox(width: Space.s),
                Text(
                  dateStr,
                  style: AppText.caption.style.copyWith(
                    color: colors.text3,
                    fontFeatures: _tabularFigures,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xs + 2),
            Text(
              live.compactText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.headline.style.copyWith(
                fontSize: featured ? 20 : 17,
                height: 1.2,
                fontWeight: FontWeight.w500,
                color: live.isPast
                    ? colors.text3
                    : (featured ? colors.accent : colors.text),
                fontFeatures: _tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FocusTaskRow extends StatelessWidget {
  const _FocusTaskRow({
    required this.title,
    required this.done,
    this.dueLabel,
    required this.overdue,
    required this.isToday,
    required this.onTap,
  });

  final String title;
  final bool done;
  final String? dueLabel;
  final bool overdue;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return InkWell(
      onTap: onTap,
      child: Stack(
        children: [
          if (done)
            Positioned(
              left: 0,
              top: 6,
              bottom: 6,
              width: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.success,
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.m - 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.style.copyWith(
                      color: done ? colors.text3 : colors.text,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: colors.text3,
                    ),
                  ),
                ),
                const SizedBox(width: Space.s),
                if (done)
                  Icon(AppIcons.check, size: 15, color: colors.success)
                else if (dueLabel != null)
                  Text(
                    dueLabel!,
                    style: AppText.caption.style.copyWith(
                      color: overdue
                          ? colors.danger
                          : (isToday ? colors.accent : colors.text3),
                      fontWeight: (overdue || isToday) ? FontWeight.w500 : FontWeight.w400,
                      fontFeatures: _tabularFigures,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionRow extends StatelessWidget {
  const _SubscriptionRow({
    required this.title,
    required this.subtitle,
    this.amount,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String? amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.m - 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.style.copyWith(color: colors.text, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.style.copyWith(color: colors.text3, fontFeatures: _tabularFigures),
                  ),
                ],
              ),
            ),
            if (amount != null) ...[
              const SizedBox(width: Space.s),
              Text(
                amount!,
                style: AppText.bodyStrong.style.copyWith(
                  color: colors.text,
                  fontFeatures: _tabularFigures,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecentNoteRow extends StatelessWidget {
  const _RecentNoteRow({
    required this.title,
    this.preview,
    required this.time,
    required this.onTap,
  });

  final String title;
  final String? preview;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.m - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.style.copyWith(color: colors.text),
                  ),
                ),
                const SizedBox(width: Space.s),
                Text(
                  time,
                  style: AppText.caption.style.copyWith(color: colors.text3, fontFeatures: _tabularFigures),
                ),
              ],
            ),
            if (preview != null && preview!.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                preview!.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
