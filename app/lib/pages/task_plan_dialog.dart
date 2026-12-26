import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../calendar/model.dart';
import '../tasks/model.dart';
import '../tasks/plan.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

String planLabel(TaskRecord task) {
  final people = taskAssignees(task).length;
  final comments = taskComments(task).length;
  final hours = workMinutes(task);
  final recur = recurLabel(taskRecur(task));
  final parts = <String>[
    if (people > 0) '$people 人',
    if (comments > 0) '$comments 条评论',
    if (hours > 0) '${hours ~/ 60} 小时 ${hours % 60} 分',
    if (recur.isNotEmpty) recur,
  ];
  if (parts.isEmpty) return '协作与计划';
  return '协作与计划 · ${parts.join(' · ')}';
}

String recurLabel(RecurRule rule) => switch (rule.freq) {
      RecurFreq.none => '',
      RecurFreq.daily => rule.interval == 1 ? '每天重复' : '每 ${rule.interval} 天重复',
      RecurFreq.weekly => rule.interval == 1 ? '每周重复' : '每 ${rule.interval} 周重复',
      RecurFreq.monthly => rule.interval == 1 ? '每月重复' : '每 ${rule.interval} 个月重复',
      RecurFreq.yearly => rule.interval == 1 ? '每年重复' : '每 ${rule.interval} 年重复',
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
      scrollable: false,
      child: _TaskPlanCard(task: task, byId: byId, result: result),
    ),
  );
  return result.changed;
}

class _PlanResult {
  bool changed = false;
}

/// Owns its text controllers, so they live until the route's exit animation
/// is over. Disposing them right after the route future completed threw
/// "TextEditingController was used after being disposed" while closing.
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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final caption = AppText.caption.style.copyWith(color: colors.text2);
    final section = AppText.body.style.copyWith(color: colors.text, fontWeight: FontWeight.w600);
    final people = taskAssignees(task);
    final notes = taskComments(task);
    final logs = taskWorkLogs(task);
    final deps = taskDependencies(task);
    final rule = taskRecur(task);
    final candidates = [
      for (final t in byId.values)
        if (t.id != task.id && (!t.isCancelled || deps.contains(t.id))) t,
    ]..sort((a, b) => a.title.compareTo(b.title));
    final missing = [for (final id in deps) if (!byId.containsKey(id)) id];
    final hasDate = task.dueAt != null || task.startAt != null;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('协作与计划', style: AppText.title.style.copyWith(color: colors.text)),
          const SizedBox(height: Space.m),
          Text('负责人', style: section),
          if (people.isNotEmpty)
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [
                for (final p in people)
                  InputChip(
                    key: Key('taskAssignee-${p.name}'),
                    label: Text(p.name),
                    onDeleted: () {
                      setTaskAssignees(task, [for (final q in people) if (q.name != p.name) q]);
                      changed = true;
                      setLocal(() {});
                    },
                    deleteButtonTooltipMessage: '移除 ${p.name}',
                  ),
              ],
            ),
          TextField(
            key: const Key('taskAssigneeField'),
            controller: assignee,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: '添加负责人，回车确认'),
            onSubmitted: (_) => setLocal(addAssignee),
          ),
          const SizedBox(height: Space.m),
          Text('评论', style: section),
          if (notes.isEmpty) Text('还没有评论', style: caption),
          for (final c in notes)
            Row(
              key: Key('taskComment-${c.id}'),
              children: [
                Expanded(child: Text(c.text, style: AppText.body.style.copyWith(color: colors.text))),
                Text(_stamp(c.at), style: caption),
                IconButton(
                  tooltip: '删除评论',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () {
                    task.extra['comments'] = [for (final x in notes) if (x.id != c.id) x.toJson()];
                    changed = true;
                    setLocal(() {});
                  },
                ),
              ],
            ),
          TextField(
            key: const Key('taskCommentField'),
            controller: comment,
            decoration: const InputDecoration(labelText: '写评论，回车发布'),
            onSubmitted: (_) => setLocal(addComment),
          ),
          const SizedBox(height: Space.m),
          Text('工时 · 共 ${workMinutes(task) ~/ 60} 小时 ${workMinutes(task) % 60} 分', style: section),
          for (final log in logs)
            Row(
              key: Key('taskWorkLog-${log.id}'),
              children: [
                Expanded(child: Text('${log.minutes} 分钟', style: AppText.body.style.copyWith(color: colors.text))),
                Text(_stamp(log.at), style: caption),
                IconButton(
                  tooltip: '删除这笔工时',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () {
                    task.extra['work_logs'] = [for (final x in logs) if (x.id != log.id) x.toJson()];
                    changed = true;
                    setLocal(() {});
                  },
                ),
              ],
            ),
          TextField(
            key: const Key('taskMinutesField'),
            controller: minutes,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '记一笔工时（分钟），回车确认'),
            onSubmitted: (_) => setLocal(addMinutes),
          ),
          const SizedBox(height: Space.m),
          Text('依赖', style: section),
          Text('先完成所选任务，这项才算可以开始。', style: caption),
          const SizedBox(height: Space.xs),
          if (candidates.isEmpty && missing.isEmpty) Text('没有其它任务可选', style: caption),
          Wrap(
            spacing: Space.xs,
            runSpacing: Space.xs,
            children: [
              for (final t in candidates)
                Builder(builder: (context) {
                  final selected = deps.contains(t.id);
                  final cycle = !selected && dependencyCycle(id: task.id, other: t.id, dependsOn: dependsOn);
                  return Tooltip(
                    message: cycle ? '会形成循环依赖' : '',
                    child: FilterChip(
                      key: Key('taskDepends-${t.id}'),
                      label: Text(t.title.isEmpty ? '（无标题）' : t.title),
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
                  label: const Text('已删除的任务'),
                  onDeleted: () {
                    setTaskDependencies(task, [for (final d in deps) if (d != id) d]);
                    changed = true;
                    setLocal(() {});
                  },
                ),
            ],
          ),
          const SizedBox(height: Space.m),
          Text('重复', style: section),
          const SizedBox(height: Space.xs),
          Wrap(
            spacing: Space.xs,
            runSpacing: Space.xs,
            children: [
              for (final f in RecurFreq.values)
                ChoiceChip(
                  key: Key('taskRecur-${f.name}'),
                  label: Text(f == RecurFreq.none ? '不重复' : recurLabel(RecurRule(freq: f)).replaceAll('重复', '')),
                  selected: rule.freq == f,
                  onSelected: (_) {
                    setTaskRecur(task, RecurRule(freq: f));
                    changed = true;
                    setLocal(() {});
                  },
                ),
            ],
          ),
          if (rule.isRecurring)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(
                hasDate ? '完成后会顺延到下一次的日期，保持未完成。' : '需要先设开始或截止日期，完成时才会顺延。',
                key: const Key('taskRecurHint'),
                style: caption,
              ),
            ),
          const SizedBox(height: Space.m),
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
              child: const Text('完成'),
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
