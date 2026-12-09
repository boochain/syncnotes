import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
import '../tasks/actions.dart';
import '../tasks/lists.dart';
import '../tasks/model.dart';
import '../tasks/plan.dart';
import '../tasks/progress.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/progress_ring.dart';
import '../widgets/shell_shortcuts.dart';
import '../widgets/stage.dart';
import '../widgets/ui.dart';
import 'task_editor.dart';
import 'task_quick_add.dart';

class TasksPage extends StatefulWidget {
  const TasksPage({super.key, this.onOpenSourcePage});

  final void Function(Item page)? onOpenSourcePage;

  @override
  State<TasksPage> createState() => TasksPageState();
}

class TasksPageState extends State<TasksPage> {
  SmartList _list = SmartList.overview;
  String _board = 'list';
  TaskSort _sort = TaskSort.importance;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  final _stack = <String>[];
  final _editor = GlobalKey<TaskEditorState>();

  String? get openTaskId => _stack.isEmpty ? null : _stack.last;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void openTask(Item item, {bool push = false}) {
    if (!TaskRecord.isTaskItem(item)) return;
    setState(() {
      if (push) {
        if (_stack.isEmpty || _stack.last != item.id) _stack.add(item.id);
      } else {
        _stack
          ..clear()
          ..add(item.id);
      }
    });
  }

  /// Returns true if this press closed an editor or popped a subtask.
  bool handleBack() {
    if (_stack.isEmpty) return false;
    if (_stack.length > 1) {
      unawaited(_editor.currentState?.flush());
      setState(() => _stack.removeLast());
      return true;
    }
    final ed = _editor.currentState;
    if (ed != null) {
      unawaited(ed.close());
    } else {
      setState(() => _stack.clear());
    }
    return true;
  }

  Future<void> _create(SyncController sync) async {
    final quick = await promptQuickTask(context);
    if (quick == null || quick.title.isEmpty || !mounted) return;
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
    if (mounted) openTask(item);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final openId = openTaskId;
    final openItem = openId == null ? null : sync?.items[openId];
    return CallbackShortcuts(
      bindings: offWebKeyBindings(LogicalKeyboardKey.keyF, () => _searchFocus.requestFocus()),
      child: Focus(
        child: PageFrame(
          pageKey: const Key('pageTasks'),
          child: openItem != null && sync != null
              ? TaskEditor(
                  key: _editor,
                  sync: sync,
                  item: openItem,
                  onClose: () => setState(() => _stack.clear()),
                  onOpenTask: (task) => openTask(task, push: true),
                  onOpenSource: widget.onOpenSourcePage,
                )
              : _dashboard(context, colors, sync),
        ),
      ),
    );
  }

  Widget _dashboard(BuildContext context, AppColors colors, SyncController? sync) {
    final byId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final now = DateTime.now();
    final counts = overviewCounts(byId, now: now);
    final rows = selectTasks(byId: byId, list: _list, sort: _sort, query: _query, now: now);
    final listCounts = {
      for (final l in SmartList.values)
        if (l != SmartList.overview) l: selectTasks(byId: byId, list: l, now: now).length,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final rail = constraints.maxWidth >= 640;
        final main = _taskMain(context, colors, sync, byId, counts, rows, wide: rail, now: now);
        if (!rail) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
                  children: [
                    for (final list in SmartList.values)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.xs),
                        child: _RailItem(
                          key: Key('taskList-${list.name}'),
                          icon: _listIcon(list),
                          label: smartListLabel(list),
                          count: listCounts[list],
                          selected: _list == list,
                          danger: list == SmartList.overdue,
                          compact: true,
                          onTap: () => setState(() => _list = list),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(child: main),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 196,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: colors.separator)),
                ),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(Space.s, Space.l, Space.s, Space.l),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, Space.s),
                      child: Text('智能列表', style: AppText.label.style.copyWith(color: colors.text3)),
                    ),
                    for (final list in SmartList.values) ...[
                      if (list == SmartList.incomplete) const SizedBox(height: Space.m),
                      _RailItem(
                        key: Key('taskList-${list.name}'),
                        icon: _listIcon(list),
                        label: smartListLabel(list),
                        count: listCounts[list],
                        selected: _list == list,
                        danger: list == SmartList.overdue,
                        onTap: () => setState(() => _list = list),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(child: main),
          ],
        );
      },
    );
  }

  static IconData _listIcon(SmartList list) => switch (list) {
    SmartList.overview => Icons.space_dashboard_outlined,
    SmartList.today => Icons.wb_sunny_outlined,
    SmartList.upcoming => Icons.event_outlined,
    SmartList.overdue => Icons.error_outline_rounded,
    SmartList.inProgress => Icons.timelapse_rounded,
    SmartList.atRisk => Icons.report_gmailerrorred_outlined,
    SmartList.incomplete => Icons.radio_button_unchecked_rounded,
    SmartList.done => Icons.task_alt_rounded,
    SmartList.milestone => Icons.flag_outlined,
  };

  Widget _taskMain(
    BuildContext context,
    AppColors colors,
    SyncController? sync,
    Map<String, TaskRecord> byId,
    OverviewCounts counts,
    List<TaskRecord> rows, {
    required bool wide,
    required DateTime now,
  }) {
    final open = byId.values.where((t) => t.isOpen).length;
    final hPad = wide ? Space.xl : Space.m;
    final search = TextField(
      key: const Key('taskSearch'),
      controller: _search,
      focusNode: _searchFocus,
      decoration: const InputDecoration(
        hintText: '搜索任务',
        isDense: true,
        prefixIcon: Icon(Icons.search_rounded, size: 18),
      ),
      onChanged: (v) => setState(() => _query = v),
    );
    final sort = PopupMenuButton<TaskSort>(
      key: const Key('taskSort'),
      tooltip: '排序',
      initialValue: _sort,
      onSelected: (v) => setState(() => _sort = v),
      itemBuilder: (context) => [
        for (final s in TaskSort.values) PopupMenuItem(value: s, child: Text('按${taskSortLabel(s)}')),
      ],
      child: Container(
        height: Sizes.input,
        padding: EdgeInsets.symmetric(horizontal: wide ? Space.m : Space.s + 2),
        decoration: BoxDecoration(
          border: Border.all(color: colors.stroke),
          borderRadius: BorderRadius.circular(Radii.small),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.swap_vert_rounded, size: wide ? 16 : 18, color: colors.text2),
            if (wide) const SizedBox(width: Space.xs),
            if (wide) Text('排序：${taskSortLabel(_sort)}', style: AppText.body.style.copyWith(color: colors.text)),
          ],
        ),
      ),
    );
    final board = PillSegmented<String>(
      selected: _board,
      iconOnly: !wide,
      onChanged: (v) => setState(() => _board = v),
      segments: const [
        Segment(key: Key('taskBoard-list'), value: 'list', label: '列表', icon: Icons.view_list_rounded),
        Segment(key: Key('taskBoard-gantt'), value: 'gantt', label: '甘特', icon: Icons.view_timeline_outlined),
        Segment(key: Key('taskBoard-burndown'), value: 'burndown', label: '燃尽', icon: Icons.show_chart_rounded),
      ],
    );
    final create = sync == null
        ? null
        : (wide
              ? FilledButton.icon(
                  key: const Key('taskCreate'),
                  onPressed: () => unawaited(_create(sync)),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('新建任务'),
                )
              : SizedBox(
                  width: Sizes.input,
                  height: Sizes.input,
                  child: Material(
                    color: colors.accentFill,
                    borderRadius: BorderRadius.circular(Radii.small),
                    child: InkWell(
                      key: const Key('taskCreate'),
                      borderRadius: BorderRadius.circular(Radii.small),
                      onTap: () => unawaited(_create(sync)),
                      child: Tooltip(
                        message: '新建任务',
                        child: Icon(Icons.add_rounded, color: colors.onAccent),
                      ),
                    ),
                  ),
                ));

    final listBody = rows.isEmpty
        ? EmptyState(
            key: const Key('taskEmpty'),
            icon: sync == null ? Icons.lock_outline_rounded : Icons.task_alt_rounded,
            title: sync == null ? '登录后即可建立任务' : (_query.isNotEmpty ? '没有匹配的任务' : '${smartListLabel(_list)}里没有任务'),
            message: sync == null ? null : '还没有符合条件的任务。点「新建」添加一项，或把页面里的待办块加入任务仪表盘。',
            tint: 'task',
          )
        : ListView.builder(
            padding: EdgeInsets.fromLTRB(hPad - Space.s, 0, hPad - Space.s, Space.xl),
            itemCount: rows.length,
            itemBuilder: (context, i) => _row(context, colors, sync!, byId, rows[i], now),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide || sync == null)
          PageHeader(
            title: wide ? smartListLabel(_list) : '',
            compact: !wide,
            padding: EdgeInsets.fromLTRB(hPad, wide ? Space.xl : Space.s, hPad, Space.s),
            subtitle: sync == null
                ? const Text('登录后可在这里管理任务：智能列表、加权进度、子任务与健康状态。')
                : Text('$open 项未完成${counts.overdue > 0 ? ' · ${counts.overdue} 项逾期' : ''}'),
            actions: [if (sync != null) board, ?create],
            bottom: sync == null
                ? null
                : Row(
                    children: [
                      Expanded(child: search),
                      const SizedBox(width: Space.s),
                      sort,
                    ],
                  ),
          )
        else
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, Space.s, hPad, Space.s),
            child: Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: Space.s),
                sort,
                const SizedBox(width: Space.s),
                board,
                if (create != null) ...[const SizedBox(width: Space.s), create],
              ],
            ),
          ),
        if (_board == 'gantt') _panel(colors, hPad, _gantt(colors, rows)),
        if (_board == 'burndown') _panel(colors, hPad, _burndown(colors, sync, byId)),
        if (_list == SmartList.overview && sync != null && _board == 'list')
          Padding(padding: EdgeInsets.fromLTRB(hPad, Space.s, hPad, Space.m), child: _overview(colors, counts, wide)),
        Expanded(child: listBody),
      ],
    );
  }

  Widget _panel(AppColors colors, double hPad, Widget child) {
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, Space.s, hPad, Space.m),
      child: Container(
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(
          color: colors.isDark ? colors.elevated : colors.background,
          borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(color: colors.stroke),
        ),
        child: child,
      ),
    );
  }

  Widget _overview(AppColors colors, OverviewCounts c, bool wide) {
    Widget card(String key, String label, int count, SmartList list, IconData icon, CategoryTint tint) {
      return Material(
        color: colors.isDark ? colors.elevated : colors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(color: colors.stroke),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key(key),
          onTap: () => setState(() => _list = list),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, Space.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    TintedIconTile(icon: icon, tint: tint, size: 28),
                    const Spacer(),
                    Text(
                      '$count',
                      style: AppText.display.style.copyWith(color: count > 0 ? colors.text : colors.text3, height: 1.1),
                    ),
                  ],
                ),
                const SizedBox(height: Space.s),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.style.copyWith(color: colors.text2),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final danger = CategoryTint(colors.danger, colors.danger.withValues(alpha: colors.isDark ? 0.18 : 0.10));
    final warn = CategoryTint(colors.warning, colors.warning.withValues(alpha: colors.isDark ? 0.18 : 0.12));
    final cards = [
      card('taskCard-overdue', '逾期', c.overdue, SmartList.overdue, Icons.error_outline_rounded, danger),
      card('taskCard-today', '今天', c.today, SmartList.today, Icons.wb_sunny_outlined, CategoryTint.of('note', colors)),
      card(
        'taskCard-inProgress',
        '进行中',
        c.inProgress,
        SmartList.inProgress,
        Icons.timelapse_rounded,
        CategoryTint.of('message', colors),
      ),
      card('taskCard-atRisk', '有风险', c.atRisk, SmartList.atRisk, Icons.report_gmailerrorred_outlined, warn),
      card(
        'taskCard-weekDone',
        '本周已完成',
        c.completedThisWeek,
        SmartList.done,
        Icons.task_alt_rounded,
        CategoryTint.of('task', colors),
      ),
    ];
    final progress = Container(
      padding: const EdgeInsets.all(Space.m),
      decoration: BoxDecoration(
        color: colors.accentContainer.withValues(alpha: colors.isDark ? 0.55 : 0.75),
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Row(
        children: [
          ProgressRing(value: c.overallProgress, size: 52, showPercent: true, color: colors.accent),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('总进度', style: AppText.bodyStrong.style.copyWith(color: colors.onAccentContainer)),
                const SizedBox(height: 2),
                Text(
                  c.totalActive == 0 ? '还没有任务' : '${c.doneCount}/${c.totalActive} 已完成',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.style.copyWith(color: colors.onAccentContainer.withValues(alpha: 0.8)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (!wide) {
      return Column(
        key: const Key('taskOverview'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          progress,
          const SizedBox(height: Space.s),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.s),
              itemBuilder: (_, i) => SizedBox(width: 112, child: cards[i]),
            ),
          ),
        ],
      );
    }
    return IntrinsicHeight(
      key: const Key('taskOverview'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 2, child: progress),
          for (final card in cards) ...[const SizedBox(width: Space.s), Expanded(flex: 1, child: card)],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    AppColors colors,
    SyncController sync,
    Map<String, TaskRecord> byId,
    TaskRecord task,
    DateTime now,
  ) {
    final progress = taskProgress(task.id, byId);
    final health = taskHealth(task.id, byId);
    final closed = task.isDone || task.isCancelled;
    final chips = <Widget>[
      if (task.dueAt != null)
        MetaChip(
          icon: Icons.event_outlined,
          label: _dueLabel(task, now),
          tint: health == TaskHealth.overdue
              ? CategoryTint(colors.danger, colors.danger.withValues(alpha: colors.isDark ? 0.18 : 0.10))
              : null,
        ),
      if (task.importance != TaskImportance.none && !closed)
        MetaChip(
          label: importanceLabel(task.importance),
          icon: Icons.priority_high_rounded,
          tint: _importanceTint(colors, task.importance),
        ),
      if (health != TaskHealth.notStarted && health != TaskHealth.overdue)
        MetaChip(label: healthLabel(health), tint: _healthTint(colors, health)),
      if (task.items.isNotEmpty)
        MetaChip(
          icon: Icons.checklist_rounded,
          label: '${task.items.where((i) => i.done).length}/${task.items.length}',
        ),
      if (task.milestone) MetaChip(icon: Icons.flag_outlined, label: '里程碑', tint: CategoryTint.of('calendar', colors)),
      if (task.flagged)
        MetaChip(icon: Icons.bookmark_outline_rounded, label: '旗标', tint: CategoryTint.of('note', colors)),
    ];
    final ringColor = switch (health) {
      TaskHealth.done => colors.success,
      TaskHealth.overdue => colors.danger,
      TaskHealth.atRisk => colors.warning,
      _ => colors.accent,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('taskRow-${task.id}'),
          borderRadius: BorderRadius.circular(Radii.medium),
          onTap: () {
            final item = sync.items[task.id];
            if (item != null) openTask(item);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.s + 2),
            child: Row(
              children: [
                _TaskCheck(
                  key: Key('taskDone-${task.id}'),
                  done: task.isDone,
                  color: _importanceTint(colors, task.importance)?.foreground ?? colors.text3,
                  onChanged: (v) => unawaited(applyTaskStatus(sync, task.id, v ? TaskStatus.done : TaskStatus.todo)),
                ),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        task.title.isEmpty ? '（无标题）' : task.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.style.copyWith(
                          color: closed ? colors.text3 : colors.text,
                          decoration: closed ? TextDecoration.lineThrough : null,
                          decorationColor: colors.text3,
                        ),
                      ),
                      if (chips.isNotEmpty) ...[
                        const SizedBox(height: Space.xs + 1),
                        Wrap(spacing: Space.xs, runSpacing: Space.xs, children: chips),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: Space.m),
                if (progress > 0 && !task.isDone) ...[
                  Text('${(progress * 100).round()}%', style: AppText.caption.style.copyWith(color: colors.text2)),
                  const SizedBox(width: Space.s),
                ],
                ProgressRing(value: progress, size: 22, color: ringColor),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _dueLabel(TaskRecord task, DateTime now) {
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
    final days = DateUtils.dateOnly(due).difference(DateUtils.dateOnly(now)).inDays;
    final day = switch (days) {
      0 => '今天',
      1 => '明天',
      -1 => '昨天',
      _ => due.year == now.year ? '${due.month}月${due.day}日' : '${due.year}/${due.month}/${due.day}',
    };
    if (task.allDay) return day;
    String two(int n) => n.toString().padLeft(2, '0');
    return '$day ${two(due.hour)}:${two(due.minute)}';
  }

  static CategoryTint? _importanceTint(AppColors colors, TaskImportance p) {
    Color? c = switch (p) {
      TaskImportance.urgent => colors.danger,
      TaskImportance.high => colors.warning,
      TaskImportance.medium => colors.accent,
      _ => null,
    };
    if (c == null) return null;
    return CategoryTint(c, c.withValues(alpha: colors.isDark ? 0.18 : 0.10));
  }

  static CategoryTint _healthTint(AppColors colors, TaskHealth h) {
    final c = switch (h) {
      TaskHealth.done => colors.success,
      TaskHealth.atRisk => colors.warning,
      TaskHealth.overdue => colors.danger,
      TaskHealth.onTrack || TaskHealth.inProgress => colors.accent,
      _ => colors.text2,
    };
    return CategoryTint(c, c.withValues(alpha: colors.isDark ? 0.18 : 0.10));
  }

  String _shortDate(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${t.month}/${t.day}';
  }

  static const _ganttRows = 12;

  Widget _gantt(AppColors colors, List<TaskRecord> rows) {
    final bars = ganttBars(rows);
    if (bars.isEmpty) {
      return Text('这些任务还没有开始或截止日期，甘特图是空的。', style: AppText.caption.style.copyWith(color: colors.text3));
    }
    final start = ganttWindowStart(bars);
    final end = ganttWindowEnd(bars);
    final shown = bars.take(_ganttRows).toList();
    final label = AppText.caption.style.copyWith(color: colors.text3);
    return Column(
      key: const Key('taskGantt'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(width: 96),
            Expanded(
              child: Row(
                children: [
                  Text(_shortDate(start.millisecondsSinceEpoch), key: const Key('taskGanttFrom'), style: label),
                  const Spacer(),
                  Text(_shortDate(end.millisecondsSinceEpoch), key: const Key('taskGanttTo'), style: label),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.xs),
        for (final bar in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    bar.title.isEmpty ? '（无标题）' : bar.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.style.copyWith(color: colors.text),
                  ),
                ),
                Expanded(
                  child: Semantics(
                    label:
                        '${bar.title} ${_shortDate(bar.start.millisecondsSinceEpoch)} 至 ${_shortDate(bar.end.millisecondsSinceEpoch)}${bar.done ? '，已完成' : ''}',
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final left = bar.spanStart(start, end) * constraints.maxWidth;
                        final right = bar.spanEndInclusive(start, end) * constraints.maxWidth;
                        final width = (right - left).clamp(4.0, constraints.maxWidth - left);
                        return SizedBox(
                          height: 8,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(color: colors.fill, borderRadius: BorderRadius.circular(4)),
                                ),
                              ),
                              Positioned(
                                left: left,
                                width: width,
                                top: 0,
                                bottom: 0,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: bar.done ? colors.text3 : colors.accent,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (bars.length > shown.length)
          Text('还有 ${bars.length - shown.length} 项未画出，可用左侧清单缩小范围。', key: const Key('taskGanttMore'), style: label),
      ],
    );
  }

  /// One point per day in this device's prefs. The chart is honest about
  /// that: it starts on the first day this device opened the board.
  List<BurndownPoint> _burndownHistory(SyncController? sync, int open, int minutes) {
    final userId = sync?.session?.userId;
    final today = DateTime.now();
    if (sync == null || userId == null) {
      return recordBurndown(const [], day: today, openCount: open, remainingMinutes: minutes);
    }
    final key = 'syncnotes9.burndown.$userId';
    List<BurndownPoint> stored = const [];
    final raw = sync.prefs.getString(key);
    if (raw != null) {
      try {
        stored = decodeBurndown(jsonDecode(raw));
      } catch (_) {}
    }
    final next = recordBurndown(stored, day: today, openCount: open, remainingMinutes: minutes);
    final last = stored.isEmpty ? null : stored.last;
    if (last == null ||
        last.openCount != open ||
        last.remainingMinutes != minutes ||
        !DateUtils.isSameDay(last.day, today)) {
      unawaited(sync.prefs.setString(key, jsonEncode(encodeBurndown(next))));
    }
    return next;
  }

  Widget _burndown(AppColors colors, SyncController? sync, Map<String, TaskRecord> byId) {
    final open = byId.values.where((task) => task.isOpen).length;
    final minutes = byId.values.where((task) => task.isOpen).fold<int>(0, (sum, task) => sum + workMinutes(task));
    final history = _burndownHistory(sync, open, minutes);
    final recent = history.length > 30 ? history.sublist(history.length - 30) : history;
    final point = history.last;
    return Column(
      key: const Key('taskBurndown'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '未完成 ${point.openCount} 项 · 未完成任务已记工时 ${point.remainingMinutes ~/ 60} 小时 ${point.remainingMinutes % 60} 分',
          style: AppText.caption.style.copyWith(color: colors.text2),
        ),
        const SizedBox(height: Space.s),
        if (recent.length < 2)
          Text(
            '燃尽曲线按天记录在这台设备上，明天起就能看到变化。',
            key: const Key('taskBurndownEmpty'),
            style: AppText.caption.style.copyWith(color: colors.text3),
          )
        else
          Semantics(
            label: '最近 ${recent.length} 天未完成任务数，从 ${recent.first.openCount} 到 ${recent.last.openCount}',
            child: SizedBox(
              key: const Key('taskBurndownChart'),
              height: 72,
              child: CustomPaint(
                painter: _BurndownPainter(points: recent, line: colors.accent, grid: colors.fill),
              ),
            ),
          ),
      ],
    );
  }
}

class _BurndownPainter extends CustomPainter {
  _BurndownPainter({required this.points, required this.line, required this.grid});

  final List<BurndownPoint> points;
  final Color line;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final top = points.map((p) => p.openCount).fold<int>(1, (a, b) => a > b ? a : b);
    final first = DateUtils.dateOnly(points.first.day);
    final span = DateUtils.dateOnly(points.last.day).difference(first).inHours / 24;
    final days = span <= 0 ? 1.0 : span;
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), Paint()..color = grid);
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final x = (DateUtils.dateOnly(p.day).difference(first).inHours / 24) / days * size.width;
      final y = size.height - (p.openCount / top) * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BurndownPainter old) => old.points != points || old.line != line || old.grid != grid;
}

/// Smart-list entry: icon, label, count; selected gets the accent pill.
class _RailItem extends StatelessWidget {
  const _RailItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.danger = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final int? count;
  final bool selected;
  final bool danger;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final fg = selected ? colors.onAccentContainer : colors.text;
    final iconColor = selected ? colors.accent : (danger && (count ?? 0) > 0 ? colors.danger : colors.text2);
    final showCount = count != null && count! > 0;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? colors.accentContainer : (compact ? colors.fill : Colors.transparent),
        borderRadius: BorderRadius.circular(compact ? Radii.pill : Radii.small),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(compact ? Radii.pill : Radii.small),
          child: Container(
            height: compact ? 32 : Sizes.navItem,
            padding: EdgeInsets.symmetric(horizontal: compact ? Space.m : Space.s + 2),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Icon(icon, size: 18, color: iconColor),
                const SizedBox(width: Space.s + 2),
                if (compact)
                  Text(label, style: (selected ? AppText.bodyStrong : AppText.body).style.copyWith(color: fg))
                else
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (selected ? AppText.bodyStrong : AppText.body).style.copyWith(color: fg),
                    ),
                  ),
                if (showCount) ...[
                  const SizedBox(width: Space.xs + 2),
                  Text(
                    '$count',
                    style: AppText.caption.style.copyWith(
                      color: danger ? colors.danger : (selected ? colors.accent : colors.text3),
                      fontWeight: danger ? FontWeight.w600 : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Round completion check, ringed in the importance color like Things/TickTick.
class _TaskCheck extends StatelessWidget {
  const _TaskCheck({super.key, required this.done, required this.color, required this.onChanged});

  final bool done;
  final Color color;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Semantics(
      checked: done,
      label: done ? '标为未完成' : '标为完成',
      child: InkResponse(
        onTap: () => onChanged(!done),
        radius: 18,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Center(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 150),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? colors.success : color.withValues(alpha: 0.08),
                border: Border.all(color: done ? colors.success : color, width: 1.6),
              ),
              child: done
                  ? Icon(Icons.check_rounded, size: 14, color: colors.isDark ? Colors.black : Colors.white)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
