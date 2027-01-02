import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../calendar/dates.dart';
import '../../l10n/strings.dart';
import '../../sync/controller.dart';
import '../../sync/models.dart';
import '../../tasks/actions.dart';
import '../../tasks/lists.dart';
import '../../tasks/model.dart';
import '../../tasks/progress.dart';
import '../../widgets/ui.dart';
import '../m3_components.dart';
import '../m3_theme.dart';

/// Material 3 Expressive Tasks Workspace (Google Tasks + Smart Lists + Subtasks).
class M3TasksPage extends StatefulWidget {
  const M3TasksPage({
    super.key,
    this.initialList,
    required this.onOpenTask,
  });

  final SmartList? initialList;
  final void Function(Item item) onOpenTask;

  @override
  State<M3TasksPage> createState() => M3TasksPageState();
}

class M3TasksPageState extends State<M3TasksPage> {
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

  static const _lists = <SmartList>[
    SmartList.overview,
    SmartList.today,
    SmartList.upcoming,
    SmartList.overdue,
    SmartList.inProgress,
    SmartList.atRisk,
    SmartList.incomplete,
    SmartList.milestone,
    SmartList.done,
  ];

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

  IconData _smartListIcon(SmartList l) => switch (l) {
    SmartList.overview => Icons.dashboard_outlined,
    SmartList.today => Icons.today_rounded,
    SmartList.upcoming => Icons.upcoming_outlined,
    SmartList.overdue => Icons.warning_amber_rounded,
    SmartList.inProgress => Icons.timelapse_rounded,
    SmartList.atRisk => Icons.bolt_rounded,
    SmartList.incomplete => Icons.checklist_rounded,
    SmartList.milestone => Icons.flag_outlined,
    SmartList.done => Icons.task_alt_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = M3Tokens.isCompact(context);
    final now = DateTime.now();
    final byId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final counts = overviewCounts(byId, now: now);
    final rows = selectTasks(byId: byId, list: _list, sort: _sort, query: _query, tag: _tag, now: now);
    final tags = allTaskTags(byId.values);
    final openCount = byId.values.where((t) => t.isOpen).length;

    final mainHeader = Row(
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
                  color: counts.overdue > 0 ? scheme.error : scheme.onSurfaceVariant,
                  fontFeatures: M3Tokens.tabular,
                ),
              ),
            ],
          ),
        ),
        PopupMenuButton<TaskSort>(
          tooltip: context.t('排序方式', 'Sort by'),
          initialValue: _sort,
          onSelected: (v) => setState(() => _sort = v),
          itemBuilder: (ctx) => [
            for (final s in TaskSort.values)
              PopupMenuItem(
                value: s,
                child: Text(ctx.isEn ? 'By ${taskSortLabel(s)}' : '按${taskSortLabel(s)}'),
              ),
          ],
          child: ExcludeFocus(
            child: IgnorePointer(
              child: IconButton.filledTonal(
                onPressed: () {},
                icon: const Icon(Icons.sort_rounded, size: 19),
              ),
            ),
          ),
        ),
        if (sync != null) ...[
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const Key('m3TasksAddBtn'),
            onPressed: () => unawaited(_quickCreate(sync)),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: OpticalText(context.t('新建任务', 'New task')),
          ),
        ],
      ],
    );

    final searchBox = M3ESearchBar(
      controller: _search,
      hintText: context.t('搜索任务标题或标签…', 'Search tasks…'),
      onChanged: (v) => setState(() => _query = v),
    );

    final overviewCard = (_list == SmartList.overview && sync != null)
        ? M3ExpressiveCard(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: counts.overallProgress,
                        strokeWidth: 4.5,
                      ),
                      Text(
                        '${(counts.overallProgress * 100).round()}%',
                        style: tt.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: M3Tokens.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Row(
                    children: [
                      _TaskStat(
                        label: context.t('逾期', 'Overdue'),
                        value: counts.overdue,
                        color: counts.overdue > 0 ? scheme.error : null,
                        onTap: () => setState(() => _list = SmartList.overdue),
                      ),
                      _TaskStat(
                        label: context.t('今天', 'Today'),
                        value: counts.today,
                        onTap: () => setState(() => _list = SmartList.today),
                      ),
                      _TaskStat(
                        label: context.t('进行中', 'Active'),
                        value: counts.inProgress,
                        onTap: () => setState(() => _list = SmartList.inProgress),
                      ),
                      _TaskStat(
                        label: context.t('本周完成', 'Done'),
                        value: counts.completedThisWeek,
                        color: scheme.primary,
                        onTap: () => setState(() => _list = SmartList.done),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        : null;

    final listBody = rows.isEmpty
        ? M3EmptyState(
            icon: Icons.task_alt_rounded,
            title: context.t('当前列表没有任务', 'No tasks in this list'),
            message: context.t('点击右上角「新建任务」添加一项，或切换其他智能列表查看。', 'Tap New task to add one, or try another filter.'),
            action: sync == null
                ? null
                : FilledButton.tonalIcon(
                    onPressed: () => unawaited(_quickCreate(sync)),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: OpticalText(context.t('新建任务', 'New task')),
                  ),
          )
        : M3GroupedList(
            children: [
              for (final task in rows) _buildTaskTile(context, sync!, byId, task, now),
            ],
          );

    return LayoutBuilder(
      key: const Key('m3PageTasks'),
      builder: (ctx, box) {
        final twoPane = box.maxWidth >= 820;
        if (twoPane) {
          // Pure M3E Supporting Pane Canonical Layout:
          // Rounded 24dp tonal Smart Lists card + 16px open gap (ZERO 1px VerticalDivider!)
          final listCounts = {
            for (final l in _lists) l: selectTasks(byId: byId, list: l, now: now).length,
          };
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 228,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Material(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(M3Tokens.rCard),
                      clipBehavior: Clip.antiAlias,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(10, 16, 10, 16),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                            child: Text(
                              context.t('智能列表', 'Smart lists'),
                              style: tt.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (final l in _lists)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1.5),
                              child: AnimatedContainer(
                                duration: M3EMotion.duration(context, M3EMotion.spatialDuration),
                                curve: M3EMotion.spatial,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: _list == l ? scheme.secondaryContainer : Colors.transparent,
                                  borderRadius: BorderRadius.circular(M3Tokens.rPill),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: InkWell(
                                    key: Key('m3TaskList-${l.name}'),
                                    borderRadius: BorderRadius.circular(M3Tokens.rPill),
                                    onTap: () => setState(() => _list = l),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12),
                                      child: Row(
                                        children: [
                                          Icon(
                                            _smartListIcon(l),
                                            size: 18,
                                            color: l == SmartList.overdue && (listCounts[l] ?? 0) > 0
                                                ? scheme.error
                                                : (_list == l ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: OpticalText(
                                              smartListLabel(l),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: (tt.labelLarge ?? const TextStyle(fontSize: 13.5)).copyWith(
                                                fontSize: 13.5,
                                                fontWeight: _list == l ? FontWeight.w600 : FontWeight.w500,
                                                color: _list == l ? scheme.onSecondaryContainer : scheme.onSurface,
                                              ),
                                            ),
                                          ),
                                          if ((listCounts[l] ?? 0) > 0)
                                            Text(
                                              '${listCounts[l]}',
                                              style: tt.labelSmall?.copyWith(
                                                color: l == SmartList.overdue
                                                    ? scheme.error
                                                    : (_list == l
                                                        ? scheme.onSecondaryContainer
                                                        : scheme.onSurfaceVariant),
                                                fontFeatures: M3Tokens.tabular,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (tags.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
                              child: Text(
                                context.t('标签', 'Tags'),
                                style: tt.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            for (final (t, c) in tags)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 1.5),
                                child: Material(
                                  color: _tag?.toLowerCase() == t.toLowerCase()
                                      ? scheme.secondaryContainer
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(M3Tokens.rPill),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => setState(() {
                                      _tag = _tag?.toLowerCase() == t.toLowerCase() ? null : t;
                                    }),
                                    child: SizedBox(
                                      height: 36,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 12),
                                        child: Row(
                                          children: [
                                            Icon(Icons.tag_rounded, size: 15, color: scheme.onSurfaceVariant),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                t,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: tt.bodySmall?.copyWith(
                                                  fontWeight: _tag?.toLowerCase() == t.toLowerCase()
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              '$c',
                                              style: tt.labelSmall?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                                fontFeatures: M3Tokens.tabular,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 32),
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 920),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              mainHeader,
                              const SizedBox(height: 14),
                              searchBox,
                              if (overviewCard != null) ...[
                                const SizedBox(height: 16),
                                overviewCard,
                              ],
                              const SizedBox(height: 16),
                              listBody,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // Compact Mobile / Narrow Tablet Layout
        return ListView(
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 24,
            compact ? 12 : 18,
            compact ? 16 : 24,
            M3Tokens.pageBottomPadding(context),
          ),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    mainHeader,
                    const SizedBox(height: 14),
                    M3EFilterGroup<SmartList>(
                      selected: _list,
                      onSelected: (l) => setState(() => _list = l),
                      options: [
                        for (final l in _lists)
                          M3EButtonOption(
                            key: Key('m3TaskList-${l.name}'),
                            value: l,
                            label: smartListLabel(l),
                          ),
                      ],
                    ),
                    if (tags.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final (t, c) in tags) ...[
                              FilterChip(
                                selected: _tag?.toLowerCase() == t.toLowerCase(),
                                label: OpticalText('#$t · $c'),
                                onSelected: (_) => setState(() {
                                  _tag = _tag?.toLowerCase() == t.toLowerCase() ? null : t;
                                }),
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    searchBox,
                    if (overviewCard != null) ...[
                      const SizedBox(height: 16),
                      overviewCard,
                    ],
                    const SizedBox(height: 16),
                    listBody,
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTaskTile(
    BuildContext context,
    SyncController sync,
    Map<String, TaskRecord> byId,
    TaskRecord task,
    DateTime now,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final health = taskHealth(task.id, byId);
    final overdue = health == TaskHealth.overdue && !task.isDone;
    final meta = <String>[
      if (task.dueAt != null) _dueLabel(task, now),
      if (task.importance != TaskImportance.none && !task.isDone) importanceLabel(task.importance),
      if (task.items.isNotEmpty)
        '${task.items.where((i) => i.done).length}/${task.items.length}',
      if (task.milestone) context.t('里程碑', 'Milestone'),
      for (final t in taskTags(task).take(2)) '#$t',
    ];

    return ListTile(
      key: Key('m3TaskRow-${task.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: IconButton(
        key: Key('m3TaskCheck-${task.id}'),
        onPressed: () => unawaited(_toggle(sync, task)),
        icon: Icon(
          task.isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
          color: task.isDone
              ? scheme.primary
              : (overdue ? scheme.error : scheme.onSurfaceVariant),
        ),
      ),
      title: Text(
        task.title.isEmpty ? context.t('（无标题）', '(Untitled)') : task.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: tt.titleSmall?.copyWith(
          decoration: task.isDone ? TextDecoration.lineThrough : null,
          color: task.isDone ? scheme.onSurfaceVariant : scheme.onSurface,
        ),
      ),
      subtitle: meta.isEmpty
          ? null
          : Text(
              meta.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.bodySmall?.copyWith(
                color: overdue ? scheme.error : scheme.onSurfaceVariant,
                fontFeatures: M3Tokens.tabular,
              ),
            ),
      trailing: Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
      onTap: () {
        final item = sync.items[task.id];
        if (item != null) widget.onOpenTask(item);
      },
    );
  }
}

class _TaskStat extends StatelessWidget {
  const _TaskStat({required this.label, required this.value, this.color, required this.onTap});
  final String label;
  final int value;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$value',
                style: tt.titleLarge?.copyWith(
                  color: value == 0 ? scheme.onSurfaceVariant : (color ?? scheme.onSurface),
                  fontFeatures: M3Tokens.tabular,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class M3QuickTaskResult {
  const M3QuickTaskResult({
    required this.title,
    this.dueAt,
    this.importance = TaskImportance.none,
    this.openDetail = false,
  });

  final String title;
  final int? dueAt;
  final TaskImportance importance;
  final bool openDetail;
}

Future<M3QuickTaskResult?> showM3QuickTaskSheet(BuildContext context) {
  return showM3AdaptiveSheet<M3QuickTaskResult>(
    context: context,
    maxDialogWidth: 500,
    builder: (ctx) => const _M3QuickTaskSheet(),
  );
}

class _M3QuickTaskSheet extends StatefulWidget {
  const _M3QuickTaskSheet();
  @override
  State<_M3QuickTaskSheet> createState() => _M3QuickTaskSheetState();
}

class _M3QuickTaskSheetState extends State<_M3QuickTaskSheet> {
  final _title = TextEditingController();
  DateTime? _due;
  TaskImportance _imp = TaskImportance.none;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _done({bool openDetail = false}) {
    final t = _title.text.trim();
    if (t.isEmpty) return;
    Navigator.pop(
      context,
      M3QuickTaskResult(
        title: t,
        dueAt: _due?.millisecondsSinceEpoch,
        importance: _imp,
        openDetail: openDetail,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    final tomorrow = addDays(today, 1);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.t('新建任务', 'New task'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 14),
          TextField(
            key: const Key('m3QuickTaskTitle'),
            controller: _title,
            autofocus: true,
            decoration: InputDecoration(hintText: context.t('需要完成什么？', 'What needs to be done?')),
            onSubmitted: (_) => _done(),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: OpticalText(context.t('今天', 'Today')),
                selected: _due != null && sameDay(_due!, today),
                onSelected: (v) => setState(() => _due = v ? today : null),
              ),
              ChoiceChip(
                label: OpticalText(context.t('明天', 'Tomorrow')),
                selected: _due != null && sameDay(_due!, tomorrow),
                onSelected: (v) => setState(() => _due = v ? tomorrow : null),
              ),
              ActionChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 15),
                label: OpticalText(_due == null ? context.t('选择日期', 'Pick date') : formatIsoDate(_due!)),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _due ?? today,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null && mounted) setState(() => _due = dateOnly(picked));
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in [TaskImportance.none, TaskImportance.low, TaskImportance.medium, TaskImportance.high, TaskImportance.urgent])
                ChoiceChip(
                  label: OpticalText(p == TaskImportance.none ? context.t('无优先级', 'Normal') : importanceLabel(p)),
                  selected: _imp == p,
                  onSelected: (_) => setState(() => _imp = p),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              TextButton(
                onPressed: () => _done(openDetail: true),
                child: OpticalText(context.t('创建并编辑详情', 'Create & edit')),
              ),
              const Spacer(),
              FilledButton(
                key: const Key('m3QuickTaskSubmit'),
                onPressed: () => _done(),
                child: OpticalText(context.t('添加任务', 'Add task')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Brand-new Material 3 Expressive Task Detail & Subtask Editor.
class M3TaskEditorPage extends StatefulWidget {
  const M3TaskEditorPage({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;

  @override
  State<M3TaskEditorPage> createState() => M3TaskEditorPageState();
}

class M3TaskEditorPageState extends State<M3TaskEditorPage> {
  late TaskRecord _task = TaskRecord.fromItem(widget.item);
  late final TextEditingController _title = TextEditingController(text: _task.title);
  late final TextEditingController _notes = TextEditingController(text: _task.notes);
  final _subCtl = TextEditingController();
  Timer? _debounce;
  bool _dirty = false;
  bool _closing = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _title.dispose();
    _notes.dispose();
    _subCtl.dispose();
    super.dispose();
  }

  Future<void> flush() async {
    _debounce?.cancel();
    if (!_dirty) return;
    _dirty = false;
    _task.title = _title.text.trim();
    _task.notes = _notes.text.trim();
    await widget.sync.enqueueUpdate(widget.item.id, payload: _task.toPayload());
  }

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    _debounce?.cancel();
    await flush();
    if (mounted) widget.onClose();
  }

  void _mark() {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted && !_closing) unawaited(flush());
    });
  }

  Future<void> _toggleComplete() async {
    await flush();
    final nextStatus = _task.isDone ? TaskStatus.todo : TaskStatus.done;
    await applyTaskStatus(widget.sync, widget.item.id, nextStatus);
    final fresh = widget.sync.items[widget.item.id];
    if (mounted && fresh != null) {
      setState(() => _task = TaskRecord.fromItem(fresh));
    }
  }

  void _addSubtask() {
    final text = _subCtl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _task.items.add(
        ProgressItem(
          id: 'c_${DateTime.now().microsecondsSinceEpoch}',
          title: text,
          done: false,
        ),
      );
      _subCtl.clear();
      _mark();
    });
  }

  Future<void> _deleteTask() async {
    if (_closing) return;
    final ok = await showM3ConfirmDialog(
      context: context,
      icon: Icons.delete_outline_rounded,
      destructive: true,
      title: context.t('移入回收站', 'Move to Trash'),
      message: context.t('确定要将此任务移入回收站吗？', 'Move this task to Trash?'),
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
    final dueDate = _task.dueAt == null ? null : DateTime.fromMillisecondsSinceEpoch(_task.dueAt!);

    return Scaffold(
      key: const Key('m3TaskEditor'),
      appBar: AppBar(
        leading: IconButton(
          key: const Key('m3TaskEditorBack'),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => unawaited(close()),
        ),
        title: Text(context.t('任务详情', 'Task Details')),
        actions: [
          FilledButton.tonalIcon(
            onPressed: () => unawaited(_toggleComplete()),
            icon: Icon(_task.isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 18),
            label: OpticalText(_task.isDone ? context.t('已完成', 'Done') : context.t('标为完成', 'Complete')),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: context.t('移入回收站', 'Move to Trash'),
            icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
            onPressed: () => unawaited(_deleteTask()),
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
                  M3ExpressiveCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _title,
                          onChanged: (_) => _mark(),
                          style: tt.headlineSmall,
                          decoration: InputDecoration(
                            hintText: context.t('任务标题', 'Task title'),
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
                            hintText: context.t('添加备注说明…', 'Add notes…'),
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
                    title: context.t('计划与属性', 'Schedule & Priority'),
                    children: [
                      ListTile(
                        leading: const Icon(Icons.calendar_today_outlined),
                        title: Text(context.t('截止日期', 'Due date')),
                        subtitle: Text(dueDate == null ? context.t('未设置', 'None') : formatIsoDate(dueDate)),
                        trailing: dueDate == null
                            ? const Icon(Icons.chevron_right_rounded)
                            : IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () => setState(() {
                                  _task.dueAt = null;
                                  _mark();
                                }),
                              ),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: dueDate ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null && mounted) {
                            setState(() {
                              final nextDue = (!_task.allDay && dueDate != null)
                                  ? DateTime(picked.year, picked.month, picked.day, dueDate.hour, dueDate.minute)
                                  : dateOnly(picked);
                              _task.dueAt = nextDue.millisecondsSinceEpoch;
                              if (dueDate == null) _task.allDay = true;
                              _mark();
                            });
                          }
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.t('优先级', 'Priority'), style: tt.titleSmall),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final p in TaskImportance.values)
                                  ChoiceChip(
                                    label: OpticalText(p == TaskImportance.none ? context.t('默认', 'Normal') : importanceLabel(p)),
                                    selected: _task.importance == p,
                                    onSelected: (_) => setState(() {
                                      _task.importance = p;
                                      _mark();
                                    }),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.flag_outlined),
                        title: Text(context.t('设为里程碑', 'Mark as milestone')),
                        value: _task.milestone,
                        onChanged: (v) => setState(() {
                          _task.milestone = v;
                          _mark();
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  M3GroupedList(
                    title: context.t('子任务清单 · ${_task.items.length}', 'Subtasks · ${_task.items.length}'),
                    children: [
                      for (var i = 0; i < _task.items.length; i++)
                        ListTile(
                          leading: Checkbox(
                            value: _task.items[i].done,
                            onChanged: (v) => setState(() {
                              _task.items[i] = _task.items[i].copy()..done = v == true;
                              _mark();
                            }),
                          ),
                          title: Text(
                            _task.items[i].title,
                            style: TextStyle(
                              decoration: _task.items[i].done ? TextDecoration.lineThrough : null,
                              color: _task.items[i].done ? scheme.onSurfaceVariant : scheme.onSurface,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => setState(() {
                              _task.items.removeAt(i);
                              _mark();
                            }),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _subCtl,
                                onSubmitted: (_) => _addSubtask(),
                                decoration: InputDecoration(
                                  hintText: context.t('添加子任务步骤…', 'Add a subtask…'),
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                ),
                              ),
                            ),
                            IconButton.filledTonal(
                              onPressed: _addSubtask,
                              icon: const Icon(Icons.add_rounded, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
