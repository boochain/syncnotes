import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
import '../tasks/actions.dart';
import '../tasks/model.dart';
import 'inbox_actions.dart';
import 'task_plan_dialog.dart';
import 'trash_page.dart';
import '../tasks/progress.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../widgets/progress_ring.dart';
import '../widgets/ui.dart';

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
    this.onOpenTask,
    this.onOpenSource,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;
  final void Function(Item task)? onOpenTask;
  final void Function(Item page)? onOpenSource;

  @override
  State<TaskEditor> createState() => TaskEditorState();
}

class TaskEditorState extends State<TaskEditor> {
  late TaskRecord _task;
  late final TextEditingController _title;
  late final TextEditingController _notes;
  Timer? _debounce;
  bool _dirty = false;
  bool _saving = false;
  final _uuid = const Uuid();

  @override
  void initState() {
    super.initState();
    _task = TaskRecord.fromItem(widget.sync.items[widget.item.id] ?? widget.item);
    _title = TextEditingController(text: _task.title);
    _notes = TextEditingController(text: _task.notes);
    _title.addListener(() {
      if (_task.title == _title.text) return;
      _task.title = _title.text;
      _schedule(rebuild: false);
    });
    _notes.addListener(() {
      if (_task.notes == _notes.text) return;
      _task.notes = _notes.text;
      _schedule(rebuild: false);
    });
  }

  @override
  void didUpdateWidget(TaskEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      unawaited(flush());
      _task = TaskRecord.fromItem(widget.sync.items[widget.item.id] ?? widget.item);
      _title.text = _task.title;
      _notes.text = _task.notes;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Map<String, TaskRecord> get _byId => taskIndex(widget.sync.items);

  void _schedule({bool rebuild = true}) {
    final becameDirty = !_dirty;
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(flush());
    });
    if ((rebuild || becameDirty) && mounted) setState(() {});
  }

  Future<void> _delete() async {
    _debounce?.cancel();
    await widget.sync.trashItem(_task.id);
    if (mounted) showTrashUndoBar(context, widget.sync, [_task.id]);
    if (mounted) widget.onClose();
  }

  Future<void> flush() async {
    _debounce?.cancel();
    final latest = widget.sync.items[_task.id];
    if (latest == null) return;
    if (mounted && !_saving) setState(() => _saving = true);
    try {
      _task.revision = latest.revision;
      await saveTask(widget.sync, _task);
      _dirty = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> close() async {
    await flush();
    if (mounted) widget.onClose();
  }

  Future<void> _setStatus(TaskStatus status) async {
    await flush();
    await applyTaskStatus(widget.sync, _task.id, status);
    if (!mounted) return;
    setState(() => _task = TaskRecord.fromItem(widget.sync.items[_task.id]!));
  }

  Future<void> _pickInstant({required bool start, required bool due, required bool completed}) async {
    final current = start
        ? _task.startAt
        : due
            ? _task.dueAt
            : _task.completedAt;
    final initial = current == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(current);
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    var next = DateTime(date.year, date.month, date.day, initial.hour, initial.minute);
    if (!_task.allDay) {
      final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
      if (time != null) {
        next = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      }
    }
    final ms = next.millisecondsSinceEpoch;
    if (start) _task.startAt = ms;
    if (due) _task.dueAt = ms;
    if (completed) _task.completedAt = ms;
    _schedule();
  }

  String _fmt(int? ms) {
    if (ms == null) return tr('未设置', 'Not set');
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    final d = '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    if (_task.allDay) return d;
    return '$d ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  String _headerStatusLabel(TaskHealth health) {
    if (_task.status == TaskStatus.done) return tr('已完成', 'Done');
    if (_task.status == TaskStatus.cancelled) return tr('已取消', 'Cancelled');
    if (health == TaskHealth.overdue) return tr('已逾期', 'Overdue');
    if (_task.status == TaskStatus.inProgress) return tr('进行中', 'In progress');
    return tr('待办', 'To do');
  }

  void _setQuickDue(int daysFromToday) {
    final now = DateTime.now();
    final d = DateTime(now.year, now.month, now.day).add(Duration(days: daysFromToday));
    final target = _task.allDay ? d : DateTime(d.year, d.month, d.day, 18, 0);
    _task.dueAt = target.millisecondsSinceEpoch;
    _schedule();
  }

  Color _importanceColor(AppColors colors, TaskImportance p) => switch (p) {
        TaskImportance.urgent => colors.danger,
        TaskImportance.high => colors.warning,
        TaskImportance.medium => colors.accent,
        TaskImportance.low || TaskImportance.none => colors.text3,
      };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final byId = _byId;
    final live = widget.sync.items[_task.id];
    if (live != null) {
      _task.revision = live.revision;
      _task.parentId = live.parentId;
    }
    final progress = taskProgress(_task.id, byId);
    final health = taskHealth(_task.id, byId);
    final warnings = dateWarnings(_task, byId);
    final kids = childrenOf(_task.id, byId);
    final source = _task.sourceBlockId == null ? null : widget.sync.items[_task.sourceBlockId!];
    final size = MediaQuery.sizeOf(context);
    final m = Metrics.of(context);
    final desktop = m == Metrics.desktop;
    final hPad = PageInsets.marginFor(size);
    final btnSide = desktop ? m.control : m.hitTarget;
    final iconSize = m.icon + (desktop ? 2 : 0);
    final topBtnStyle = IconButton.styleFrom(
      minimumSize: Size.square(m.hitTarget),
      fixedSize: Size.square(btnSide),
      padding: EdgeInsets.zero,
      foregroundColor: colors.text2,
    );
    final flushTextBtnStyle = TextButton.styleFrom(
      padding: const EdgeInsets.fromLTRB(0, 0, 10, 0),
      minimumSize: Size(0, desktop ? 30 : 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => unawaited(close()),
      },
      child: Focus(
        autofocus: false,
        child: Material(
          color: colors.background,
          child: SafeArea(
            child: Column(
              key: const Key('taskEditor'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: colors.separator)),
                  ),
                  child: SizedBox(
                    height: desktop ? 46 : m.appBar,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: desktop ? Space.m : Space.s),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          IconButton(
                            key: const Key('taskBack'),
                            tooltip: tr('返回', 'Back'),
                            onPressed: () => unawaited(close()),
                            icon: Icon(AppIcons.back, size: iconSize),
                            style: topBtnStyle,
                          ),
                          const SizedBox(width: Space.s),
                          ProgressRing(value: progress, size: 26, showPercent: true),
                          const SizedBox(width: Space.s),
                          Expanded(
                            child: OpticalText(
                              tr('任务', 'Task'),
                              style: AppText.bodyStrong.buttonStyle.copyWith(color: colors.text, fontSize: 15),
                            ),
                          ),
                          OpticalText(
                            _saving || _dirty ? tr('保存中…', 'Saving…') : _headerStatusLabel(health),
                            softWrap: false,
                            overflow: TextOverflow.visible,
                            style: AppText.caption.buttonStyle.copyWith(
                              color: (_saving || _dirty)
                                  ? colors.text3
                                  : (health == TaskHealth.overdue ? colors.danger : colors.text2),
                            ),
                          ),
                          const SizedBox(width: Space.s),
                          IconButton(
                            key: const Key('taskDelete'),
                            tooltip: tr('移入回收站', 'Move to Trash'),
                            onPressed: () => unawaited(_delete()),
                            icon: Icon(AppIcons.trash(), size: iconSize),
                            style: topBtnStyle,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(hPad, Space.l, hPad, Space.xxxl),
            children: [
              TextField(
                key: const Key('taskTitle'),
                controller: _title,
                style: AppText.headline.style.copyWith(color: colors.text),
                decoration: InputDecoration(
                  hintText: tr('任务标题', 'Task title'),
                  hintStyle: AppText.headline.style.copyWith(color: colors.text3),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                ),
              ),
              TextField(
                key: const Key('taskNotes'),
                controller: _notes,
                maxLines: null,
                style: AppText.body.style.copyWith(color: colors.text),
                decoration: InputDecoration(
                  hintText: tr('备注', 'Notes'),
                  hintStyle: AppText.body.style.copyWith(color: colors.text3),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                ),
              ),
              const SizedBox(height: Space.s),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: Space.s,
                  runSpacing: Space.xs,
                  children: [
                    Builder(
                      builder: (buttonContext) => OutlinedButton.icon(
                        key: const Key('taskPlan'),
                        onPressed: () async {
                          final changed = await editTaskPlan(
                            context,
                            _task,
                            byId: _byId,
                            anchor: globalRectOf(buttonContext),
                          );
                          if (!mounted) return;
                          if (changed) {
                            setState(() {});
                            _schedule();
                          }
                        },
                        icon: Icon(AppIcons.calendar(), size: 14),
                        label: Text(planLabel(_task)),
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const Key('taskEditorTags'),
                      onPressed: () async {
                        final tags = await showTagEditor(
                          context: context,
                          sync: widget.sync,
                          current: taskTags(_task),
                        );
                        if (!mounted || tags == null) return;
                        setState(() => setTaskTags(_task, tags));
                        _schedule();
                      },
                      icon: Icon(AppIcons.tag, size: 14),
                      label: Text(
                        taskTags(_task).isEmpty ? tr('添加标签', 'Add tags') : taskTags(_task).map((t) => '#$t').join(' '),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.m),
              Text(tr('状态', 'Status'), style: AppText.caption.style.copyWith(color: colors.text3)),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.s,
                children: [
                  for (final s in TaskStatus.values)
                    ChoiceChip(
                      key: Key('taskStatus-${s.name}'),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      label: Text(statusLabel(s)),
                      selected: _task.status == s,
                      onSelected: (_) => unawaited(_setStatus(s)),
                    ),
                ],
              ),
              const SizedBox(height: Space.m),
              Text(tr('优先级', 'Priority'), style: AppText.caption.style.copyWith(color: colors.text3)),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final p in TaskImportance.values)
                    ChoiceChip(
                      key: Key('taskImportance-${p.name}'),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      label: Text(importanceLabel(p)),
                      selected: _task.importance == p,
                      avatar: CircleAvatar(backgroundColor: _importanceColor(colors, p), radius: 5),
                      onSelected: (_) {
                        _task.importance = p;
                        _schedule();
                      },
                    ),
                ],
              ),
              const SizedBox(height: Space.m),
              Text(tr('标记', 'Markers'), style: AppText.caption.style.copyWith(color: colors.text3)),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.s,
                children: [
                  FilterChip(
                    key: const Key('taskFlagged'),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    label: Text(tr('旗标', 'Flagged')),
                    selected: _task.flagged,
                    onSelected: (v) {
                      _task.flagged = v;
                      _schedule();
                    },
                  ),
                  FilterChip(
                    key: const Key('taskMilestone'),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    label: Text(tr('里程碑', 'Milestone')),
                    selected: _task.milestone,
                    onSelected: (v) {
                      _task.milestone = v;
                      _schedule();
                    },
                  ),
                ],
              ),
              const SizedBox(height: Space.m),
              _switchTile(
                colors,
                key: const Key('taskAllDay'),
                title: tr('全天', 'All day'),
                value: _task.allDay,
                onChanged: (v) {
                  _task.allDay = v;
                  _schedule();
                },
              ),
              _dateTile(colors, '开始', tr('开始', 'Start'), _fmt(_task.startAt), () => _pickInstant(start: true, due: false, completed: false), hasValue: _task.startAt != null, onClear: () {
                _task.startAt = null;
                _schedule();
              }),
              _dateTile(colors, '截止', tr('截止', 'Due'), _fmt(_task.dueAt), () => _pickInstant(start: false, due: true, completed: false), hasValue: _task.dueAt != null, onClear: () {
                _task.dueAt = null;
                _schedule();
              }),
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xs),
                child: Wrap(
                  spacing: Space.xs + 2,
                  runSpacing: Space.xs,
                  children: [
                    ActionChip(
                      key: const Key('taskQuickDueToday'),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      label: Text(tr('今天', 'Today')),
                      onPressed: () => _setQuickDue(0),
                    ),
                    ActionChip(
                      key: const Key('taskQuickDueTomorrow'),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      label: Text(tr('明天', 'Tomorrow')),
                      onPressed: () => _setQuickDue(1),
                    ),
                    ActionChip(
                      key: const Key('taskQuickDueNextWeek'),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      label: Text(tr('下周', 'Next week')),
                      onPressed: () => _setQuickDue(7),
                    ),
                  ],
                ),
              ),
              _dateTile(
                colors,
                '完成',
                tr('完成', 'Completed'),
                _fmt(_task.completedAt),
                _task.status == TaskStatus.done ? () => _pickInstant(start: false, due: false, completed: true) : null,
                hasValue: _task.completedAt != null,
              ),
              if (warnings.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Space.s),
                  child: Text(
                    key: const Key('taskDateWarning'),
                    tr(
                      '日期提示：${warnings.join('；')}（仍可保存）',
                      'Date hint: ${warnings.join('; ')} (still saveable)',
                    ),
                    style: AppText.caption.style.copyWith(color: colors.warning),
                  ),
                ),
              const SizedBox(height: Space.l),
              Text(tr('进度', 'Progress'), style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      key: const Key('taskProgressBar'),
                      value: progress,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(Radii.extraSmall),
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  Text('${(progress * 100).round()}%', style: AppText.bodyStrong.style.copyWith(color: colors.text)),
                ],
              ),
              const SizedBox(height: Space.s),
              Wrap(
                spacing: Space.s,
                children: [
                  for (final m in ProgressMode.values)
                    ChoiceChip(
                      key: Key('taskProgressMode-${m.name}'),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      label: Text(progressModeLabel(m)),
                      selected: _task.progressMode == m,
                      onSelected: (_) {
                        _task.progressMode = m;
                        _schedule();
                      },
                    ),
                ],
              ),
              if (_task.progressMode == ProgressMode.manual)
                Slider(
                  key: const Key('taskManualProgress'),
                  value: _task.manualRatio,
                  onChanged: (v) {
                    _task.manualProgress = v;
                    setState(() {});
                  },
                  onChangeEnd: (_) => _schedule(),
                ),
              const SizedBox(height: Space.m),
              Text(tr('进度组成', 'Checklist & Weights'), style: AppText.bodyStrong.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.xs),
              for (final item in _task.items) _itemRow(colors, item),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('taskAddProgressItem'),
                  style: flushTextBtnStyle,
                  onPressed: () {
                    _task.items.add(ProgressItem(id: _uuid.v4(), title: tr('新进度项', 'New item'), weight: 1));
                    _schedule();
                  },
                  icon: Icon(AppIcons.add, size: 16),
                  label: Text(tr('添加进度项', 'Add checklist item')),
                ),
              ),
              const SizedBox(height: Space.m),
              Text(tr('子任务', 'Subtasks'), style: AppText.bodyStrong.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.xs),
              if (kids.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.xs),
                  child: Text(
                    tr('还没有子任务。子任务最多 5 层，进度会滚入父任务；已取消的不计入分母。', 'No subtasks yet. Up to 5 nesting levels; progress rolls up to parent.'),
                    style: AppText.caption.style.copyWith(color: colors.text3),
                  ),
                ),
              for (final child in kids)
                ListTile(
                  key: Key('taskChild-${child.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: ProgressRing(value: taskProgress(child.id, byId), size: 22),
                  title: Text(child.title.isEmpty ? tr('（无标题）', '(Untitled)') : child.title),
                  subtitle: Text(
                    '${statusLabel(child.status)} · ${(taskProgress(child.id, byId) * 100).round()}%',
                    style: AppText.caption.style.copyWith(color: colors.text3),
                  ),
                  trailing: Icon(AppIcons.chevronRight),
                  onTap: () {
                    final item = widget.sync.items[child.id];
                    if (item != null) widget.onOpenTask?.call(item);
                  },
                ),
              if (taskDepth(_task.id, byId) < 5)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('taskAddSubtask'),
                    style: flushTextBtnStyle,
                    onPressed: () => unawaited(_addSubtask()),
                    icon: Icon(AppIcons.add, size: 16),
                    label: Text(tr('添加子任务', 'Add subtask')),
                  ),
                )
              else
                Text(tr('已到 5 层上限，不能再嵌套子任务。', 'Maximum depth (5 levels) reached.'), style: AppText.caption.style.copyWith(color: colors.text3)),
              const SizedBox(height: Space.m),
              _switchTile(
                colors,
                key: const Key('taskAutoCompleteParent'),
                title: tr('子项全部完成后自动完成此任务', 'Auto-complete when all subtasks finish'),
                value: _task.autoCompleteParent,
                onChanged: (v) {
                  _task.autoCompleteParent = v;
                  _schedule();
                },
              ),
              _switchTile(
                colors,
                key: const Key('taskAutoCompleteChildren'),
                title: tr('完成此任务时勾选全部子任务', 'Complete all subtasks when marking done'),
                subtitle: tr('默认关闭，以免误伤未做完的子项', 'Off by default to protect unfinished subtasks'),
                value: _task.autoCompleteChildren,
                onChanged: (v) {
                  _task.autoCompleteChildren = v;
                  _schedule();
                },
              ),
              if (source != null)
                ListTile(
                  key: const Key('taskOpenSource'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(AppIcons.page),
                  title: Text(tr('打开所在页面的待办块', 'Open source to-do block')),
                  onTap: () {
                    final page = _pageOfBlock(source);
                    if (page != null) widget.onOpenSource?.call(page);
                  },
                ),
            ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _switchTile(
    AppColors colors, {
    required Key key,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: AppText.body.style.copyWith(color: colors.text)),
      subtitle: subtitle == null ? null : Text(subtitle, style: AppText.caption.style.copyWith(color: colors.text3)),
      trailing: AlignedSwitch(value: value, onChanged: onChanged),
      onTap: () => onChanged(!value),
    );
  }

  Widget _dateTile(AppColors colors, String keyName, String label, String value, VoidCallback? onTap, {required bool hasValue, VoidCallback? onClear}) {
    return ListTile(
      key: Key('taskDate-$keyName'),
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: AppText.body.style.copyWith(color: colors.text)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: AppText.body.style.copyWith(color: colors.text2)),
          if (onClear != null && hasValue) ...[
            const SizedBox(width: Space.xs),
            IconButton(
              tooltip: tr('清除', 'Clear'),
              onPressed: onClear,
              icon: Icon(AppIcons.close, size: 15, color: colors.text3),
              style: IconButton.styleFrom(
                minimumSize: const Size.square(24),
                fixedSize: const Size.square(24),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ],
      ),
      onTap: onTap,
    );
  }

  Widget _itemRow(AppColors colors, ProgressItem item) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (item.kind == ProgressItemKind.check) ...[
            SizedBox(
              width: 22,
              height: 22,
              child: Checkbox(
                key: Key('progressCheck-${item.id}'),
                value: item.done,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (v) {
                  item.done = v == true;
                  item.completedAt = item.done ? DateTime.now().millisecondsSinceEpoch : null;
                  _schedule();
                },
              ),
            ),
            const SizedBox(width: Space.s),
          ],
          Expanded(
            child: TextFormField(
              initialValue: item.title,
              style: AppText.body.style.copyWith(color: colors.text),
              decoration: InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                hintText: tr('组成项标题', 'Item title'),
              ),
              onChanged: (v) {
                item.title = v;
                _schedule();
              },
            ),
          ),
          DropdownButton<ProgressItemKind>(
            value: item.kind,
            underline: const SizedBox.shrink(),
            items: [
              DropdownMenuItem(value: ProgressItemKind.check, child: Text(tr('勾选', 'Check'))),
              DropdownMenuItem(value: ProgressItemKind.percent, child: Text(tr('百分比', 'Percent'))),
              DropdownMenuItem(value: ProgressItemKind.subtask, child: Text(tr('子任务', 'Subtask'))),
            ],
            onChanged: (v) {
              if (v == null) return;
              item.kind = v;
              _schedule();
            },
          ),
          if (item.kind != ProgressItemKind.subtask && _task.progressMode == ProgressMode.weighted)
            SizedBox(
              width: 56,
              child: TextFormField(
                initialValue: item.weight.round() == item.weight ? '${item.weight.round()}' : '${item.weight}',
                keyboardType: TextInputType.number,
                decoration: InputDecoration(isDense: true, labelText: tr('权重', 'Weight')),
                onChanged: (v) {
                  item.weight = double.tryParse(v) ?? item.weight;
                  _schedule();
                },
              ),
            ),
          if (item.kind == ProgressItemKind.percent)
            SizedBox(
              width: 72,
              child: Slider(
                value: item.ratio,
                onChanged: (v) {
                  item.percent = v;
                  setState(() {});
                },
                onChangeEnd: (_) => _schedule(),
              ),
            ),
          IconButton(
            tooltip: tr('删除', 'Delete'),
            onPressed: () {
              _task.items.removeWhere((i) => i.id == item.id);
              _schedule();
            },
            icon: Icon(AppIcons.trash(), size: 18),
          ),
        ],
      ),
    );
  }

  Future<void> _addSubtask() async {
    await flush();
    final defaultTitle = tr('未命名子任务', 'Untitled subtask');
    final child = await widget.sync.createTask(title: defaultTitle, parentId: _task.id);
    // Link as a subtask progress item so weight can be adjusted later; unlisted
    // children already count with weight 1, so this is optional.
    _task.items.add(ProgressItem(
      id: _uuid.v4(),
      title: child.payload['title'] as String? ?? defaultTitle,
      kind: ProgressItemKind.subtask,
      subtaskId: child.id,
      weight: 1,
    ));
    await flush();
    if (mounted) setState(() {});
  }

  Item? _pageOfBlock(Item block) {
    var cur = block.parentId;
    final seen = <String>{};
    while (cur != null && seen.add(cur)) {
      final item = widget.sync.items[cur];
      if (item == null) return null;
      if (item.type == 'page' || item.type == 'note') return item;
      cur = item.parentId;
    }
    return null;
  }
}
