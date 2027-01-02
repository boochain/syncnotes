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
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../tasks/actions.dart';
import '../../tasks/lists.dart';
import '../../tasks/model.dart';
import '../../tasks/progress.dart';
import '../../widgets/countdown_widgets.dart';
import '../../widgets/ui.dart';
import '../studio_primitives.dart';
import '../studio_theme.dart';
import 'studio_tasks_view.dart';

/// Things 3 × Fantastical-grade Actionable Today view:
/// - ZERO empty dashboard KPI cards, ZERO rainbow sticker tiles, ZERO duplicate headers.
/// - Clean editorial focus stream: today's events & live countdowns, inline task
///   quick-add + interactive today/overdue tasks, and pinned/recent notes.
/// - On wide desktop (>= 1020px), clicking a task opens its live inspector right
///   beside the focus list without leaving Today.
class StudioTodayView extends StatefulWidget {
  const StudioTodayView({
    super.key,
    required this.onOpenNote,
    required this.onOpenCalendarItem,
    required this.onGoNotes,
    required this.onGoTasks,
    required this.onGoCalendar,
    required this.onOpenTaskMobile,
  });

  final void Function(Item note) onOpenNote;
  final void Function(Item calItem) onOpenCalendarItem;
  final VoidCallback onGoNotes;
  final VoidCallback onGoTasks;
  final VoidCallback onGoCalendar;
  final void Function(Item taskItem) onOpenTaskMobile;

  @override
  State<StudioTodayView> createState() => _StudioTodayViewState();
}

class _StudioTodayViewState extends State<StudioTodayView> {
  final _quickTaskCtl = TextEditingController();
  String? _selectedTaskId;

  @override
  void dispose() {
    _quickTaskCtl.dispose();
    super.dispose();
  }

  String _dateSubtitle(DateTime now) {
    if (AppI18n.isEn) {
      const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return '${w[now.weekday - 1]}, ${shortMonthLabel(now.month)} ${now.day}';
    }
    const w = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    final lunar = lunarCellLabel(now);
    return '${now.month}月${now.day}日 ${w[now.weekday - 1]}${lunar == null ? '' : ' · 农历$lunar'}';
  }

  Future<void> _addTodayTask(SyncController sync) async {
    final title = _quickTaskCtl.text.trim();
    if (title.isEmpty) return;
    _quickTaskCtl.clear();
    final item = await sync.createTask(title: title);
    final rec = TaskRecord.fromItem(item)
      ..dueAt = dateOnly(DateTime.now()).millisecondsSinceEpoch
      ..allDay = true;
    await sync.enqueueUpdate(item.id, payload: rec.toPayload());
    if (mounted) setState(() => _selectedTaskId = item.id);
  }

  Future<void> _toggleTask(SyncController sync, TaskRecord task) async {
    final wasDone = task.isDone;
    await applyTaskStatus(sync, task.id, wasDone ? TaskStatus.todo : TaskStatus.done);
    if (!mounted) return;
    final m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(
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
    final p = StudioPalette.of(context);
    final sync = AppScope.maybeOf(context);
    final compact = StudioTokens.isCompact(context);
    final now = DateTime.now();
    final today = dateOnly(now);

    final allItems = sync?.items.values ?? const <Item>[];
    final byTaskId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);

    final overdueTasks = selectTasks(byId: byTaskId, list: SmartList.overdue, now: now);
    final todayTasks = selectTasks(byId: byTaskId, list: SmartList.today, now: now);
    final openFallback = (overdueTasks.isEmpty && todayTasks.isEmpty)
        ? selectTasks(byId: byTaskId, list: SmartList.incomplete, now: now).take(8).toList()
        : const <TaskRecord>[];
    final seenIds = <String>{};
    final displayTasks = <TaskRecord>[
      for (final t in [...overdueTasks, ...todayTasks, ...openFallback])
        if (seenIds.add(t.id)) t,
    ];

    final scheduleOcc = occurrencesInRange(
      items: allItems,
      start: today,
      end: addDays(today, 7),
      today: now,
    ).where((o) => !o.isTask && o.role != CalendarRole.subscription).toList();
    final countdowns = activeCountdownEntries(allItems, now: now).take(3).toList();
    final countdownIds = {for (final c in countdowns) c.id};
    final todayEvents = scheduleOcc.where((o) => sameDay(o.date, today) && !countdownIds.contains(o.itemId)).toList();
    final upcomingEvents = scheduleOcc.where((o) => !sameDay(o.date, today) && !countdownIds.contains(o.itemId)).take(4).toList();
    final subscriptions = [
      for (final item in allItems)
        if (item.lifecycle == Lifecycle.active) CalendarEntry.fromItem(item),
    ].whereType<CalendarEntry>().where((e) => e.role == CalendarRole.subscription).toList();
    final subTotals = subscriptionTotals(subscriptions, now);

    final recentNotes = [
      for (final item in allItems)
        if (item.lifecycle == Lifecycle.active && isNoteType(item.type) && !isTemplate(item)) item,
    ]..sort((a, b) {
        if (isPinned(a) != isPinned(b)) return isPinned(a) ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });

    final selectedTaskItem = (_selectedTaskId != null && sync != null) ? sync.items[_selectedTaskId!] : null;
    final activeTaskItem =
        (selectedTaskItem != null && selectedTaskItem.lifecycle == Lifecycle.active && TaskRecord.isTaskItem(selectedTaskItem))
            ? selectedTaskItem
            : null;

    Widget sectionHeader(String title, {String? count, String? action, VoidCallback? onAction}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            OpticalText(
              title,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.25),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              OpticalText(
                count,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: p.ink3,
                  fontFeatures: StudioTokens.tabular,
                ),
              ),
            ],
            const Spacer(),
            if (action != null && onAction != null)
              StudioButton(variant: StudioBtnVariant.ghost, height: 26, label: action, onPressed: onAction),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final showSplitInspector = box.maxWidth >= 960 && activeTaskItem != null && sync != null;

        final mainStream = Column(
          key: const Key('studioPageToday'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact)
              StudioPaneHeader(
                title: context.t('今天', 'Today'),
                subtitle: _dateSubtitle(now),
                trailing: [
                  StudioButton(
                    variant: StudioBtnVariant.subtle,
                    icon: CupertinoIcons.calendar,
                    label: context.t('日历', 'Calendar'),
                    onPressed: widget.onGoCalendar,
                  ),
                  StudioButton(
                    variant: StudioBtnVariant.primary,
                    icon: CupertinoIcons.plus,
                    label: context.t('新建笔记', 'New Note'),
                    onPressed: () async {
                      if (sync == null) return;
                      final item = await sync.createNote(title: context.t('无标题笔记', 'Untitled'));
                      if (mounted) widget.onOpenNote(item);
                    },
                  ),
                ],
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  compact ? 16 : 36,
                  compact ? 12 : 24,
                  compact ? 16 : 36,
                  compact ? StudioTokens.mobileTabHeight + MediaQuery.paddingOf(context).bottom + 24 : 40,
                ),
                children: [
                  Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (compact) ...[
                            Text(
                              _dateSubtitle(now),
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: p.ink3),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // 1. Live Countdowns & Schedule Strip (only when items exist — zero empty toy boxes!)
                          if (countdowns.isNotEmpty || todayEvents.isNotEmpty || upcomingEvents.isNotEmpty) ...[
                            sectionHeader(
                              todayEvents.isNotEmpty
                                  ? context.t('今日日程与倒计时', "TODAY'S SCHEDULE")
                                  : context.t('近期日程与倒计时', 'UPCOMING'),
                              action: context.t('打开日历', 'Calendar'),
                              onAction: widget.onGoCalendar,
                            ),
                            Container(
                              decoration: BoxDecoration(
                                color: p.listPane,
                                borderRadius: BorderRadius.circular(p.cardRadius),
                                border: Border.all(color: p.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  if (countdowns.isNotEmpty)
                                    LiveCountdownTicker(
                                      builder: (_, tickNow) => Column(
                                        children: [
                                          for (var i = 0; i < countdowns.length; i++) ...[
                                            if (i > 0) Divider(height: 1, indent: 14, color: p.divider),
                                            () {
                                              final e = countdowns[i];
                                              final live = liveCountdown(e, tickNow);
                                              if (live == null) return const SizedBox.shrink();
                                              return InkWell(
                                                onTap: () {
                                                  final it = sync?.items[e.id];
                                                  if (it != null) widget.onOpenCalendarItem(it);
                                                },
                                                hoverColor: p.hover,
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                                  child: Row(
                                                    children: [
                                                      Container(
                                                        width: 3,
                                                        height: 16,
                                                        decoration: BoxDecoration(
                                                          color: p.accent,
                                                          borderRadius: BorderRadius.circular(2),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: Text(
                                                          e.title,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Text(
                                                        live.compactText,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight: FontWeight.w600,
                                                          color: live.isPast ? p.ink3 : p.accent,
                                                          fontFeatures: StudioTokens.tabular,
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
                                  for (final (idx, occ) in [...todayEvents, ...upcomingEvents].take(4).indexed) ...[
                                    if (countdowns.isNotEmpty || idx > 0) Divider(height: 1, indent: 14, color: p.divider),
                                    InkWell(
                                      onTap: () {
                                        final it = sync?.items[occ.itemId];
                                        if (it != null) widget.onOpenCalendarItem(it);
                                      },
                                      hoverColor: p.hover,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 58,
                                              child: Text(
                                                sameDay(occ.date, today)
                                                    ? (occ.allDay ? context.t('全天', 'All day') : (occ.startTime ?? ''))
                                                    : '${occ.date.month}/${occ.date.day}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: p.ink3,
                                                  fontFeatures: StudioTokens.tabular,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                occ.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink),
                                              ),
                                            ),
                                            Icon(CupertinoIcons.chevron_forward, size: 13, color: p.ink3),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 26),
                          ],

                          // 2. Actionable Tasks (Things 3 style with direct inline Quick-Add!)
                          sectionHeader(
                            overdueTasks.isNotEmpty || todayTasks.isNotEmpty
                                ? context.t('今日待办', 'TODAY TASKS')
                                : context.t('待办事项', 'TASKS'),
                            count: '${displayTasks.length}',
                            action: context.t('全部待办', 'All Tasks'),
                            onAction: widget.onGoTasks,
                          ),
                          if (sync != null)
                            Container(
                              height: 38,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: p.fill.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(p.controlRadius),
                              ),
                              child: Row(
                                children: [
                                  Icon(CupertinoIcons.plus, size: 15, color: p.ink3),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: TextField(
                                      key: const Key('studioTodayQuickTask'),
                                      controller: _quickTaskCtl,
                                      textInputAction: TextInputAction.done,
                                      onSubmitted: (_) => unawaited(_addTodayTask(sync)),
                                      style: TextStyle(fontSize: 13.5, color: p.ink),
                                      decoration: InputDecoration(
                                        isCollapsed: true,
                                        filled: false,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        hintText: context.t('添加今日待办，回车创建…', 'Add a task for today, press Enter…'),
                                        hintStyle: TextStyle(fontSize: 13.5, color: p.ink3),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 6),
                          if (displayTasks.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 4),
                              child: Text(
                                context.t('今天没有未完成待办，直接在上方输入框添加即可。', 'All clear for today. Add a task above anytime.'),
                                style: TextStyle(fontSize: 13, color: p.ink3),
                              ),
                            )
                          else
                            Column(
                              children: [
                                for (var i = 0; i < displayTasks.length; i++) ...[
                                  if (i > 0) Divider(height: 1, indent: 36, color: p.divider),
                                  () {
                                    final task = displayTasks[i];
                                    final overdue = taskHealth(task.id, byTaskId) == TaskHealth.overdue;
                                    final sel = _selectedTaskId == task.id && box.maxWidth >= 960;
                                    return Material(
                                      color: sel ? p.selected : Colors.transparent,
                                      borderRadius: BorderRadius.circular(p.controlRadius),
                                      child: InkWell(
                                        key: Key('studioTodayTask-${task.id}'),
                                        borderRadius: BorderRadius.circular(p.controlRadius),
                                        hoverColor: p.hover,
                                        onTap: () {
                                          final it = sync?.items[task.id];
                                          if (it == null) return;
                                          if (box.maxWidth >= 960) {
                                            setState(() => _selectedTaskId = task.id);
                                          } else {
                                            widget.onOpenTaskMobile(it);
                                          }
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                                          child: Row(
                                            children: [
                                              StudioCheckbox(
                                                checked: task.isDone,
                                                overdue: overdue,
                                                onTap: sync == null ? null : () => unawaited(_toggleTask(sync, task)),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  task.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w400,
                                                    color: task.isDone ? p.ink3 : p.ink,
                                                    decoration: task.isDone ? TextDecoration.lineThrough : null,
                                                  ),
                                                ),
                                              ),
                                              if (task.milestone) ...[
                                                const SizedBox(width: 6),
                                                Icon(CupertinoIcons.flag, size: 13, color: p.warning),
                                              ],
                                              if (task.dueAt != null) ...[
                                                const SizedBox(width: 8),
                                                Text(
                                                  () {
                                                    final d = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
                                                    final diff = daysBetween(today, dateOnly(d));
                                                    if (diff == 0) return context.t('今天', 'Today');
                                                    if (diff < 0) return context.t('逾期 ${-diff}天', '${-diff}d late');
                                                    return '${d.month}/${d.day}';
                                                  }(),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: overdue ? p.danger : p.ink3,
                                                    fontFeatures: StudioTokens.tabular,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }(),
                                ],
                              ],
                            ),

                          // 3. Recent & Pinned Notes (clean quiet hairline rows — zero boxes!)
                          if (recentNotes.isNotEmpty) ...[
                            const SizedBox(height: 28),
                            sectionHeader(
                              context.t('最近笔记', 'RECENT NOTES'),
                              count: '${recentNotes.length}',
                              action: context.t('全部笔记', 'All Notes'),
                              onAction: widget.onGoNotes,
                            ),
                            for (var i = 0; i < recentNotes.take(5).length; i++) ...[
                              if (i > 0) Divider(height: 1, indent: 26, color: p.divider),
                              InkWell(
                                borderRadius: BorderRadius.circular(p.controlRadius),
                                hoverColor: p.hover,
                                onTap: () => widget.onOpenNote(recentNotes[i]),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                                  child: Row(
                                    children: [
                                      Icon(
                                        isPinned(recentNotes[i]) ? CupertinoIcons.pin : CupertinoIcons.doc_text,
                                        size: 15,
                                        color: isPinned(recentNotes[i]) ? p.accent : p.ink3,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          recentNotes[i].displayTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.ink),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        studioRelativeTime(
                                          DateTime.fromMillisecondsSinceEpoch(recentNotes[i].updatedAt),
                                          now: now,
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.ink3,
                                          fontFeatures: StudioTokens.tabular,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],

                          // 4. Quiet Subscription Footnote (only if present)
                          if (subscriptions.isNotEmpty) ...[
                            const SizedBox(height: 28),
                            sectionHeader(
                              context.t('周期订阅', 'SUBSCRIPTIONS'),
                              count: subTotals.isEmpty
                                  ? '${subscriptions.length}'
                                  : subTotals
                                      .take(2)
                                      .map((t) => '${formatMoney(t.monthlyAverage, t.currency)}/${tr('月', 'mo')}')
                                      .join(' · '),
                              action: context.t('管理', 'Manage'),
                              onAction: widget.onGoCalendar,
                            ),
                            Container(
                              decoration: BoxDecoration(
                                color: p.listPane,
                                borderRadius: BorderRadius.circular(p.cardRadius),
                                border: Border.all(color: p.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  for (var i = 0; i < subscriptions.take(3).length; i++) ...[
                                    if (i > 0) Divider(height: 1, indent: 14, color: p.divider),
                                    () {
                                      final sub = subscriptions[i];
                                      final next = subscriptionNextCharge(sub, now);
                                      return InkWell(
                                        hoverColor: p.hover,
                                        onTap: () {
                                          final it = sync?.items[sub.id];
                                          if (it != null) widget.onOpenCalendarItem(it);
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                          child: Row(
                                            children: [
                                              Icon(CupertinoIcons.repeat, size: 14, color: p.ink3),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Text(
                                                  sub.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink),
                                                ),
                                              ),
                                              if (next != null) ...[
                                                const SizedBox(width: 8),
                                                Text(
                                                  '${next.month}/${next.day}',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: p.ink3,
                                                    fontFeatures: StudioTokens.tabular,
                                                  ),
                                                ),
                                              ],
                                              if (sub.billing?.amount != null) ...[
                                                const SizedBox(width: 10),
                                                Text(
                                                  formatMoney(
                                                    sub.billing!.amount!,
                                                    sub.billing?.currency ?? 'CNY',
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w500,
                                                    color: p.ink2,
                                                    fontFeatures: StudioTokens.tabular,
                                                  ),
                                                ),
                                              ],
                                              const SizedBox(width: 6),
                                              Icon(CupertinoIcons.chevron_forward, size: 13, color: p.ink3),
                                            ],
                                          ),
                                        ),
                                      );
                                    }(),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        if (!showSplitInspector) return mainStream;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: mainStream),
            Container(
              width: StudioTokens.inspectorWidth,
              decoration: BoxDecoration(
                color: p.listPane,
                border: Border(left: BorderSide(color: p.divider)),
              ),
              child: StudioTaskInspector(
                key: ValueKey('today-insp-${activeTaskItem.id}'),
                sync: sync,
                item: activeTaskItem,
                onClose: () => setState(() => _selectedTaskId = null),
              ),
            ),
          ],
        );
      },
    );
  }
}
