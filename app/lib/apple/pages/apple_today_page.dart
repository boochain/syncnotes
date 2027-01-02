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
import '../../m3/m3_components.dart';
import '../../m3/pages/m3_schedule_page.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../tasks/actions.dart';
import '../../tasks/lists.dart';
import '../../tasks/model.dart';
import '../../tasks/progress.dart';
import '../../widgets/countdown_widgets.dart';
import '../../widgets/ui.dart';
import '../apple_components.dart';
import '../apple_theme.dart';

/// Authentic Apple HIG Today Dashboard (macOS / iPadOS / iOS).
class AppleTodayPage extends StatelessWidget {
  const AppleTodayPage({
    super.key,
    required this.onOpenSchedule,
    required this.onOpenTasks,
    required this.onOpenStream,
    required this.onOpenFiles,
    required this.onOpenNote,
    required this.onOpenTask,
    required this.onOpenCalendar,
    required this.onQuickCreate,
  });

  final void Function(M3ScheduleTab tab) onOpenSchedule;
  final void Function(SmartList list) onOpenTasks;
  final VoidCallback onOpenStream;
  final VoidCallback onOpenFiles;
  final void Function(Item page) onOpenNote;
  final void Function(Item task) onOpenTask;
  final void Function(Item item) onOpenCalendar;
  final VoidCallback onQuickCreate;

  String _dateLine(DateTime now) {
    if (AppI18n.isEn) {
      const w = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
      return '${w[now.weekday - 1]}, ${shortMonthLabel(now.month)} ${now.day}';
    }
    const w = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    final lunar = lunarCellLabel(now);
    return '${now.month}月${now.day}日 ${w[now.weekday - 1]}${lunar == null ? '' : ' · 农历$lunar'}';
  }

  String _greeting(DateTime now, String? username) {
    final h = now.hour;
    final clean = username?.trim();
    final hasName = clean != null && clean.isNotEmpty && clean != '—';
    if (AppI18n.isEn) {
      final sal = h < 12 ? 'Good Morning' : (h < 18 ? 'Good Afternoon' : 'Good Evening');
      return hasName ? '$sal, $clean' : sal;
    }
    final sal = h < 6 ? '夜深了' : (h < 12 ? '早安' : (h < 18 ? '下午好' : '晚上好'));
    return hasName ? '$sal，$clean' : sal;
  }

  String? _notePreview(Item page) {
    final title = page.displayTitle.trim();
    for (final raw in page.bodyText.split('\n')) {
      final line = raw.trim();
      if (line.isNotEmpty && line != title) return line;
    }
    return null;
  }

  Future<void> _toggleTask(BuildContext context, SyncController sync, TaskRecord task) async {
    final wasDone = task.isDone;
    await applyTaskStatus(sync, task.id, wasDone ? TaskStatus.todo : TaskStatus.done);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          wasDone
              ? context.t('已恢复为待办', 'Marked incomplete')
              : context.t('已完成「${task.title}」', 'Completed "${task.title}"'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          label: context.t('撤销', 'Undo'),
          onPressed: () => applyTaskStatus(sync, task.id, wasDone ? TaskStatus.done : TaskStatus.todo),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = AppleTokens.isCompact(context);
    final now = DateTime.now();
    final today = dateOnly(now);

    final allItems = sync?.items.values ?? const <Item>[];
    final byTaskId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final taskCounts = overviewCounts(byTaskId, now: now);
    final openTasks = byTaskId.values.where((t) => t.isOpen).length;
    final doneTasks = byTaskId.values.where((t) => t.isDone).length;

    final focusOrdered = <TaskRecord>[
      ...selectTasks(byId: byTaskId, list: SmartList.overdue, now: now),
      ...selectTasks(byId: byTaskId, list: SmartList.today, now: now),
      ...selectTasks(byId: byTaskId, list: SmartList.inProgress, now: now),
      ...selectTasks(byId: byTaskId, list: SmartList.incomplete, now: now),
    ];
    final seen = <String>{};
    final focusTasks = [for (final t in focusOrdered) if (seen.add(t.id)) t].take(5).toList();

    final todayOcc = occurrencesInRange(items: allItems, start: today, end: today, today: now)
        .where((o) => !o.isTask && o.role != CalendarRole.subscription)
        .toList();
    final upcomingOcc = todayOcc.isNotEmpty
        ? const <CalendarOccurrence>[]
        : occurrencesInRange(items: allItems, start: addDays(today, 1), end: addDays(today, 7), today: now)
            .where((o) => !o.isTask && o.role != CalendarRole.subscription)
            .toList();
    final scheduleOcc = todayOcc.isNotEmpty ? todayOcc : upcomingOcc;
    final showingUpcoming = todayOcc.isEmpty && upcomingOcc.isNotEmpty;

    final countdowns = activeCountdownEntries(allItems, now: now);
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

    final recentPages = [
      for (final item in allItems)
        if (item.lifecycle == Lifecycle.active && isNoteType(item.type) && !isTemplate(item)) item,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final recentFiles = [
      for (final item in allItems)
        if (item.lifecycle == Lifecycle.active && item.isFile) item,
    ];

    // Top Apple Header + 4 Bento Smart Summary Counters (Apple Reminders style)
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _dateLine(now),
                    style: tt.labelLarge?.copyWith(
                      color: pal.secondaryLabel,
                      fontFeatures: AppleTokens.tabular,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _greeting(now, sync?.session?.username),
                    key: const Key('appleTodayGreeting'),
                    style: (compact ? tt.headlineMedium : tt.displaySmall)?.copyWith(color: pal.label),
                  ),
                ],
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 12),
              AppleButton(
                key: const Key('appleTodayCreateBtn'),
                icon: CupertinoIcons.plus,
                label: context.t('新建内容', 'New'),
                onPressed: onQuickCreate,
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (_, c) {
            final cols = c.maxWidth >= 700 ? 4 : 2;
            final tiles = [
              _AppleSummaryTile(
                key: const Key('appleMetricToday'),
                icon: CupertinoIcons.calendar,
                color: pal.red,
                label: context.t('今日日程', 'Events'),
                count: todayOcc.length,
                onTap: () => onOpenSchedule(M3ScheduleTab.month),
              ),
              _AppleSummaryTile(
                key: const Key('appleMetricTasks'),
                icon: CupertinoIcons.checkmark_circle_fill,
                color: taskCounts.overdue > 0 ? pal.red : pal.accent,
                label: taskCounts.overdue > 0
                    ? context.t('待办 (${taskCounts.overdue} 逾期)', 'Tasks (${taskCounts.overdue} late)')
                    : context.t('待办事项', 'Reminders'),
                count: openTasks,
                onTap: () => onOpenTasks(taskCounts.overdue > 0 ? SmartList.overdue : SmartList.today),
              ),
              _AppleSummaryTile(
                key: const Key('appleMetricCountdowns'),
                icon: CupertinoIcons.timer_fill,
                color: pal.indigo,
                label: context.t('倒计时', 'Countdowns'),
                count: countdowns.length,
                onTap: () => onOpenSchedule(M3ScheduleTab.countdowns),
              ),
              _AppleSummaryTile(
                key: const Key('appleMetricFiles'),
                icon: CupertinoIcons.folder_fill,
                color: pal.teal,
                label: context.t('云端文件', 'Files'),
                count: recentFiles.length,
                onTap: onOpenFiles,
              ),
            ];
            if (cols == 4) {
              return Row(
                children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: tiles[i]),
                  ],
                ],
              );
            }
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(child: tiles[0]),
                    const SizedBox(width: 10),
                    Expanded(child: tiles[1]),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: tiles[2]),
                    const SizedBox(width: 10),
                    Expanded(child: tiles[3]),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );

    // Live Countdowns Horizontal Widget Row
    final countdownStrip = countdowns.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(context.t('实时倒计时', 'Live Countdowns'), style: tt.titleMedium),
                  const Spacer(),
                  AppleButton(
                    tone: AppleButtonTone.plain,
                    label: context.t('查看全部', 'Show All'),
                    onPressed: () => onOpenSchedule(M3ScheduleTab.countdowns),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LiveCountdownTicker(
                builder: (ctx, tickNow) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < countdowns.take(6).length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        () {
                          final entry = countdowns[i];
                          final live = liveCountdown(entry, tickNow);
                          if (live == null) return const SizedBox.shrink();
                          final isHero = i == 0 && !live.isPast;
                          return SizedBox(
                            width: compact ? 276 : 308,
                            child: AppleCard(
                              color: isHero ? pal.accent : pal.card,
                              padding: const EdgeInsets.all(16),
                              onTap: () {
                                final item = sync?.items[entry.id];
                                if (item != null) onOpenCalendar(item);
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          entry.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: tt.titleSmall?.copyWith(
                                            color: isHero ? Colors.white : pal.label,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        formatIsoDate(live.target),
                                        style: tt.labelSmall?.copyWith(
                                          color: isHero ? Colors.white.withValues(alpha: 0.80) : pal.secondaryLabel,
                                          fontFeatures: AppleTokens.tabular,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      live.compactText,
                                      maxLines: 1,
                                      style: tt.headlineMedium?.copyWith(
                                        color: isHero
                                            ? Colors.white
                                            : (live.isPast ? pal.secondaryLabel : pal.accent),
                                        fontFeatures: AppleTokens.tabular,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    calendarRoleLabel(entry.role),
                                    style: tt.labelSmall?.copyWith(
                                      color: isHero ? Colors.white.withValues(alpha: 0.78) : pal.tertiaryLabel,
                                    ),
                                  ),
                                ],
                              ),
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

    // Schedule Card
    final scheduleCard = AppleCard(
      key: const Key('appleCardSchedule'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AppleCardHeader(
            icon: CupertinoIcons.calendar,
            color: pal.red,
            title: showingUpcoming
                ? context.t('未来 7 天日程', 'Next 7 Days')
                : context.t('今日日程', "Today's Schedule"),
            actionLabel: context.t('日历', 'Calendar'),
            onAction: () => onOpenSchedule(M3ScheduleTab.month),
          ),
          const SizedBox(height: 10),
          if (scheduleOcc.isEmpty)
            _AppleQuietEmpty(text: context.t('未来 7 天暂无安排', 'No upcoming events'))
          else
            for (var i = 0; i < scheduleOcc.take(5).length; i++) ...[
              if (i > 0) Divider(height: 14, color: pal.separator),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final item = sync?.items[scheduleOcc[i].itemId];
                  if (item != null) onOpenCalendar(item);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 3.5,
                        height: 30,
                        decoration: BoxDecoration(
                          color: pal.red,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              scheduleOcc[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (showingUpcoming) formatIsoDate(scheduleOcc[i].date),
                                scheduleOcc[i].allDay
                                    ? context.t('全天', 'All day')
                                    : (scheduleOcc[i].startTime ?? context.t('全天', 'All day')),
                              ].join(' · '),
                              style: tt.bodySmall?.copyWith(
                                color: pal.secondaryLabel,
                                fontFeatures: AppleTokens.tabular,
                              ),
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

    // Focus Reminders Card
    final tasksCard = AppleCard(
      key: const Key('appleCardTasks'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AppleCardHeader(
            icon: CupertinoIcons.checkmark_circle_fill,
            color: pal.accent,
            title: context.t('提醒事项', 'Reminders'),
            badge: (openTasks + doneTasks) > 0 ? '$doneTasks/${openTasks + doneTasks}' : null,
            actionLabel: context.t('全部', 'All'),
            onAction: () => onOpenTasks(SmartList.overview),
          ),
          const SizedBox(height: 10),
          if (focusTasks.isEmpty)
            _AppleQuietEmpty(text: context.t('所有待办均已完成', 'All reminders completed'))
          else
            for (var i = 0; i < focusTasks.length; i++) ...[
              if (i > 0) Divider(height: 10, indent: 32, color: pal.separator),
              () {
                final task = focusTasks[i];
                final overdue = taskHealth(task.id, byTaskId) == TaskHealth.overdue;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: sync == null ? null : () => unawaited(_toggleTask(context, sync, task)),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: task.isDone ? pal.accent : Colors.transparent,
                            border: Border.all(
                              color: task.isDone ? pal.accent : (overdue ? pal.red : pal.tertiaryLabel),
                              width: 1.75,
                            ),
                          ),
                          child: task.isDone
                              ? const Icon(CupertinoIcons.checkmark, size: 13, color: Colors.white)
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () {
                            final item = sync?.items[task.id];
                            if (item != null) onOpenTask(item);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  task.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.bodyLarge?.copyWith(
                                    decoration: task.isDone ? TextDecoration.lineThrough : null,
                                    color: task.isDone ? pal.tertiaryLabel : pal.label,
                                  ),
                                ),
                                if (task.dueAt != null)
                                  Text(
                                    formatIsoDate(DateTime.fromMillisecondsSinceEpoch(task.dueAt!)),
                                    style: tt.labelSmall?.copyWith(
                                      color: overdue ? pal.red : pal.secondaryLabel,
                                      fontFeatures: AppleTokens.tabular,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }(),
            ],
        ],
      ),
    );

    // Subscriptions Card
    final subsCard = AppleCard(
      key: const Key('appleCardSubs'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AppleCardHeader(
            icon: CupertinoIcons.arrow_2_circlepath,
            color: pal.green,
            title: context.t('周期订阅', 'Subscriptions'),
            badge: subTotals.isEmpty
                ? null
                : subTotals
                    .take(1)
                    .map((t) => '${formatMoney(t.monthlyAverage, t.currency)}/${tr('月', 'mo')}')
                    .join(''),
            actionLabel: context.t('账本', 'Ledger'),
            onAction: () => onOpenSchedule(M3ScheduleTab.subscriptions),
          ),
          const SizedBox(height: 10),
          if (subscriptions.isEmpty)
            _AppleQuietEmpty(text: context.t('暂无周期订阅记录', 'No subscriptions tracked'))
          else
            for (var i = 0; i < subscriptions.take(4).length; i++) ...[
              if (i > 0) Divider(height: 14, color: pal.separator),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final item = sync?.items[subscriptions[i].id];
                  if (item != null) onOpenCalendar(item);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              subscriptions[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              () {
                                final next = subscriptionNextCharge(subscriptions[i], now);
                                return next == null
                                    ? billingStatusLabel(subscriptionStatus(subscriptions[i], now))
                                    : context.t('下次续费 ${formatIsoDate(next)}', 'Next ${formatIsoDate(next)}');
                              }(),
                              style: tt.bodySmall?.copyWith(
                                color: pal.secondaryLabel,
                                fontFeatures: AppleTokens.tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (subscriptions[i].billing?.amount != null)
                        Text(
                          formatMoney(
                            subscriptions[i].billing!.amount!,
                            subscriptions[i].billing?.currency ?? 'CNY',
                          ),
                          style: tt.titleSmall?.copyWith(
                            color: pal.accent,
                            fontFeatures: AppleTokens.tabular,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
        ],
      ),
    );

    // Recent Notes Card
    final notesCard = AppleCard(
      key: const Key('appleCardNotes'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AppleCardHeader(
            icon: CupertinoIcons.doc_text_fill,
            color: pal.orange,
            title: context.t('最近备忘录', 'Recent Notes'),
            actionLabel: context.t('全部', 'Stream'),
            onAction: onOpenStream,
          ),
          const SizedBox(height: 10),
          if (recentPages.isEmpty)
            _AppleQuietEmpty(text: context.t('还没有笔记页面', 'No notes yet'))
          else
            for (var i = 0; i < recentPages.take(4).length; i++) ...[
              if (i > 0) Divider(height: 14, color: pal.separator),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onOpenNote(recentPages[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              recentPages[i].displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleSmall,
                            ),
                            if (_notePreview(recentPages[i]) case final prev?) ...[
                              const SizedBox(height: 2),
                              Text(
                                prev,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        m3RelativeTime(DateTime.fromMillisecondsSinceEpoch(recentPages[i].updatedAt), now: now),
                        style: tt.labelSmall?.copyWith(
                          color: pal.tertiaryLabel,
                          fontFeatures: AppleTokens.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 820;
        return ListView(
          key: const Key('applePageToday'),
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 28,
            compact ? 12 : 20,
            compact ? 16 : 28,
            AppleTokens.pageBottomPadding(context),
          ),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    if (countdownStrip != null) ...[
                      const SizedBox(height: 22),
                      countdownStrip,
                    ],
                    const SizedBox(height: 20),
                    if (wide) ...[
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: scheduleCard),
                            const SizedBox(width: 16),
                            Expanded(child: tasksCard),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: subsCard),
                            const SizedBox(width: 16),
                            Expanded(child: notesCard),
                          ],
                        ),
                      ),
                    ] else ...[
                      scheduleCard,
                      const SizedBox(height: 12),
                      tasksCard,
                      const SizedBox(height: 12),
                      subsCard,
                      const SizedBox(height: 12),
                      notesCard,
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

class _AppleSummaryTile extends StatelessWidget {
  const _AppleSummaryTile({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    return AppleCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppleIconBadge(icon: icon, color: color, size: 30, iconSize: 16, circle: true),
              const Spacer(),
              Text(
                '$count',
                style: tt.headlineMedium?.copyWith(
                  color: pal.label,
                  fontFeatures: AppleTokens.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelLarge?.copyWith(color: pal.secondaryLabel),
          ),
        ],
      ),
    );
  }
}

class _AppleCardHeader extends StatelessWidget {
  const _AppleCardHeader({
    required this.icon,
    required this.color,
    required this.title,
    this.badge,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? badge;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        AppleIconBadge(icon: icon, color: color, size: 26, iconSize: 14),
        const SizedBox(width: 9),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleMedium),
              ),
              if (badge != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: pal.fill,
                    borderRadius: BorderRadius.circular(AppleTokens.rPill),
                  ),
                  child: OpticalText(
                    badge!,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: (tt.labelSmall ?? const TextStyle(fontSize: 11.5)).copyWith(
                      color: pal.secondaryLabel,
                      height: 1.15,
                      fontFeatures: AppleTokens.tabular,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        AppleButton(tone: AppleButtonTone.plain, height: 30, label: actionLabel, onPressed: onAction),
      ],
    );
  }
}

class _AppleQuietEmpty extends StatelessWidget {
  const _AppleQuietEmpty({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: ApplePalette.of(context).secondaryLabel,
        ),
      ),
    );
  }
}
