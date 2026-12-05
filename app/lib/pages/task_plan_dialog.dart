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
  return '协作与计划 · $people 人 · $comments 条评论 · ${hours ~/ 60} 小时 ${hours % 60} 分';
}

Future<bool> editTaskPlan(BuildContext context, TaskRecord task) async {
  final assignee = TextEditingController();
  final comment = TextEditingController();
  final minutes = TextEditingController();
  final depends = TextEditingController(text: taskDependencies(task).join(', '));
  var changed = false;
  await showOverlayCard<void>(
    context: context,
    builder: (context) {
      final colors = AppColors.ofContext(context);
      return OverlayCard(
        child: StatefulBuilder(
          builder: (context, setLocal) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('协作与计划', style: AppText.title.style.copyWith(color: colors.text)),
                const SizedBox(height: Space.s),
                TextField(
                  key: const Key('taskAssigneeField'),
                  controller: assignee,
                  decoration: const InputDecoration(labelText: '添加负责人'),
                  onSubmitted: (value) {
                    final name = value.trim();
                    if (name.isEmpty) return;
                    setTaskAssignees(task, [...taskAssignees(task), TaskAssignee(name: name)]);
                    assignee.clear();
                    changed = true;
                    setLocal(() {});
                  },
                ),
                Text(taskAssignees(task).map((p) => p.name).join('、'), style: AppText.caption.style.copyWith(color: colors.text2)),
                TextField(
                  key: const Key('taskCommentField'),
                  controller: comment,
                  decoration: const InputDecoration(labelText: '评论'),
                  onSubmitted: (value) {
                    final text = value.trim();
                    if (text.isEmpty) return;
                    addTaskComment(
                      task,
                      TaskComment(id: const Uuid().v4(), text: text, at: DateTime.now().millisecondsSinceEpoch),
                    );
                    comment.clear();
                    changed = true;
                    setLocal(() {});
                  },
                ),
                TextField(
                  key: const Key('taskDependsField'),
                  controller: depends,
                  decoration: const InputDecoration(labelText: '依赖的任务 id，用逗号分隔'),
                ),
                TextField(
                  key: const Key('taskMinutesField'),
                  controller: minutes,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '记一笔工时（分钟）'),
                  onSubmitted: (value) {
                    final n = int.tryParse(value.trim()) ?? 0;
                    if (n <= 0) return;
                    addWorkLog(task, WorkLog(id: const Uuid().v4(), minutes: n, at: DateTime.now().millisecondsSinceEpoch));
                    minutes.clear();
                    changed = true;
                    setLocal(() {});
                  },
                ),
                SwitchListTile(
                  key: const Key('taskRecurYearly'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('每年重复'),
                  value: taskRecur(task).freq == RecurFreq.yearly,
                  onChanged: (value) {
                    setTaskRecur(task, value ? const RecurRule(freq: RecurFreq.yearly) : const RecurRule());
                    changed = true;
                    setLocal(() {});
                  },
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const Key('taskPlanSave'),
                    onPressed: () {
                      setTaskDependencies(
                        task,
                        depends.text.split(RegExp(r'[,\s]+')).where((id) => id.isNotEmpty).toList(),
                      );
                      changed = true;
                      Navigator.pop(context);
                    },
                    child: const Text('完成'),
                  ),
                ),
              ],
            );
          },
        ),
      );
    },
  );
  assignee.dispose();
  comment.dispose();
  minutes.dispose();
  depends.dispose();
  return changed;
}
