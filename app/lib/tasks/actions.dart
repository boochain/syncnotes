import '../editor/block.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
import 'lists.dart';
import 'model.dart';
import 'plan.dart';
import 'progress.dart';

Map<String, TaskRecord> taskIndex(Map<String, Item> items) => {
      for (final t in tasksFromItems(items)) t.id: t,
    };

int overdueCount(Map<String, Item> items, {DateTime? now}) {
  final byId = taskIndex(items);
  final clock = now ?? DateTime.now();
  var n = 0;
  for (final t in byId.values) {
    if (isOverdue(t, clock)) n++;
  }
  return n;
}

List<Item> linkedTodoBlocks(Map<String, Item> items, String taskId) {
  return [
    for (final item in items.values)
      if (item.lifecycle == Lifecycle.active &&
          item.type == 'block' &&
          blockTypeFrom((item.payload['block_type'] ?? item.payload['type']) as String?) == BlockType.todo &&
          item.payload['task_id'] == taskId)
        item,
  ];
}

Future<void> saveTask(SyncController sync, TaskRecord task, {bool flush = true}) {
  return sync.enqueueUpdate(task.id, payload: task.toPayload(), mergePayload: true, flush: flush);
}

Future<void> applyTaskStatus(
  SyncController sync,
  String id,
  TaskStatus status, {
  DateTime? now,
}) async {
  final clock = now ?? DateTime.now();
  final byId = taskIndex(sync.items);
  final task = byId[id];
  if (task == null) return;
  if (status == TaskStatus.done && rollRecurringTask(task, clock)) {
    // A repeating task moves to its next date and stays open; its linked
    // to-do blocks stay unchecked for the next round.
    await saveTask(sync, task, flush: false);
    await syncLinkedTodoBlocks(sync, id, checked: false, flush: false);
    await sync.syncNow();
    return;
  }
  task.status = status;
  if (status == TaskStatus.done) {
    task.completedAt ??= clock.millisecondsSinceEpoch;
  } else if (status != TaskStatus.cancelled) {
    task.completedAt = null;
  }
  await saveTask(sync, task, flush: false);
  final patches = autoCompletePatches(changedId: id, byId: byId, now: clock);
  for (var i = 0; i < patches.length; i++) {
    final (pid, payload) = patches[i];
    await sync.enqueueUpdate(pid, payload: payload, flush: false);
  }
  await syncLinkedTodoBlocks(sync, id, checked: status == TaskStatus.done, flush: false);
  for (final patch in patches) {
    await syncLinkedTodoBlocks(sync, patch.$1, checked: true, flush: false);
  }
  await sync.syncNow();
}

Future<void> syncLinkedTodoBlocks(
  SyncController sync,
  String taskId, {
  required bool checked,
  bool flush = true,
}) async {
  final blocks = linkedTodoBlocks(sync.items, taskId);
  for (var i = 0; i < blocks.length; i++) {
    final block = blocks[i];
    if (block.payload['checked'] == checked) continue;
    await sync.enqueueUpdate(
      block.id,
      payload: {'checked': checked},
      flush: flush && i == blocks.length - 1,
    );
  }
  if (flush && blocks.isEmpty) {
    await sync.syncNow();
  }
}

/// Checking or unchecking a page to-do block that is linked to a dashboard task.
Future<void> applyTodoBlockChecked(SyncController sync, String blockId, bool checked) async {
  final block = sync.items[blockId];
  if (block == null) return;
  final taskId = block.payload['task_id'] as String?;
  await sync.enqueueUpdate(blockId, payload: {'checked': checked}, flush: taskId == null);
  if (taskId == null || sync.items[taskId] == null) return;
  await applyTaskStatus(sync, taskId, checked ? TaskStatus.done : TaskStatus.todo);
}

Future<Item> trackBlockAsTask(
  SyncController sync, {
  required String blockId,
  required String title,
  bool checked = false,
}) async {
  final block = sync.items[blockId];
  final existing = block?.payload['task_id'] as String?;
  final existingItem = existing == null ? null : sync.items[existing];
  if (existingItem != null && existingItem.lifecycle == Lifecycle.active) {
    return existingItem;
  }
  final task = await sync.createTask(title: title.isEmpty ? '未命名任务' : title, sourceBlockId: blockId);
  await sync.enqueueUpdate(blockId, payload: {'task_id': task.id, if (checked) 'checked': true}, flush: false);
  if (checked) {
    await applyTaskStatus(sync, task.id, TaskStatus.done);
  } else {
    await sync.syncNow();
  }
  return sync.items[task.id] ?? task;
}

List<TaskRecord> childrenOf(String parentId, Map<String, TaskRecord> byId) {
  final list = [for (final t in byId.values) if (t.parentId == parentId) t];
  list.sort((a, b) => compareTasks(a, b, sort: TaskSort.created, byId: byId));
  return list;
}
