import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../calendar/dates.dart';
import '../../l10n/strings.dart';
import '../../m3/pages/m3_tasks_page.dart';
import '../../sync/controller.dart';
import '../../sync/models.dart';
import '../../tasks/actions.dart';
import '../../tasks/lists.dart';
import '../../tasks/model.dart';
import '../../tasks/progress.dart';
import '../../widgets/ui.dart';
import '../apple_components.dart';
import '../apple_theme.dart';

/// Authentic Apple Reminders workspace (macOS / iPadOS 2-pane smart grid +
/// crisp circular completion checkboxes + full detail editor).
class AppleTasksPage extends StatefulWidget {
  const AppleTasksPage({
    super.key,
    this.initialList,
    required this.onOpenTask,
  });

  final SmartList? initialList;
  final void Function(Item item) onOpenTask;

  @override
  State<AppleTasksPage> createState() => AppleTasksPageState();
}

class AppleTasksPageState extends State<AppleTasksPage> {
  late SmartList _list = widget.initialList ?? SmartList.overview;
  TaskSort _sort = TaskSort.importance;
  String? _tag;
  String _query = '';
  final _search = TextEditingController();

  void setSmartList(SmartList list) {
    if (!mounted) return;
    setState(() => _list = list);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _quickCreate(SyncController sync) async {
    final res = await showM3QuickTaskSheet(context);
    if (res == null || res.title.trim().isEmpty || !mounted) return;
    final item = await sync.createTask(title: res.title.trim());
    if (res.dueAt != null || res.importance != TaskImportance.none) {
      final task = TaskRecord.fromItem(item);
      if (res.dueAt != null) {
        task.dueAt = res.dueAt;
        task.allDay = true;
      }
      task.importance = res.importance;
      await sync.enqueueUpdate(item.id, payload: task.toPayload());
    }
    if (mounted && res.openDetail) widget.onOpenTask(item);
  }

  Future<void> _toggle(SyncController sync, TaskRecord task) async {
    final wasDone = task.isDone;
    final prevPayload = Map<String, dynamic>.from(sync.items[task.id]?.payload ?? task.toPayload());
    await applyTaskStatus(sync, task.id, wasDone ? TaskStatus.todo : TaskStatus.done);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          wasDone
              ? context.t('已标为未完成', 'Marked incomplete')
              : context.t('已完成「${task.title}」', 'Completed "${task.title}"'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          label: context.t('撤销', 'Undo'),
          onPressed: () => unawaited(sync.enqueueUpdate(task.id, payload: prevPayload)),
        ),
      ),
    );
  }

  String _dueLabel(TaskRecord task, DateTime now) {
    final d = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
    final diff = daysBetween(dateOnly(now), dateOnly(d));
    if (diff == 0) return context.t('今天', 'Today');
    if (diff == 1) return context.t('明天', 'Tomorrow');
    if (diff == -1) return context.t('昨天', 'Yesterday');
    if (diff < 0) return context.t('逾期 ${-diff} 天', '${-diff}d overdue');
    return '${d.month}/${d.day}';
  }

  (IconData, Color) _smartListStyle(SmartList l, ApplePalette pal) => switch (l) {
    SmartList.overview => (CupertinoIcons.tray_fill, pal.accent),
    SmartList.today => (CupertinoIcons.calendar_today, pal.accent),
    SmartList.upcoming => (CupertinoIcons.calendar, pal.red),
    SmartList.overdue => (CupertinoIcons.exclamationmark_circle_fill, pal.red),
    SmartList.inProgress => (CupertinoIcons.clock_fill, pal.orange),
    SmartList.atRisk => (CupertinoIcons.bolt_fill, pal.orange),
    SmartList.incomplete => (CupertinoIcons.circle, pal.indigo),
    SmartList.milestone => (CupertinoIcons.flag_fill, pal.orange),
    SmartList.done => (CupertinoIcons.checkmark_circle_fill, pal.green),
  };

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = AppleTokens.isCompact(context);
    final now = DateTime.now();
    final byId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final counts = overviewCounts(byId, now: now);
    final rows = selectTasks(byId: byId, list: _list, sort: _sort, query: _query, tag: _tag, now: now);
    final tags = allTaskTags(byId.values);
    final openCount = byId.values.where((t) => t.isOpen).length;

    const smartTiles = <SmartList>[
      SmartList.overview,
      SmartList.today,
      SmartList.upcoming,
      SmartList.overdue,
      SmartList.milestone,
      SmartList.done,
    ];

    int countFor(SmartList l) => selectTasks(byId: byId, list: l, now: now).length;

    Widget buildSmartCard(SmartList l) {
      final active = _list == l;
      final (icon, color) = _smartListStyle(l, pal);
      final count = countFor(l);
      return AppleCard(
        key: Key('appleSmart-${l.name}'),
        color: active ? color : pal.card,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        onTap: () => setState(() => _list = l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppleIconBadge(
                  icon: icon,
                  color: active ? Colors.white.withValues(alpha: 0.24) : color,
                  size: 26,
                  iconSize: 14,
                  circle: true,
                ),
                const Spacer(),
                Text(
                  '$count',
                  style: tt.titleLarge?.copyWith(
                    color: active ? Colors.white : pal.label,
                    fontFeatures: AppleTokens.tabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              smartListLabel(l),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelLarge?.copyWith(
                color: active ? Colors.white : pal.secondaryLabel,
              ),
            ),
          ],
        ),
      );
    }

    final header = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(smartListLabel(_list), style: tt.headlineMedium),
              Text(
                context.t(
                  '$openCount 项未完成${counts.overdue > 0 ? ' · ${counts.overdue} 项逾期' : ''}',
                  '$openCount open${counts.overdue > 0 ? ' · ${counts.overdue} overdue' : ''}',
                ),
                style: tt.bodySmall?.copyWith(
                  color: counts.overdue > 0 ? pal.red : pal.secondaryLabel,
                  fontFeatures: AppleTokens.tabular,
                ),
              ),
            ],
          ),
        ),
        PopupMenuButton<TaskSort>(
          tooltip: context.t('排序方式', 'Sort'),
          initialValue: _sort,
          onSelected: (v) => setState(() => _sort = v),
          itemBuilder: (ctx) => [
            for (final s in TaskSort.values)
              PopupMenuItem(
                value: s,
                child: OpticalText(ctx.isEn ? 'By ${taskSortLabel(s)}' : '按${taskSortLabel(s)}'),
              ),
          ],
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: pal.fill, borderRadius: BorderRadius.circular(AppleTokens.rControl)),
            child: Icon(CupertinoIcons.arrow_up_arrow_down, size: 16, color: pal.accent),
          ),
        ),
        if (sync != null) ...[
          const SizedBox(width: 8),
          AppleButton(
            key: const Key('appleTasksAddBtn'),
            icon: CupertinoIcons.plus,
            label: context.t('新建任务', 'New Reminder'),
            onPressed: () => unawaited(_quickCreate(sync)),
          ),
        ],
      ],
    );

    final listContent = rows.isEmpty
        ? AppleEmptyState(
            icon: CupertinoIcons.checkmark_circle,
            title: context.t('此列表暂无任务', 'No reminders here'),
            message: context.t('点击右上角新建提醒任务，支持子任务、旗标与截止日期。', 'Create a reminder with due dates and subtasks.'),
          )
        : AppleGroupedSection(
            dividerIndent: 50,
            children: [
              for (final task in rows)
                () {
                  final overdue = taskHealth(task.id, byId) == TaskHealth.overdue;
                  return InkWell(
                    key: Key('appleTaskRow-${task.id}'),
                    onTap: () {
                      final item = sync?.items[task.id];
                      if (item != null) widget.onOpenTask(item);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          GestureDetector(
                            onTap: sync == null ? null : () => unawaited(_toggle(sync, task)),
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
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  task.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.bodyLarge?.copyWith(
                                    color: task.isDone ? pal.tertiaryLabel : pal.label,
                                    decoration: task.isDone ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                                if (task.dueAt != null || taskTags(task).isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Wrap(
                                    spacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      if (task.dueAt != null)
                                        Text(
                                          _dueLabel(task, now),
                                          style: tt.labelSmall?.copyWith(
                                            color: overdue ? pal.red : pal.secondaryLabel,
                                            fontFeatures: AppleTokens.tabular,
                                          ),
                                        ),
                                      for (final tag in taskTags(task).take(3))
                                        Text(
                                          '#$tag',
                                          style: tt.labelSmall?.copyWith(color: pal.accent),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (task.milestone) ...[
                            Icon(CupertinoIcons.flag_fill, size: 14, color: pal.orange),
                            const SizedBox(width: 8),
                          ],
                          Icon(CupertinoIcons.chevron_forward, size: 14, color: pal.tertiaryLabel),
                        ],
                      ),
                    ),
                  );
                }(),
            ],
          );

    return LayoutBuilder(
      builder: (context, box) {
        final twoPane = box.maxWidth >= 820;
        final smartGrid = Column(
          children: [
            for (var i = 0; i < smartTiles.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: buildSmartCard(smartTiles[i])),
                  const SizedBox(width: 10),
                  Expanded(child: buildSmartCard(smartTiles[i + 1])),
                ],
              ),
            ],
          ],
        );

        final tagChips = tags.isEmpty
            ? null
            : Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (t, c) in tags.take(12))
                    FilterChip(
                      selected: _tag?.toLowerCase() == t.toLowerCase(),
                      label: OpticalText('#$t · $c'),
                      onSelected: (_) => setState(() {
                        _tag = _tag?.toLowerCase() == t.toLowerCase() ? null : t;
                      }),
                    ),
                ],
              );

        if (twoPane) {
          return Padding(
            key: const Key('applePageTasks'),
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 268,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppleSearchField(
                              controller: _search,
                              hintText: context.t('搜索提醒…', 'Search…'),
                              onChanged: (v) => setState(() => _query = v),
                            ),
                            const SizedBox(height: 14),
                            smartGrid,
                            if (tagChips != null) ...[
                              const SizedBox(height: 16),
                              Text(context.t('标签', 'Tags'), style: tt.labelMedium?.copyWith(color: pal.secondaryLabel)),
                              const SizedBox(height: 8),
                              tagChips,
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          header,
                          const SizedBox(height: 14),
                          Expanded(child: SingleChildScrollView(child: listContent)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return ListView(
          key: const Key('applePageTasks'),
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 24,
            compact ? 12 : 18,
            compact ? 16 : 24,
            AppleTokens.pageBottomPadding(context),
          ),
          children: [
            header,
            const SizedBox(height: 12),
            AppleSearchField(
              controller: _search,
              hintText: context.t('搜索提醒…', 'Search…'),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            smartGrid,
            if (tagChips != null) ...[
              const SizedBox(height: 12),
              tagChips,
            ],
            const SizedBox(height: 14),
            listContent,
          ],
        );
      },
    );
  }
}
