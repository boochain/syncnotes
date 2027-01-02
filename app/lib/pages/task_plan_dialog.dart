import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../calendar/model.dart';
import '../l10n/strings.dart';
import '../tasks/model.dart';
import '../tasks/plan.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../widgets/ui.dart';

String planLabel(TaskRecord task) {
  final people = taskAssignees(task).length;
  final comments = taskComments(task).length;
  final hours = workMinutes(task);
  final recur = recurLabel(taskRecur(task));
  final parts = <String>[
    if (people > 0) tr('$people 人', '$people assignee'),
    if (comments > 0) tr('$comments 条评论', '$comments comment'),
    if (hours > 0) tr('${hours ~/ 60} 小时 ${hours % 60} 分', '${hours ~/ 60}h ${hours % 60}m'),
    if (recur.isNotEmpty) recur,
  ];
  if (parts.isEmpty) return tr('协作与计划', 'Plan & collab');
  return '${tr('协作与计划', 'Plan')} · ${parts.join(' · ')}';
}

String recurLabel(RecurRule rule) => switch (rule.freq) {
      RecurFreq.none => '',
      RecurFreq.daily => rule.interval == 1 ? tr('每天重复', 'Daily') : tr('每 ${rule.interval} 天重复', 'Every ${rule.interval}d'),
      RecurFreq.weekly => rule.interval == 1 ? tr('每周重复', 'Weekly') : tr('每 ${rule.interval} 周重复', 'Every ${rule.interval}w'),
      RecurFreq.monthly => rule.interval == 1 ? tr('每月重复', 'Monthly') : tr('每 ${rule.interval} 个月重复', 'Every ${rule.interval}mo'),
      RecurFreq.yearly => rule.interval == 1 ? tr('每年重复', 'Yearly') : tr('每 ${rule.interval} 年重复', 'Every ${rule.interval}y'),
    };

/// People, comments, hours, dependencies and repeat for one task.
///
/// [byId] lists the other tasks so dependencies are picked by title instead
/// of typed as ids; choices that would create a cycle are disabled.
/// Text left in a field when 完成 is pressed is kept, not dropped.
Future<bool> editTaskPlan(
  BuildContext context,
  TaskRecord task, {
  Map<String, TaskRecord> byId = const {},
  Rect? anchor,
}) async {
  final result = _PlanResult();
  await showOverlayCard<void>(
    context: context,
    anchor: anchor,
    builder: (context) => OverlayCard(
      width: 480,
      maxWidth: 520,
      scrollable: false,
      child: _TaskPlanCard(task: task, byId: byId, result: result),
    ),
  );
  return result.changed;
}

class _PlanResult {
  bool changed = false;
}

class _TaskPlanCard extends StatefulWidget {
  const _TaskPlanCard({required this.task, required this.byId, required this.result});

  final TaskRecord task;
  final Map<String, TaskRecord> byId;
  final _PlanResult result;

  @override
  State<_TaskPlanCard> createState() => _TaskPlanCardState();
}

class _TaskPlanCardState extends State<_TaskPlanCard> {
  final assignee = TextEditingController();
  final comment = TextEditingController();
  final minutes = TextEditingController();
  late final Map<String, List<String>> dependsOn = {
    for (final t in widget.byId.values) t.id: taskDependencies(t),
  };

  TaskRecord get task => widget.task;
  Map<String, TaskRecord> get byId => widget.byId;
  set changed(bool value) => widget.result.changed = widget.result.changed || value;

  @override
  void dispose() {
    assignee.dispose();
    comment.dispose();
    minutes.dispose();
    super.dispose();
  }

  void setLocal(VoidCallback fn) => setState(fn);

  void addAssignee() {
    final name = assignee.text.trim();
    if (name.isEmpty) return;
    if (!taskAssignees(task).any((p) => p.name == name)) {
      setTaskAssignees(task, [...taskAssignees(task), TaskAssignee(name: name)]);
      changed = true;
    }
    assignee.clear();
  }

  void addComment() {
    final text = comment.text.trim();
    if (text.isEmpty) return;
    addTaskComment(task, TaskComment(id: const Uuid().v4(), text: text, at: DateTime.now().millisecondsSinceEpoch));
    comment.clear();
    changed = true;
  }

  void addMinutes() {
    final n = int.tryParse(minutes.text.trim()) ?? 0;
    if (n <= 0) return;
    addWorkLog(task, WorkLog(id: const Uuid().v4(), minutes: n, at: DateTime.now().millisecondsSinceEpoch));
    minutes.clear();
    changed = true;
  }

  Widget _addBtn(AppColors colors, String tooltip, VoidCallback onPressed) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(AppIcons.add, size: 16, color: colors.accent),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(30),
        fixedSize: const Size.square(30),
        padding: EdgeInsets.zero,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final caption = AppText.caption.style.copyWith(color: colors.text3);
    final section = AppText.caption.style.copyWith(color: colors.text2, fontWeight: FontWeight.w600);
    final people = taskAssignees(task);
    final notes = taskComments(task);
    final logs = taskWorkLogs(task);
    final deps = taskDependencies(task);
    final rule = taskRecur(task);
    final candidates = [
      for (final t in byId.values)
        if (t.id != task.id && (!t.isCancelled || deps.contains(t.id))) t,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final missing = [for (final id in deps) if (!byId.containsKey(id)) id];
    final hasDate = task.dueAt != null || task.startAt != null;
    final totalMin = workMinutes(task);

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('协作与计划', 'Plan & Collaboration'), style: AppText.title.style.copyWith(color: colors.text)),
              ),
              IconButton(
                tooltip: tr('关闭', 'Close'),
                onPressed: () => Navigator.pop(context),
                icon: Icon(AppIcons.close, size: 16, color: colors.text3),
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(28),
                  fixedSize: const Size.square(28),
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.m),

          // Repeat section
          Text(tr('重复周期', 'Repeat'), style: section),
          const SizedBox(height: Space.s),
          Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: PillSegmented<RecurFreq>(
                dense: true,
                selected: rule.freq,
                onChanged: (f) {
                  setTaskRecur(task, RecurRule(freq: f));
                  changed = true;
                  setLocal(() {});
                },
                segments: [
                  for (final f in RecurFreq.values)
                    Segment(
                      key: Key('taskRecur-${f.name}'),
                      value: f,
                      label: switch (f) {
                        RecurFreq.none => tr('不重复', 'Never'),
                        RecurFreq.daily => tr('每天', 'Daily'),
                        RecurFreq.weekly => tr('每周', 'Weekly'),
                        RecurFreq.monthly => tr('每月', 'Monthly'),
                        RecurFreq.yearly => tr('每年', 'Yearly'),
                      },
                    ),
                ],
              ),
            ),
          ),
          if (rule.isRecurring)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs + 2),
              child: Text(
                hasDate
                    ? tr('完成后会顺延到下一次的日期，保持未完成。', 'Completing rolls the schedule to the next occurrence.')
                    : tr('需要先设开始或截止日期，完成时才会顺延。', 'Set a start or due date so completion rolls forward.'),
                key: const Key('taskRecurHint'),
                style: caption,
              ),
            ),

          Divider(height: Space.xl, color: colors.separator),

          // Assignees
          Text(tr('负责人', 'Assignees'), style: section),
          const SizedBox(height: Space.xs + 2),
          if (people.isNotEmpty) ...[
            Wrap(
              spacing: Space.xs + 2,
              runSpacing: Space.xs,
              children: [
                for (final p in people)
                  InputChip(
                    key: Key('taskAssignee-${p.name}'),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    label: Text(p.name),
                    onDeleted: () {
                      setTaskAssignees(task, [for (final q in people) if (q.name != p.name) q]);
                      changed = true;
                      setLocal(() {});
                    },
                    deleteButtonTooltipMessage: '${tr('移除', 'Remove')} ${p.name}',
                  ),
              ],
            ),
            const SizedBox(height: Space.s),
          ],
          TextField(
            key: const Key('taskAssigneeField'),
            controller: assignee,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: tr('输入负责人姓名…', 'Add assignee name…'),
              suffixIcon: _addBtn(colors, tr('添加负责人', 'Add assignee'), () => setLocal(addAssignee)),
            ),
            onSubmitted: (_) => setLocal(addAssignee),
          ),

          Divider(height: Space.xl, color: colors.separator),

          // Work logs
          Row(
            children: [
              Text(tr('工时记录', 'Time logged'), style: section),
              const Spacer(),
              Text(
                tr('共 ${totalMin ~/ 60} 小时 ${totalMin % 60} 分', '${totalMin ~/ 60}h ${totalMin % 60}m total'),
                style: caption,
              ),
            ],
          ),
          const SizedBox(height: Space.xs + 2),
          for (final log in logs)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Row(
                key: Key('taskWorkLog-${log.id}'),
                children: [
                  Expanded(
                    child: Text(
                      tr('${log.minutes} 分钟', '${log.minutes} min'),
                      style: AppText.body.style.copyWith(color: colors.text),
                    ),
                  ),
                  Text(_stamp(log.at), style: caption),
                  const SizedBox(width: Space.xs),
                  IconButton(
                    tooltip: tr('删除这笔工时', 'Delete entry'),
                    icon: Icon(AppIcons.close, size: 14, color: colors.text3),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(26),
                      fixedSize: const Size.square(26),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () {
                      task.extra['work_logs'] = [for (final x in logs) if (x.id != log.id) x.toJson()];
                      changed = true;
                      setLocal(() {});
                    },
                  ),
                ],
              ),
            ),
          TextField(
            key: const Key('taskMinutesField'),
            controller: minutes,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              hintText: tr('记一笔工时（分钟）…', 'Log minutes…'),
              suffixIcon: _addBtn(colors, tr('记录工时', 'Log time'), () => setLocal(addMinutes)),
            ),
            onSubmitted: (_) => setLocal(addMinutes),
          ),

          Divider(height: Space.xl, color: colors.separator),

          // Comments
          Text(tr('评论', 'Comments'), style: section),
          const SizedBox(height: Space.xs + 2),
          if (notes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Text(tr('还没有评论', 'No comments yet'), style: caption),
            ),
          for (final c in notes)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Row(
                key: Key('taskComment-${c.id}'),
                children: [
                  Expanded(child: Text(c.text, style: AppText.body.style.copyWith(color: colors.text))),
                  const SizedBox(width: Space.s),
                  Text(_stamp(c.at), style: caption),
                  const SizedBox(width: Space.xs),
                  IconButton(
                    tooltip: tr('删除评论', 'Delete comment'),
                    icon: Icon(AppIcons.close, size: 14, color: colors.text3),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(26),
                      fixedSize: const Size.square(26),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () {
                      task.extra['comments'] = [for (final x in notes) if (x.id != c.id) x.toJson()];
                      changed = true;
                      setLocal(() {});
                    },
                  ),
                ],
              ),
            ),
          TextField(
            key: const Key('taskCommentField'),
            controller: comment,
            decoration: InputDecoration(
              hintText: tr('写一条评论…', 'Add a comment…'),
              suffixIcon: _addBtn(colors, tr('发布评论', 'Post comment'), () => setLocal(addComment)),
            ),
            onSubmitted: (_) => setLocal(addComment),
          ),

          Divider(height: Space.xl, color: colors.separator),

          // Dependencies
          Text(tr('前置依赖', 'Dependencies'), style: section),
          const SizedBox(height: 2),
          Text(
            tr('先完成所选任务，这项才算可以开始。', 'Selected tasks must finish before this task can start.'),
            style: caption,
          ),
          const SizedBox(height: Space.s),
          if (candidates.isEmpty && missing.isEmpty)
            Text(tr('没有其它任务可选', 'No other tasks available'), style: caption)
          else
            Wrap(
              spacing: Space.xs + 2,
              runSpacing: Space.xs,
              children: [
                for (final t in candidates)
                  Builder(builder: (context) {
                    final selected = deps.contains(t.id);
                    final cycle = !selected && dependencyCycle(id: task.id, other: t.id, dependsOn: dependsOn);
                    return Tooltip(
                      message: cycle ? tr('会形成循环依赖', 'Would create a cycle') : '',
                      child: FilterChip(
                        key: Key('taskDepends-${t.id}'),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        label: Text(t.title.isEmpty ? tr('（无标题）', '(Untitled)') : t.title),
                        selected: selected,
                        onSelected: cycle
                            ? null
                            : (on) {
                                final next = on ? [...deps, t.id] : [for (final d in deps) if (d != t.id) d];
                                setTaskDependencies(task, next);
                                dependsOn[task.id] = next;
                                changed = true;
                                setLocal(() {});
                              },
                      ),
                    );
                  }),
                for (final id in missing)
                  InputChip(
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    label: Text(tr('已删除的任务', 'Deleted task')),
                    onDeleted: () {
                      setTaskDependencies(task, [for (final d in deps) if (d != id) d]);
                      changed = true;
                      setLocal(() {});
                    },
                  ),
              ],
            ),

          const SizedBox(height: Space.l),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const Key('taskPlanSave'),
              onPressed: () {
                addAssignee();
                addComment();
                addMinutes();
                Navigator.pop(context);
              },
              child: Text(tr('完成', 'Done')),
            ),
          ),
        ],
      ),
    );
  }
}

String _stamp(int ms) {
  if (ms <= 0) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.month}/${t.day} ${two(t.hour)}:${two(t.minute)}';
}
