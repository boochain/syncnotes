import '../l10n/strings.dart';
import 'model.dart';

/// Local calendar day (year, month, day) in the device time zone.
DateTime localDay(DateTime t) => DateTime(t.year, t.month, t.day);

DateTime? localDayFromMillis(int? ms, {required bool allDay}) {
  if (ms == null) return null;
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return allDay ? localDay(t) : t;
}

/// For all-day tasks, overdue is decided on the local calendar date, not the clock time.
bool isOverdue(TaskRecord task, DateTime now) {
  if (!task.isOpen || task.dueAt == null) return false;
  if (task.allDay) {
    return localDay(now).isAfter(localDay(DateTime.fromMillisecondsSinceEpoch(task.dueAt!)));
  }
  return now.isAfter(DateTime.fromMillisecondsSinceEpoch(task.dueAt!));
}

bool isDueOnDay(TaskRecord task, DateTime day) {
  if (task.dueAt == null) return false;
  final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
  return localDay(due) == localDay(day);
}

/// Start of the local day / end of the local day for remaining-time math.
DateTime effectiveStart(TaskRecord task) {
  final t = DateTime.fromMillisecondsSinceEpoch(task.startAt ?? task.dueAt ?? 0);
  return task.allDay ? localDay(t) : t;
}

DateTime effectiveDue(TaskRecord task) {
  final t = DateTime.fromMillisecondsSinceEpoch(task.dueAt ?? 0);
  if (task.allDay) {
    return DateTime(t.year, t.month, t.day, 23, 59, 59, 999);
  }
  return t;
}

bool hasStarted(TaskRecord task, DateTime now) {
  if (task.startAt == null) return false;
  final start = DateTime.fromMillisecondsSinceEpoch(task.startAt!);
  if (task.allDay) return !localDay(now).isBefore(localDay(start));
  return !now.isBefore(start);
}

bool hasEnded(TaskRecord task, DateTime now) {
  if (task.dueAt == null) return false;
  if (task.allDay) {
    return localDay(now).isAfter(localDay(DateTime.fromMillisecondsSinceEpoch(task.dueAt!)));
  }
  return now.isAfter(DateTime.fromMillisecondsSinceEpoch(task.dueAt!));
}

/// True when the task has started and has not yet passed its due date (or has no due date).
bool isUnderway(TaskRecord task, DateTime now) => hasStarted(task, now) && !hasEnded(task, now);

int taskDepth(String id, Map<String, TaskRecord> byId) {
  var depth = 0;
  var cur = byId[id]?.parentId;
  final seen = <String>{};
  while (cur != null && seen.add(cur)) {
    depth++;
    cur = byId[cur]?.parentId;
  }
  return depth;
}

/// Progress in 0–1. Recurses through linked subtasks, capped at 5 levels and
/// guarded against cyclic links so malformed sync payloads can never overflow.
double taskProgress(String id, Map<String, TaskRecord> byId, {int depth = 0, Set<String>? visiting}) {
  if (depth > 5) return 0;
  final path = visiting ?? <String>{};
  if (!path.add(id)) return 0;
  try {
    final task = byId[id];
    if (task == null) return 0;
    if (task.status == TaskStatus.done) return 1;
    if (task.status == TaskStatus.cancelled) return 0;
    if (task.progressMode == ProgressMode.manual) return task.manualRatio;
    return _composedProgress(task, byId, depth, path);
  } finally {
    path.remove(id);
  }
}

double _composedProgress(TaskRecord task, Map<String, TaskRecord> byId, int depth, Set<String> visiting) {
  final entries = _contributors(task, byId, depth: depth, visiting: visiting);
  var nume = 0.0;
  var deno = 0.0;
  for (final (weight, ratio, skip) in entries) {
    if (skip) continue;
    deno += weight;
    nume += ratio * weight;
  }
  if (deno <= 0) {
    return task.status == TaskStatus.done ? 1 : 0;
  }
  return (nume / deno).clamp(0.0, 1.0);
}

/// Each contributor is (weight, ratio, skipFromDenominator).
List<(double, double, bool)> _contributors(
  TaskRecord task,
  Map<String, TaskRecord> byId, {
  int depth = 0,
  Set<String>? visiting,
}) {
  final equal = task.progressMode == ProgressMode.equal;
  final out = <(double, double, bool)>[];
  final linked = <String>{};
  for (final item in task.items) {
    final weight = equal ? 1.0 : (item.weight <= 0 ? 0.0 : item.weight);
    if (item.kind == ProgressItemKind.subtask && item.subtaskId != null) {
      linked.add(item.subtaskId!);
      final child = byId[item.subtaskId!];
      if (child == null) {
        out.add((weight, 0, false));
        continue;
      }
      if (child.status == TaskStatus.cancelled) {
        out.add((weight, 0, true));
        continue;
      }
      out.add((weight, taskProgress(child.id, byId, depth: depth + 1, visiting: visiting), false));
      continue;
    }
    if (item.kind == ProgressItemKind.percent) {
      out.add((weight, item.ratio, false));
    } else {
      out.add((weight, item.done ? 1.0 : 0.0, false));
    }
  }
  // Subtasks not listed in progress_items still count with weight 1.
  for (final child in byId.values) {
    if (child.parentId != task.id) continue;
    if (linked.contains(child.id)) continue;
    if (child.status == TaskStatus.cancelled) continue;
    out.add((1, taskProgress(child.id, byId, depth: depth + 1, visiting: visiting), false));
  }
  return out;
}

/// True when every counted contributor is complete (ratio >= 1).
bool allContributorsComplete(TaskRecord task, Map<String, TaskRecord> byId) {
  final entries = _contributors(task, byId, visiting: {task.id});
  final counted = entries.where((e) => !e.$3).toList();
  if (counted.isEmpty) return false;
  return counted.every((e) => e.$2 >= 1);
}

TaskHealth taskHealth(String id, Map<String, TaskRecord> byId, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  final task = byId[id];
  if (task == null) return TaskHealth.notStarted;
  if (task.status == TaskStatus.done) return TaskHealth.done;
  if (task.status == TaskStatus.cancelled) return TaskHealth.cancelled;
  if (isOverdue(task, clock)) return TaskHealth.overdue;
  if (_isAtRisk(task, byId, clock)) return TaskHealth.atRisk;
  final progress = taskProgress(id, byId);
  if (progress == 0 && task.status != TaskStatus.inProgress && !hasStarted(task, clock)) {
    return TaskHealth.notStarted;
  }
  if (task.startAt != null && task.dueAt != null && !isOverdue(task, clock)) {
    final expected = _linearExpected(task, clock);
    if (expected != null && progress >= expected - 0.25) {
      return TaskHealth.onTrack;
    }
  }
  return TaskHealth.inProgress;
}

bool _isAtRisk(TaskRecord task, Map<String, TaskRecord> byId, DateTime now) {
  if (!task.isOpen) return false;
  if (isOverdue(task, now)) return true;
  final progress = taskProgress(task.id, byId);
  if (task.dueAt != null) {
    final due = effectiveDue(task);
    final hours = due.difference(now).inMinutes / 60.0;
    if (hours >= 0 && hours <= 48 && progress < 0.70) return true;
  }
  final expected = _linearExpected(task, now);
  if (expected != null && progress < expected - 0.25) return true;
  if (hasStarted(task, now) && task.dueAt != null && progress == 0) {
    final due = effectiveDue(task);
    if (due.difference(now).inDays <= 7 && !due.isBefore(now)) return true;
  }
  return false;
}

/// Linear expected progress from start to due, or null if the window is missing / invalid.
double? _linearExpected(TaskRecord task, DateTime now) {
  if (task.startAt == null || task.dueAt == null) return null;
  final start = effectiveStart(task);
  final due = effectiveDue(task);
  final total = due.difference(start).inMilliseconds;
  if (total <= 0) return null;
  final elapsed = now.difference(start).inMilliseconds;
  return (elapsed / total).clamp(0.0, 1.0);
}

/// Date constraint warnings (never block a save).
List<String> dateWarnings(TaskRecord task, Map<String, TaskRecord> byId) {
  final out = <String>[];
  if (task.startAt != null && task.dueAt != null && task.startAt! > task.dueAt!) {
    out.add(tr('开始时间晚于截止时间', 'Start time is after due time'));
  }
  final parent = task.parentId == null ? null : byId[task.parentId!];
  if (parent != null) {
    if (parent.startAt != null && task.startAt != null && task.startAt! < parent.startAt!) {
      out.add(tr('开始时间早于父任务', 'Start time is before parent task'));
    }
    if (parent.dueAt != null && task.dueAt != null && task.dueAt! > parent.dueAt!) {
      out.add(tr('截止时间晚于父任务', 'Due time is after parent task'));
    }
  }
  return out;
}

/// Payload patches that should be applied after a toggle (auto-complete parent / children).
List<(String id, Map<String, dynamic> payload)> autoCompletePatches({
  required String changedId,
  required Map<String, TaskRecord> byId,
  required DateTime now,
}) {
  final patches = <(String, Map<String, dynamic>)>[];
  final changed = byId[changedId];
  if (changed == null) return patches;

  if (changed.status == TaskStatus.done && changed.autoCompleteChildren) {
    void walk(String parentId) {
      for (final child in byId.values) {
        if (child.parentId != parentId) continue;
        if (child.status == TaskStatus.cancelled) continue;
        if (child.status != TaskStatus.done) {
          child.status = TaskStatus.done;
          child.completedAt ??= now.millisecondsSinceEpoch;
          patches.add((child.id, child.toPayload()));
        }
        walk(child.id);
      }
    }

    walk(changed.id);
  }

  var cur = changed.parentId;
  final seen = <String>{};
  while (cur != null && seen.add(cur)) {
    final parent = byId[cur];
    if (parent == null) break;
    if (parent.autoCompleteParent && parent.isOpen && allContributorsComplete(parent, byId)) {
      parent.status = TaskStatus.done;
      parent.completedAt ??= now.millisecondsSinceEpoch;
      patches.add((parent.id, parent.toPayload()));
    }
    cur = parent.parentId;
  }
  return patches;
}
