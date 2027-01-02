import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../calendar/dates.dart';
import '../../l10n/strings.dart';
import '../../pages/trash_page.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../tasks/actions.dart';
import '../../tasks/lists.dart';
import '../../tasks/model.dart';
import '../../tasks/progress.dart';
import '../../widgets/ui.dart';
import '../studio_primitives.dart';
import '../studio_theme.dart';

/// Things 3 × Linear × TickTick-grade Master-Detail Tasks Workspace:
/// - Inline `+ 添加任务` bar right at the top of the list (zero modal friction!).
/// - Clean horizontal smart-list filter pills + subtle tag filters.
/// - Desktop (>= 860px): Persistent right 340px Live Task Inspector editing title,
///   notes, due date, priority, milestone, subtasks, and tags in place.
/// - Mobile (< 860px): Tapping any task opens the full-screen StudioTaskInspector.
class StudioTasksView extends StatefulWidget {
  const StudioTasksView({
    super.key,
    required this.onOpenTaskMobile,
  });

  final void Function(Item item) onOpenTaskMobile;

  @override
  State<StudioTasksView> createState() => StudioTasksViewState();
}

class StudioTasksViewState extends State<StudioTasksView> {
  SmartList _list = SmartList.incomplete;
  TaskSort _sort = TaskSort.importance;
  String? _tag;
  String _query = '';
  String? _selectedId;
  final _quickCtl = TextEditingController();
  final _searchCtl = TextEditingController();

  void selectTask(Item item) {
    if (!mounted) return;
    setState(() => _selectedId = item.id);
  }

  @override
  void dispose() {
    _quickCtl.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _addQuickTask(SyncController sync) async {
    final title = _quickCtl.text.trim();
    if (title.isEmpty) return;
    _quickCtl.clear();
    final item = await sync.createTask(title: title);
    if (_list == SmartList.today) {
      final t = TaskRecord.fromItem(item)
        ..dueAt = dateOnly(DateTime.now()).millisecondsSinceEpoch
        ..allDay = true;
      await sync.enqueueUpdate(item.id, payload: t.toPayload());
    } else if (_list == SmartList.milestone) {
      final t = TaskRecord.fromItem(item)..milestone = true;
      await sync.enqueueUpdate(item.id, payload: t.toPayload());
    }
    if (mounted) setState(() => _selectedId = item.id);
  }

  Future<void> _toggle(SyncController sync, TaskRecord task) async {
    final wasDone = task.isDone;
    final prev = Map<String, dynamic>.from(sync.items[task.id]?.payload ?? task.toPayload());
    await applyTaskStatus(sync, task.id, wasDone ? TaskStatus.todo : TaskStatus.done);
    if (!mounted) return;
    final m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(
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
          onPressed: () => unawaited(sync.enqueueUpdate(task.id, payload: prev)),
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
    final byId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final rows = selectTasks(byId: byId, list: _list, sort: _sort, query: _query, tag: _tag, now: now);
    final tags = allTaskTags(byId.values);

    const lists = <SmartList>[
      SmartList.incomplete,
      SmartList.today,
      SmartList.upcoming,
      SmartList.overdue,
      SmartList.milestone,
      SmartList.done,
    ];

    return LayoutBuilder(
      builder: (context, box) {
        final isSplit = box.maxWidth >= StudioTokens.splitDetailBreak;
        Item? activeItem;
        if (sync != null && _selectedId != null) {
          final cand = sync.items[_selectedId!];
          if (cand != null && cand.lifecycle == Lifecycle.active && TaskRecord.isTaskItem(cand)) {
            activeItem = cand;
          }
        }
        if (activeItem == null && isSplit && rows.isNotEmpty && sync != null) {
          activeItem = sync.items[rows.first.id];
        }

        final taskListPane = Column(
          key: const Key('studioPageTasks'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact)
              StudioPaneHeader(
                title: smartListLabel(_list),
                subtitle: '${rows.length}',
                trailing: [
                  SizedBox(
                    width: 196,
                    child: StudioSearchInput(
                      controller: _searchCtl,
                      hint: context.t('搜索待办…', 'Filter tasks…'),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  PopupMenuButton<TaskSort>(
                    tooltip: context.t('排序', 'Sort'),
                    initialValue: _sort,
                    onSelected: (v) => setState(() => _sort = v),
                    itemBuilder: (ctx) => [
                      for (final s in TaskSort.values)
                        PopupMenuItem(
                          value: s,
                          child: OpticalText(ctx.isEn ? 'By ${taskSortLabel(s)}' : '按${taskSortLabel(s)}'),
                        ),
                    ],
                    child: IgnorePointer(
                      child: StudioIconButton(icon: CupertinoIcons.arrow_up_arrow_down, onPressed: () {}),
                    ),
                  ),
                ],
              ),
            // Smart-list horizontal strip + optional tag strip
            Container(
              padding: EdgeInsets.fromLTRB(compact ? 14 : 20, 10, compact ? 14 : 20, 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.divider))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final l in lists) ...[
                          () {
                            final active = _list == l;
                            final count = selectTasks(byId: byId, list: l, now: now).length;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Material(
                                color: active ? p.selected : Colors.transparent,
                                borderRadius: BorderRadius.circular(p.controlRadius),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  key: Key('studioTaskList-${l.name}'),
                                  hoverColor: p.hover,
                                  onTap: () => setState(() => _list = l),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        OpticalText(
                                          smartListLabel(l),
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                            color: active
                                                ? p.accent
                                                : (l == SmartList.overdue && count > 0 ? p.danger : p.ink2),
                                            height: 1.2,
                                          ),
                                        ),
                                        if (count > 0) ...[
                                          const SizedBox(width: 5),
                                          OpticalText(
                                            '$count',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: active ? p.accent : p.ink3,
                                              fontFeatures: StudioTokens.tabular,
                                              height: 1.2,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }(),
                        ],
                      ],
                    ),
                  ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (t, c) in tags.take(10))
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(() => _tag = _tag?.toLowerCase() == t.toLowerCase() ? null : t),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: _tag?.toLowerCase() == t.toLowerCase() ? p.accentSoft : p.fill,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: OpticalText(
                                    '#$t · $c',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: _tag?.toLowerCase() == t.toLowerCase() ? p.accent : p.ink2,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // Inline Quick-Add bar (Todoist / TickTick / Things 3 zero-friction creation)
            if (sync != null)
              Padding(
                padding: EdgeInsets.fromLTRB(compact ? 14 : 20, 12, compact ? 14 : 20, 6),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: p.fill.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(p.controlRadius),
                  ),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.plus, size: 15, color: p.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const Key('studioTasksQuickAdd'),
                          controller: _quickCtl,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => unawaited(_addQuickTask(sync)),
                          style: TextStyle(fontSize: 13.5, color: p.ink),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: context.t('添加任务，回车立即创建…', 'Add a task, press Enter…'),
                            hintStyle: TextStyle(fontSize: 13.5, color: p.ink3),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Clean scannable Task List
            Expanded(
              child: rows.isEmpty
                  ? StudioEmpty(
                      icon: CupertinoIcons.checkmark_circle,
                      title: context.t('此列表暂无任务', 'No tasks here'),
                      subtitle: context.t('在上方输入框直接键入任务标题并回车即可创建。', 'Type a title above and hit Enter to add.'),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 10 : 16,
                        4,
                        compact ? 10 : 16,
                        compact ? StudioTokens.mobileTabHeight + MediaQuery.paddingOf(context).bottom + 24 : 28,
                      ),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => Divider(height: 1, indent: 40, color: p.divider),
                      itemBuilder: (_, idx) {
                        final task = rows[idx];
                        final overdue = taskHealth(task.id, byId) == TaskHealth.overdue;
                        final selected = isSplit && activeItem?.id == task.id;
                        final doneSubs = task.items.where((i) => i.done).length;
                        return Material(
                          color: selected ? p.selected : Colors.transparent,
                          borderRadius: BorderRadius.circular(p.controlRadius),
                          child: InkWell(
                            key: Key('studioTaskRow-${task.id}'),
                            borderRadius: BorderRadius.circular(p.controlRadius),
                            hoverColor: p.hover,
                            onTap: () {
                              final it = sync?.items[task.id];
                              if (it == null) return;
                              if (isSplit) {
                                setState(() => _selectedId = task.id);
                              } else {
                                widget.onOpenTaskMobile(it);
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                              child: Row(
                                children: [
                                  StudioCheckbox(
                                    checked: task.isDone,
                                    overdue: overdue,
                                    onTap: sync == null ? null : () => unawaited(_toggle(sync, task)),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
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
                                        if (task.items.isNotEmpty || taskTags(task).isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Row(
                                            children: [
                                              if (task.items.isNotEmpty) ...[
                                                Text(
                                                  '$doneSubs/${task.items.length}',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: p.ink3,
                                                    fontFeatures: StudioTokens.tabular,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                              ],
                                              for (final tag in taskTags(task).take(3)) ...[
                                                Text('#$tag', style: TextStyle(fontSize: 11.5, color: p.ink3)),
                                                const SizedBox(width: 6),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (task.importance == TaskImportance.urgent || task.importance == TaskImportance.high) ...[
                                    Container(
                                      width: 6,
                                      height: 6,
                                      margin: const EdgeInsets.only(right: 8),
                                      decoration: BoxDecoration(
                                        color: task.importance == TaskImportance.urgent ? p.danger : p.warning,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                  if (task.dueAt != null)
                                    Text(
                                      () {
                                        final d = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
                                        final diff = daysBetween(today, dateOnly(d));
                                        if (diff == 0) return context.t('今天', 'Today');
                                        if (diff == 1) return context.t('明天', 'Tomorrow');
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
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );

        if (!isSplit) return taskListPane;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: taskListPane),
            Container(
              width: StudioTokens.inspectorWidth,
              decoration: BoxDecoration(
                color: p.listPane,
                border: Border(left: BorderSide(color: p.divider)),
              ),
              child: (sync != null && activeItem != null)
                  ? StudioTaskInspector(
                      key: ValueKey('task-insp-${activeItem.id}'),
                      sync: sync,
                      item: activeItem,
                      onClose: () => setState(() => _selectedId = null),
                    )
                  : StudioEmpty(
                      icon: CupertinoIcons.checkmark_circle,
                      title: context.t('选择任务查看详情', 'Select a task'),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Live right-pane (desktop) & full-screen (mobile) Task Inspector.
class StudioTaskInspector extends StatefulWidget {
  const StudioTaskInspector({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
    this.fullScreen = false,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;
  final bool fullScreen;

  @override
  State<StudioTaskInspector> createState() => StudioTaskInspectorState();
}

class StudioTaskInspectorState extends State<StudioTaskInspector> {
  late final TaskRecord _task = TaskRecord.fromItem(widget.item);
  late final _titleCtl = TextEditingController(text: _task.title);
  late final _notesCtl = TextEditingController(text: _task.notes);
  final _subCtl = TextEditingController();
  Timer? _debounce;
  bool _dirty = false;

  Future<void> flush() async {
    _debounce?.cancel();
    if (!_dirty) return;
    _dirty = false;
    _task.title = _titleCtl.text.trim().isEmpty ? widget.item.displayTitle : _titleCtl.text.trim();
    _task.notes = _notesCtl.text;
    await widget.sync.enqueueUpdate(widget.item.id, payload: _task.toPayload());
  }

  void _mark({bool immediate = false}) {
    _dirty = true;
    _debounce?.cancel();
    if (immediate) {
      unawaited(flush());
    } else {
      _debounce = Timer(const Duration(milliseconds: 450), () => unawaited(flush()));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_dirty) unawaited(flush());
    _titleCtl.dispose();
    _notesCtl.dispose();
    _subCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final today = dateOnly(DateTime.now());
    final tomorrow = addDays(today, 1);
    final dueDate = _task.dueAt == null ? null : dateOnly(DateTime.fromMillisecondsSinceEpoch(_task.dueAt!));

    final body = Column(
      key: const Key('studioTaskInspector'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioPaneHeader(
          leading: widget.fullScreen
              ? StudioIconButton(
                  icon: CupertinoIcons.chevron_left,
                  onPressed: () async {
                    await flush();
                    widget.onClose();
                  },
                )
              : null,
          title: context.t('任务详情', 'Task Details'),
          trailing: [
            StudioIconButton(
              tooltip: _task.isDone ? context.t('标为未完成', 'Reopen') : context.t('标为已完成', 'Complete'),
              icon: _task.isDone ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.checkmark_circle,
              active: _task.isDone,
              onPressed: () async {
                final next = _task.isDone ? TaskStatus.todo : TaskStatus.done;
                setState(() => _task.status = next);
                _mark(immediate: true);
              },
            ),
            StudioIconButton(
              tooltip: context.t('移入回收站', 'Move to Trash'),
              icon: CupertinoIcons.trash,
              danger: true,
              onPressed: () async {
                _dirty = false;
                _debounce?.cancel();
                await widget.sync.trashItem(widget.item.id);
                if (context.mounted) showTrashUndoBar(context, widget.sync, [widget.item.id]);
                widget.onClose();
              },
            ),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _titleCtl,
                onChanged: (_) => _mark(),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.ink),
                decoration: InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: context.t('任务标题', 'Task title'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _notesCtl,
                onChanged: (_) => _mark(),
                minLines: 2,
                maxLines: 6,
                style: TextStyle(fontSize: 13.5, color: p.ink2, height: 1.5),
                decoration: InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: context.t('添加备注…', 'Add notes…'),
                ),
              ),
              Divider(height: 24, color: p.divider),

              // Due date quick picks
              Text(context.t('截止日期', 'DUE DATE'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  StudioButton(
                    variant: dueDate != null && sameDay(dueDate, today) ? StudioBtnVariant.primary : StudioBtnVariant.subtle,
                    height: 28,
                    label: context.t('今天', 'Today'),
                    onPressed: () {
                      setState(() {
                        _task.dueAt = today.millisecondsSinceEpoch;
                        _task.allDay = true;
                      });
                      _mark(immediate: true);
                    },
                  ),
                  StudioButton(
                    variant: dueDate != null && sameDay(dueDate, tomorrow) ? StudioBtnVariant.primary : StudioBtnVariant.subtle,
                    height: 28,
                    label: context.t('明天', 'Tomorrow'),
                    onPressed: () {
                      setState(() {
                        _task.dueAt = tomorrow.millisecondsSinceEpoch;
                        _task.allDay = true;
                      });
                      _mark(immediate: true);
                    },
                  ),
                  StudioButton(
                    variant: StudioBtnVariant.outline,
                    height: 28,
                    icon: CupertinoIcons.calendar,
                    label: dueDate == null ? context.t('选择日期', 'Pick') : formatIsoDate(dueDate),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: dueDate ?? today,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _task.dueAt = dateOnly(picked).millisecondsSinceEpoch;
                          _task.allDay = true;
                        });
                        _mark(immediate: true);
                      }
                    },
                  ),
                  if (dueDate != null)
                    StudioButton(
                      variant: StudioBtnVariant.ghost,
                      height: 28,
                      label: context.t('清除', 'Clear'),
                      onPressed: () {
                        setState(() => _task.dueAt = null);
                        _mark(immediate: true);
                      },
                    ),
                ],
              ),

              const SizedBox(height: 18),
              Text(context.t('优先级', 'PRIORITY'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final imp in TaskImportance.values)
                    StudioButton(
                      variant: _task.importance == imp ? StudioBtnVariant.primary : StudioBtnVariant.subtle,
                      height: 28,
                      label: imp == TaskImportance.none ? context.t('无', 'None') : importanceLabel(imp),
                      onPressed: () {
                        setState(() => _task.importance = imp);
                        _mark(immediate: true);
                      },
                    ),
                ],
              ),

              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(CupertinoIcons.flag, size: 15, color: _task.milestone ? p.warning : p.ink3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(context.t('标记为里程碑', 'Milestone'), style: TextStyle(fontSize: 13.5, color: p.ink)),
                  ),
                  Transform.scale(
                    scale: 0.78,
                    alignment: Alignment.centerRight,
                    child: Switch.adaptive(
                      value: _task.milestone,
                      onChanged: (v) {
                        setState(() => _task.milestone = v);
                        _mark(immediate: true);
                      },
                    ),
                  ),
                ],
              ),

              Divider(height: 24, color: p.divider),
              Text(context.t('子任务清单', 'CHECKLIST'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3)),
              const SizedBox(height: 8),
              for (var i = 0; i < _task.items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      StudioCheckbox(
                        size: 16,
                        checked: _task.items[i].done,
                        onTap: () {
                          setState(() => _task.items[i].done = !_task.items[i].done);
                          _mark(immediate: true);
                        },
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _task.items[i].title,
                          style: TextStyle(
                            fontSize: 13,
                            color: _task.items[i].done ? p.ink3 : p.ink,
                            decoration: _task.items[i].done ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                      StudioIconButton(
                        icon: CupertinoIcons.xmark,
                        size: 24,
                        iconSize: 12,
                        onPressed: () {
                          setState(() => _task.items.removeAt(i));
                          _mark(immediate: true);
                        },
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _subCtl,
                      onSubmitted: (v) {
                        final t = v.trim();
                        if (t.isEmpty) return;
                        setState(() {
                          _task.items.add(ProgressItem(
                            id: 'sub_${DateTime.now().microsecondsSinceEpoch}',
                            title: t,
                          ));
                          _subCtl.clear();
                        });
                        _mark(immediate: true);
                      },
                      style: TextStyle(fontSize: 13, color: p.ink),
                      decoration: InputDecoration(
                        hintText: context.t('+ 添加子任务，回车确认', '+ Add subtask, press Enter'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    if (widget.fullScreen) {
      return Scaffold(backgroundColor: p.canvas, body: SafeArea(child: body));
    }
    return body;
  }
}
