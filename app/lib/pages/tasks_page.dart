import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
import '../tasks/actions.dart';
import '../tasks/lists.dart';
import '../tasks/model.dart';
import '../tasks/progress.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/progress_ring.dart';
import '../widgets/shell_shortcuts.dart';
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
    final insets = PageInsets.of(context, includeTop: true);
    final sync = AppScope.maybeOf(context);
    final openId = openTaskId;
    final openItem = openId == null ? null : sync?.items[openId];
    return CallbackShortcuts(
      bindings: offWebKeyBindings(LogicalKeyboardKey.keyF, () => _searchFocus.requestFocus()),
      child: Focus(
        child: Padding(
      padding: insets,
      child: Material(
        key: const Key('pageTasks'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.all(Space.l),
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
      ),
        ),
      ),
    );
  }

  Widget _dashboard(BuildContext context, AppColors colors, SyncController? sync) {
    final byId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final now = DateTime.now();
    final counts = overviewCounts(byId, now: now);
    final rows = selectTasks(byId: byId, list: _list, sort: _sort, query: _query, now: now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('任务', style: AppText.headline.style.copyWith(color: colors.text))),
            if (sync != null)
              FilledButton.icon(
                key: const Key('taskCreate'),
                onPressed: () => unawaited(_create(sync)),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('新建'),
              ),
          ],
        ),
        const SizedBox(height: Space.s),
        if (sync == null)
          Text('登录后可在这里管理任务：智能列表、加权进度、子任务与健康状态。', style: AppText.body.style.copyWith(color: colors.text2))
        else
          TextField(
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
        const SizedBox(height: Space.s),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final list in SmartList.values)
                Padding(
                  padding: const EdgeInsets.only(right: Space.s),
                  child: ChoiceChip(
                    key: Key('taskList-${list.name}'),
                    label: Text(smartListLabel(list)),
                    selected: _list == list,
                    onSelected: (_) => setState(() => _list = list),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.s),
        Align(
          alignment: Alignment.centerLeft,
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
        if (_list == SmartList.overview && sync != null) ...[
          const SizedBox(height: Space.s),
          _overview(colors, counts),
        ],
        const SizedBox(height: Space.s),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    sync == null
                        ? '登录后即可建立任务。'
                        : '还没有符合条件的任务。点「新建」添加一项，或把页面里的待办块加入任务仪表盘。',
                    key: const Key('taskEmpty'),
                    textAlign: TextAlign.center,
                    style: AppText.body.style.copyWith(color: colors.text3),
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
      return Expanded(
        child: Material(
          color: colors.fill,
          borderRadius: BorderRadius.circular(Radii.small),
          child: InkWell(
            key: Key(key),
            borderRadius: BorderRadius.circular(Radii.small),
            onTap: () => setState(() => _list = list),
            child: Padding(
              padding: const EdgeInsets.all(Space.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$count', style: AppText.headline.style.copyWith(color: colors.text)),
                  Text(label, style: AppText.caption.style.copyWith(color: colors.text2)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      key: const Key('taskOverview'),
      children: [
        Row(
          children: [
            ProgressRing(value: c.overallProgress, size: 56, showPercent: true),
            const SizedBox(width: Space.m),
            Expanded(
              child: Text(
                c.totalActive == 0
                    ? '还没有任务'
                    : '整体完成 ${(c.overallProgress * 100).round()}% · ${c.doneCount}/${c.totalActive} 项已完成',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.s),
        Row(
          children: [
            card('taskCard-overdue', '逾期', c.overdue, SmartList.overdue),
            const SizedBox(width: Space.s),
            card('taskCard-today', '今天', c.today, SmartList.today),
            const SizedBox(width: Space.s),
            card('taskCard-inProgress', '进行中', c.inProgress, SmartList.inProgress),
          ],
        ),
        const SizedBox(height: Space.s),
        Row(
          children: [
            card('taskCard-atRisk', '有风险', c.atRisk, SmartList.atRisk),
            const SizedBox(width: Space.s),
            card('taskCard-weekDone', '本周已完成', c.completedThisWeek, SmartList.done),
          ],
        ),
      ],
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
}
