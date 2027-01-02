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
import '../../tasks/actions.dart';
import '../../tasks/lists.dart';
import '../../tasks/model.dart';
import '../../tasks/progress.dart';
import '../../widgets/countdown_widgets.dart';
import '../../widgets/ui.dart';
import '../m3_components.dart';
import '../m3_theme.dart';
import 'm3_schedule_page.dart';

/// Material 3 Expressive "今日" Command Center — built from scratch with
/// Google Workspace / Pixel breathing room, hero live countdowns, inline task
/// completion, and balanced adaptive bento cards.
class M3TodayPage extends StatelessWidget {
  const M3TodayPage({
    super.key,
    required this.onOpenSchedule,
    required this.onOpenTasks,
    required this.onOpenStream,
    required this.onOpenFiles,
    required this.onOpenNote,
    required this.onOpenTask,
    required this.onOpenCalendar,
    required this.onQuickCreate,
    this.onOpenSearch,
  });

  final void Function(M3ScheduleTab tab) onOpenSchedule;
  final void Function(SmartList list) onOpenTasks;
  final VoidCallback onOpenStream;
  final VoidCallback onOpenFiles;
  final void Function(Item page) onOpenNote;
  final void Function(Item task) onOpenTask;
  final void Function(Item item) onOpenCalendar;
  final VoidCallback onQuickCreate;
  final VoidCallback? onOpenSearch;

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
    final clean = username?.trim();
    final hasName = clean != null && clean.isNotEmpty && clean != '—';
    if (AppI18n.isEn) {
      final sal = h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening');
      return hasName ? '$sal, $clean' : sal;
    }
    final sal = h < 6
        ? '夜深了'
        : h < 12
            ? '早安'
            : h < 18
                ? '下午好'
                : '晚上好';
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
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = M3Tokens.isCompact(context);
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
    final focusTasks = [
      for (final t in focusOrdered)
        if (seen.add(t.id)) t,
    ].take(5).toList();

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
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    // Hero Greeting + Tonal Pill Quick Metrics
    final heroHeader = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _dateLine(now),
          style: tt.labelLarge?.copyWith(
            color: scheme.primary,
            fontFeatures: M3Tokens.tabular,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                _greeting(now, sync?.session?.username),
                key: const Key('m3TodayGreeting'),
                style: (compact ? tt.headlineMedium : tt.displaySmall)?.copyWith(color: scheme.onSurface),
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const Key('m3TodayCreateBtn'),
                onPressed: onQuickCreate,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: OpticalText(context.t('新建速记', 'New')),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _MetricChip(
              key: const Key('m3MetricToday'),
              icon: Icons.event_rounded,
              label: context.t('今日 ${todayOcc.length} 场日程', '${todayOcc.length} events today'),
              onTap: () => onOpenSchedule(M3ScheduleTab.month),
            ),
            _MetricChip(
              key: const Key('m3MetricTasks'),
              icon: Icons.task_alt_rounded,
              label: taskCounts.overdue > 0
                  ? context.t('$openTasks 待办 · ${taskCounts.overdue} 逾期', '$openTasks tasks · ${taskCounts.overdue} overdue')
                  : context.t('$openTasks 项待办', '$openTasks open tasks'),
              alert: taskCounts.overdue > 0,
              onTap: () => onOpenTasks(taskCounts.overdue > 0 ? SmartList.overdue : SmartList.today),
            ),
            _MetricChip(
              key: const Key('m3MetricCountdowns'),
              icon: Icons.timer_outlined,
              label: context.t('${countdowns.length} 项倒计时', '${countdowns.length} countdowns'),
              onTap: () => onOpenSchedule(M3ScheduleTab.countdowns),
            ),
            _MetricChip(
              key: const Key('m3MetricFiles'),
              icon: Icons.folder_outlined,
              label: context.t('${recentFiles.length} 个文件', '${recentFiles.length} files'),
              onTap: onOpenFiles,
            ),
          ],
        ),
      ],
    );

    // Expressive Hero Live Countdown Strip
    final countdownStrip = countdowns.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    context.t('实时倒计时', 'Live Countdowns'),
                    style: tt.titleMedium?.copyWith(color: scheme.onSurface),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const Key('m3TodayAllCountdowns'),
                    onPressed: () => onOpenSchedule(M3ScheduleTab.countdowns),
                    child: OpticalText(context.t('全部倒计时', 'View all')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LiveCountdownTicker(
                builder: (ctx, tickNow) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < countdowns.take(6).length; i++) ...[
                          if (i > 0) const SizedBox(width: 12),
                          () {
                            final entry = countdowns[i];
                            final live = liveCountdown(entry, tickNow);
                            if (live == null) return const SizedBox.shrink();
                            final isHero = i == 0 && !live.isPast;
                            final bg = isHero
                                ? scheme.primaryContainer
                                : (scheme.brightness == Brightness.dark
                                    ? scheme.surfaceContainerHigh
                                    : scheme.surfaceContainerLowest);
                            final fg = isHero ? scheme.onPrimaryContainer : scheme.onSurface;
                            final sub = isHero
                                ? scheme.onPrimaryContainer.withValues(alpha: 0.78)
                                : scheme.onSurfaceVariant;
                            return SizedBox(
                              width: compact ? 296 : 328,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 124),
                                child: M3ExpressiveCard(
                                  color: bg,
                                  padding: const EdgeInsets.all(18),
                                  onTap: () {
                                    final item = sync?.items[entry.id];
                                    if (item != null) onOpenCalendar(item);
                                  },
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              entry.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: tt.titleSmall?.copyWith(color: fg),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            formatIsoDate(live.target),
                                            style: tt.labelSmall?.copyWith(
                                              color: sub,
                                              fontFeatures: M3Tokens.tabular,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          live.compactText,
                                          maxLines: 1,
                                          style: tt.headlineMedium?.copyWith(
                                            color: live.isPast ? sub : (isHero ? fg : scheme.primary),
                                            fontFeatures: M3Tokens.tabular,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        calendarRoleLabel(entry.role),
                                        style: tt.labelSmall?.copyWith(color: sub),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }(),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );

    // Card 1: Today's Schedule
    final scheduleCard = M3ExpressiveCard(
      key: const Key('m3CardSchedule'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHead(
            icon: Icons.calendar_today_rounded,
            title: showingUpcoming
                ? context.t('未来 7 天日程', 'Next 7 Days')
                : context.t('今日日程', "Today's Schedule"),
            actionLabel: context.t('打开日历', 'Calendar'),
            onAction: () => onOpenSchedule(M3ScheduleTab.month),
          ),
          const SizedBox(height: 12),
          if (scheduleOcc.isEmpty)
            _QuietEmpty(text: context.t('未来 7 天暂无安排，享受轻松时光', 'Clear schedule for the next 7 days'))
          else
            for (var i = 0; i < scheduleOcc.take(5).length; i++) ...[
              if (i > 0) const Divider(height: 16),
              _ScheduleItem(
                occ: scheduleOcc[i],
                showDate: showingUpcoming,
                onTap: () {
                  final item = sync?.items[scheduleOcc[i].itemId];
                  if (item != null) onOpenCalendar(item);
                },
              ),
            ],
        ],
      ),
    );

    // Card 2: Interactive Focus Tasks
    final tasksCard = M3ExpressiveCard(
      key: const Key('m3CardTasks'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHead(
            icon: Icons.task_alt_rounded,
            title: context.t('焦点任务', 'Focus Tasks'),
            badge: (openTasks + doneTasks) > 0 ? '$doneTasks/${openTasks + doneTasks}' : null,
            actionLabel: context.t('全部任务', 'All tasks'),
            onAction: () => onOpenTasks(SmartList.overview),
          ),
          const SizedBox(height: 12),
          if (focusTasks.isEmpty)
            _QuietEmpty(text: context.t('所有待办均已完成', 'All tasks caught up'))
          else
            for (var i = 0; i < focusTasks.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _FocusTaskItem(
                task: focusTasks[i],
                overdue: taskHealth(focusTasks[i].id, byTaskId) == TaskHealth.overdue,
                now: now,
                onToggle: sync == null ? null : () => unawaited(_toggleTask(context, sync, focusTasks[i])),
                onOpen: () {
                  final item = sync?.items[focusTasks[i].id];
                  if (item != null) onOpenTask(item);
                },
              ),
            ],
        ],
      ),
    );

    // Card 3: Subscriptions Digest
    final subsCard = M3ExpressiveCard(
      key: const Key('m3CardSubs'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHead(
            icon: Icons.autorenew_rounded,
            title: context.t('周期订阅', 'Subscriptions'),
            badge: subTotals.isEmpty
                ? null
                : subTotals
                    .take(2)
                    .map((t) => '${formatMoney(t.monthlyAverage, t.currency)}/${tr('月', 'mo')}')
                    .join(' · '),
            actionLabel: context.t('账本', 'Ledger'),
            onAction: () => onOpenSchedule(M3ScheduleTab.subscriptions),
          ),
          const SizedBox(height: 12),
          if (subscriptions.isEmpty)
            _QuietEmpty(text: context.t('还没有记录周期订阅', 'No subscriptions tracked'))
          else
            for (var i = 0; i < subscriptions.take(4).length; i++) ...[
              if (i > 0) const Divider(height: 14),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  final item = sync?.items[subscriptions[i].id];
                  if (item != null) onOpenCalendar(item);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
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
                                color: scheme.onSurfaceVariant,
                                fontFeatures: M3Tokens.tabular,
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
                            color: scheme.primary,
                            fontFeatures: M3Tokens.tabular,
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

    // Card 4: Recent Notes
    final notesCard = M3ExpressiveCard(
      key: const Key('m3CardNotes'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHead(
            icon: Icons.article_outlined,
            title: context.t('最近笔记', 'Recent Notes'),
            actionLabel: context.t('全部流', 'Stream'),
            onAction: onOpenStream,
          ),
          const SizedBox(height: 12),
          if (recentPages.isEmpty)
            _QuietEmpty(text: context.t('还没有笔记页面', 'No note pages yet'))
          else
            for (var i = 0; i < recentPages.take(4).length; i++) ...[
              if (i > 0) const Divider(height: 14),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onOpenNote(recentPages[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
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
                                style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        m3RelativeTime(DateTime.fromMillisecondsSinceEpoch(recentPages[i].updatedAt), now: now),
                        style: tt.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFeatures: M3Tokens.tabular,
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
        final wide = c.maxWidth >= 880;
        final twoCol = c.maxWidth >= 640 && !wide;
        return ListView(
          key: const Key('m3PageToday'),
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 28,
            compact ? 12 : 20,
            compact ? 16 : 28,
            M3Tokens.pageBottomPadding(context),
          ),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1184),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heroHeader,
                    if (countdownStrip != null) ...[
                      const SizedBox(height: 24),
                      countdownStrip,
                    ],
                    const SizedBox(height: 24),
                    if (wide) ...[
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 6, child: scheduleCard),
                            const SizedBox(width: 16),
                            Expanded(flex: 5, child: tasksCard),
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
                    ] else if (twoCol) ...[
                      scheduleCard,
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: tasksCard),
                          const SizedBox(width: 14),
                          Expanded(child: subsCard),
                        ],
                      ),
                      const SizedBox(height: 14),
                      notesCard,
                    ] else ...[
                      scheduleCard,
                      const SizedBox(height: 14),
                      tasksCard,
                      const SizedBox(height: 14),
                      subsCard,
                      const SizedBox(height: 14),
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

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.alert = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = alert
        ? scheme.errorContainer
        : (scheme.brightness == Brightness.dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest);
    final fg = alert ? scheme.onErrorContainer : scheme.onSurface;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(M3Tokens.rPill),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: alert ? scheme.onErrorContainer : scheme.primary),
              const SizedBox(width: 7),
              OpticalText(
                label,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: (Theme.of(context).textTheme.labelLarge ?? const TextStyle(fontSize: 14)).copyWith(
                  color: fg,
                  height: 1.2,
                  fontFeatures: M3Tokens.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardHead extends StatelessWidget {
  const _CardHead({
    required this.icon,
    required this.title,
    this.badge,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String? badge;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: scheme.secondaryContainer.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 17, color: scheme.onSecondaryContainer),
        ),
        const SizedBox(width: 10),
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
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(M3Tokens.rPill),
                  ),
                  child: OpticalText(
                    badge!,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: (tt.labelSmall ?? const TextStyle(fontSize: 12)).copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.15,
                      fontFeatures: M3Tokens.tabular,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        TextButton(
          onPressed: onAction,
          child: OpticalText(actionLabel),
        ),
      ],
    );
  }
}

class _QuietEmpty extends StatelessWidget {
  const _QuietEmpty({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ScheduleItem extends StatelessWidget {
  const _ScheduleItem({
    required this.occ,
    required this.showDate,
    required this.onTap,
  });

  final CalendarOccurrence occ;
  final bool showDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final timeStr = showDate
        ? '${occ.date.month}/${occ.date.day}'
        : (occ.allDay ? context.t('全天', 'All day') : (occ.startTime ?? context.t('全天', 'All day')));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 64,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                timeStr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelMedium?.copyWith(
                  color: scheme.onPrimaryContainer,
                  fontFeatures: M3Tokens.tabular,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(occ.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleSmall),
                  if (occ.subtitle != null && occ.subtitle!.trim().isNotEmpty)
                    Text(
                      occ.subtitle!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              calendarRoleLabel(occ.role ?? CalendarRole.event),
              style: tt.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _FocusTaskItem extends StatelessWidget {
  const _FocusTaskItem({
    required this.task,
    required this.overdue,
    required this.now,
    required this.onToggle,
    required this.onOpen,
  });

  final TaskRecord task;
  final bool overdue;
  final DateTime now;
  final VoidCallback? onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    String? dueText;
    if (task.dueAt != null) {
      final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
      final diff = daysBetween(dateOnly(now), dateOnly(due));
      dueText = diff == 0
          ? context.t('今天', 'Today')
          : diff == 1
              ? context.t('明天', 'Tomorrow')
              : diff < 0
                  ? context.t('逾期 ${-diff}天', '${-diff}d late')
                  : '${due.month}/${due.day}';
    }
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.42),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
          child: Row(
            children: [
              IconButton(
                tooltip: context.t('切换完成状态', 'Toggle completion'),
                onPressed: onToggle,
                icon: Icon(
                  task.isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: task.isDone
                      ? scheme.primary
                      : (overdue ? scheme.error : scheme.onSurfaceVariant),
                ),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Text(
                  task.title.isEmpty ? context.t('（无标题）', '(Untitled)') : task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: task.isDone ? scheme.onSurfaceVariant : scheme.onSurface,
                    decoration: task.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (dueText != null) ...[
                const SizedBox(width: 8),
                Text(
                  dueText,
                  style: tt.labelSmall?.copyWith(
                    color: overdue ? scheme.error : scheme.primary,
                    fontFeatures: M3Tokens.tabular,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
