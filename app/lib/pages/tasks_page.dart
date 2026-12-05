import 'dart:async';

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
import '../pages/inbox_actions.dart';
import 'task_editor.dart';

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
    final name = await promptText(
      context: context,
      title: '新建任务',
      label: '标题',
      fieldKey: const Key('taskTitleField'),
      submitKey: const Key('taskCreateSubmit'),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final item = await sync.createTask(title: name);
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final rail = constraints.maxWidth >= 640;
        final main = _taskMain(colors, sync, byId, counts, rows);
        if (!rail) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: Sizes.bar,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.s),
                  children: [
                    for (final list in SmartList.values) _listMark(list),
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
              width: 156,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: colors.separator)),
                  color: colors.fill.withValues(alpha: 0.45),
                ),
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: Space.s, horizontal: Space.xs),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.s, Space.xs, Space.s, Space.s),
                      child: Text('列表', style: AppText.caption.style.copyWith(color: colors.text3)),
                    ),
                    for (final list in SmartList.values) _listMark(list, expand: true),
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

  Widget _listMark(SmartList list, {bool expand = false}) {
    return SelectMark(
      key: Key('taskList-${list.name}'),
      label: smartListLabel(list),
      selected: _list == list,
      expand: expand,
      onTap: () => setState(() => _list = list),
    );
  }

  Widget _taskMain(
    AppColors colors,
    SyncController? sync,
    Map<String, TaskRecord> byId,
    OverviewCounts counts,
    List<TaskRecord> rows,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xs),
          child: Row(
            children: [
              if (sync == null)
                Expanded(
                  child: Text(
                    '登录后可在这里管理任务：智能列表、加权进度、子任务与健康状态。',
                    style: AppText.caption.style.copyWith(color: colors.text2),
                  ),
                )
              else
                Expanded(
                  child: TextField(
                    key: const Key('taskSearch'),
                    controller: _search,
                    focusNode: _searchFocus,
                    decoration: InputDecoration(
                      hintText: '搜索任务',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              if (sync != null) ...[
                const SizedBox(width: Space.s),
                FilledButton.icon(
                  key: const Key('taskCreate'),
                  onPressed: () => unawaited(_create(sync)),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('新建'),
                ),
              ],
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            child: DropdownButton<TaskSort>(
              key: const Key('taskSort'),
              value: _sort,
              underline: const SizedBox.shrink(),
              items: [
                for (final s in TaskSort.values)
                  DropdownMenuItem(value: s, child: Text('排序：${taskSortLabel(s)}')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _sort = v);
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s),
          child: Wrap(
            spacing: Space.s,
            children: [
              for (final board in const [('list', '列表'), ('gantt', '甘特'), ('burndown', '燃尽')])
                ChoiceChip(
                  key: Key('taskBoard-${board.$1}'),
                  label: Text(board.$2),
                  selected: _board == board.$1,
                  onSelected: (_) => setState(() => _board = board.$1),
                ),
            ],
          ),
        ),
        if (_board == 'gantt')
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
            child: _gantt(colors, rows),
          ),
        if (_board == 'burndown')
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
            child: _burndown(colors, byId),
          ),
        if (_list == SmartList.overview && sync != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.s),
            child: _overview(colors, counts),
          ),
        ],
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Text(
                      sync == null
                          ? '登录后即可建立任务。'
                          : '还没有符合条件的任务。点「新建」添加一项，或把页面里的待办块加入任务仪表盘。',
                      key: const Key('taskEmpty'),
                      textAlign: TextAlign.center,
                      style: AppText.body.style.copyWith(color: colors.text3),
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: colors.separator),
                  itemBuilder: (context, i) {
                    final task = rows[i];
                    return _row(colors, sync!, byId, task);
                  },
                ),
        ),
      ],
    );
  }

  Widget _overview(AppColors colors, OverviewCounts c) {
    Widget card(String key, String label, int count, SmartList list) {
      return Padding(
        padding: const EdgeInsets.only(right: Space.s),
        child: Material(
          color: colors.fill,
          borderRadius: BorderRadius.circular(Radii.small),
          child: InkWell(
            key: Key(key),
            borderRadius: BorderRadius.circular(Radii.small),
            onTap: () => setState(() => _list = list),
            child: SizedBox(
              width: 88,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('$count', style: AppText.title.style.copyWith(color: colors.text)),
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
          ),
        ),
      );
    }

    return SizedBox(
      key: const Key('taskOverview'),
      height: 76,
      child: Row(
        children: [
          ProgressRing(value: c.overallProgress, size: 40, showPercent: true),
          const SizedBox(width: Space.s),
          Expanded(
            child: Text(
              c.totalActive == 0
                  ? '还没有任务'
                  : '${(c.overallProgress * 100).round()}% · ${c.doneCount}/${c.totalActive}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.style.copyWith(color: colors.text2),
            ),
          ),
          const SizedBox(width: Space.s),
          Expanded(
            flex: 3,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                card('taskCard-overdue', '逾期', c.overdue, SmartList.overdue),
                card('taskCard-today', '今天', c.today, SmartList.today),
                card('taskCard-inProgress', '进行中', c.inProgress, SmartList.inProgress),
                card('taskCard-atRisk', '有风险', c.atRisk, SmartList.atRisk),
                card('taskCard-weekDone', '本周已完成', c.completedThisWeek, SmartList.done),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(AppColors colors, SyncController sync, Map<String, TaskRecord> byId, TaskRecord task) {
    final progress = taskProgress(task.id, byId);
    final health = taskHealth(task.id, byId);
    final bits = <String>[
      importanceLabel(task.importance),
      if (task.dueAt != null) _shortDate(task.dueAt!),
      '${(progress * 100).round()}%',
      healthLabel(health),
      if (task.milestone) '里程碑',
      if (task.flagged) '旗标',
    ];
    return ListTile(
      key: Key('taskRow-${task.id}'),
      leading: SizedBox(
        width: 48,
        child: Row(
          children: [
            Checkbox(
              key: Key('taskDone-${task.id}'),
              value: task.isDone,
              visualDensity: VisualDensity.compact,
              onChanged: (v) => unawaited(applyTaskStatus(
                sync,
                task.id,
                v == true ? TaskStatus.done : TaskStatus.todo,
              )),
            ),
          ],
        ),
      ),
      title: Text(
        task.title.isEmpty ? '（无标题）' : task.title,
        style: AppText.body.style.copyWith(
          color: colors.text,
          decoration: task.isDone || task.isCancelled ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: Text(bits.join(' · '), style: AppText.caption.style.copyWith(color: colors.text3)),
      trailing: ProgressRing(value: progress, size: 22),
      onTap: () {
        final item = sync.items[task.id];
        if (item != null) openTask(item);
      },
    );
  }

  String _shortDate(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${t.month}/${t.day}';
  }

  Widget _gantt(AppColors colors, List<TaskRecord> rows) {
    final bars = ganttBars(rows);
    if (bars.isEmpty) {
      return Text('这些任务还没有开始或截止日期，甘特图是空的。', style: AppText.caption.style.copyWith(color: colors.text3));
    }
    final start = ganttWindowStart(bars);
    final end = ganttWindowEnd(bars);
    return Column(
      key: const Key('taskGantt'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final bar in bars.take(8))
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Row(
              children: [
                SizedBox(width: 96, child: Text(bar.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption.style.copyWith(color: colors.text))),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final left = bar.spanStart(start, end) * constraints.maxWidth;
                      final right = bar.spanEnd(start, end) * constraints.maxWidth;
                      final width = (right - left).clamp(4.0, constraints.maxWidth);
                      return Stack(
                        children: [
                          Container(height: 8, color: colors.fill),
                          Positioned(
                            left: left,
                            width: width,
                            child: Container(height: 8, color: bar.done ? colors.text3 : colors.accent),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _burndown(AppColors colors, Map<String, TaskRecord> byId) {
    final open = byId.values.where((task) => task.isOpen).length;
    final minutes = byId.values.where((task) => task.isOpen).fold<int>(0, (sum, task) => sum + workMinutes(task));
    final history = recordBurndown(const [], day: DateTime.now(), openCount: open, remainingMinutes: minutes);
    final point = history.last;
    return Text(
      '未完成 ${point.openCount} 项，已记工时还剩 ${point.remainingMinutes} 分钟。历史点按天保留在本机。',
      key: const Key('taskBurndown'),
      style: AppText.caption.style.copyWith(color: colors.text2),
    );
  }
}
