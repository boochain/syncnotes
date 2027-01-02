import '../calendar/dates.dart';
import '../l10n/strings.dart';
import 'model.dart';
import 'progress.dart';

enum TaskSort { importance, due, title, created }

String taskSortLabel(TaskSort s) => switch (s) {
      TaskSort.importance => tr('重要程度', 'Importance'),
      TaskSort.due => tr('截止时间', 'Due date'),
      TaskSort.title => tr('标题', 'Title'),
      TaskSort.created => tr('创建时间', 'Created'),
    };

class OverviewCounts {
  const OverviewCounts({
    required this.overdue,
    required this.today,
    required this.inProgress,
    required this.atRisk,
    required this.completedThisWeek,
    required this.overallProgress,
    required this.openCount,
    required this.doneCount,
    required this.totalActive,
  });

  final int overdue;
  final int today;
  final int inProgress;
  final int atRisk;
  final int completedThisWeek;
  final double overallProgress;
  final int openCount;
  final int doneCount;
  final int totalActive;
}

DateTime weekStartMonday(DateTime now) {
  final day = DateTime(now.year, now.month, now.day);
  final fromMonday = (day.weekday + 6) % 7; // Mon=0
  return addDays(day, -fromMonday);
}

bool inCurrentWeek(int? millis, DateTime now) {
  if (millis == null) return false;
  final t = DateTime.fromMillisecondsSinceEpoch(millis);
  final start = weekStartMonday(now);
  final end = addDays(start, 7);
  return !t.isBefore(start) && t.isBefore(end);
}

OverviewCounts overviewCounts(Map<String, TaskRecord> byId, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  var overdue = 0, today = 0, inProgress = 0, atRisk = 0, weekDone = 0;
  var open = 0, done = 0, active = 0;
  var progressSum = 0.0;
  var progressN = 0;
  for (final task in byId.values) {
    if (task.isCancelled) continue;
    active++;
    final progress = taskProgress(task.id, byId);
    progressSum += progress;
    progressN++;
    final health = taskHealth(task.id, byId, now: clock);
    if (task.isDone) {
      done++;
      if (inCurrentWeek(task.completedAt ?? task.dueAt, clock)) weekDone++;
      continue;
    }
    open++;
    if (health == TaskHealth.overdue || isOverdue(task, clock)) overdue++;
    if (_inToday(task, byId, clock)) today++;
    if (task.status == TaskStatus.inProgress || health == TaskHealth.inProgress) inProgress++;
    if (health == TaskHealth.atRisk) atRisk++;
  }
  return OverviewCounts(
    overdue: overdue,
    today: today,
    inProgress: inProgress,
    atRisk: atRisk,
    completedThisWeek: weekDone,
    overallProgress: progressN == 0 ? 0 : progressSum / progressN,
    openCount: open,
    doneCount: done,
    totalActive: active,
  );
}

bool _inToday(TaskRecord task, Map<String, TaskRecord> byId, DateTime now) {
  if (!task.isOpen) return false;
  if (isOverdue(task, now)) return true;
  if (task.flagged) return true;
  if (isDueOnDay(task, now)) return true;
  if (isUnderway(task, now)) return true;
  return false;
}

bool _inUpcoming(TaskRecord task, DateTime now) {
  if (!task.isOpen || task.dueAt == null) return false;
  if (isDueOnDay(task, now) || isOverdue(task, now)) return false;
  final dueDay = localDay(DateTime.fromMillisecondsSinceEpoch(task.dueAt!));
  final today = localDay(now);
  final last = addDays(today, 7);
  return dueDay.isAfter(today) && !dueDay.isAfter(last);
}

bool matchesSmartList(TaskRecord task, SmartList list, Map<String, TaskRecord> byId, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  final health = taskHealth(task.id, byId, now: clock);
  return switch (list) {
    SmartList.overview => true,
    SmartList.today => _inToday(task, byId, clock),
    SmartList.upcoming => _inUpcoming(task, clock),
    SmartList.overdue => isOverdue(task, clock),
    SmartList.inProgress => task.isOpen && (task.status == TaskStatus.inProgress || health == TaskHealth.inProgress),
    SmartList.atRisk => health == TaskHealth.atRisk,
    SmartList.incomplete => task.isOpen,
    SmartList.done => task.isDone,
    SmartList.milestone => task.milestone && !task.isCancelled,
  };
}

/// Tags in use across active (non-cancelled) tasks, most used first.
List<(String, int)> allTaskTags(Iterable<TaskRecord> tasks) {
  final counts = <String, int>{};
  final names = <String, String>{};
  for (final task in tasks) {
    if (task.isCancelled) continue;
    for (final tag in taskTags(task)) {
      final key = tag.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
      names.putIfAbsent(key, () => tag);
    }
  }
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : names[a]!.compareTo(names[b]!);
    });
  return [for (final k in keys) (names[k]!, counts[k]!)];
}

List<TaskRecord> selectTasks({
  required Map<String, TaskRecord> byId,
  required SmartList list,
  TaskSort sort = TaskSort.importance,
  String query = '',
  String? tag,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final q = query.trim().toLowerCase();
  final wantTag = tag?.trim().toLowerCase();
  final result = [
    for (final task in byId.values)
      if (matchesSmartList(task, list, byId, now: clock))
        if (wantTag == null ||
            wantTag.isEmpty ||
            taskTags(task).any((t) => t.toLowerCase() == wantTag))
          if (q.isEmpty ||
              task.title.toLowerCase().contains(q) ||
              task.notes.toLowerCase().contains(q) ||
              taskTags(task).any((t) => t.toLowerCase().contains(q)))
            task,
  ];
  result.sort((a, b) => compareTasks(a, b, sort: sort, byId: byId, now: clock));
  return result;
}

int compareTasks(TaskRecord a, TaskRecord b, {required TaskSort sort, required Map<String, TaskRecord> byId, DateTime? now}) {
  // Incomplete first, done next, cancelled last.
  final doneCmp = _rank(a).compareTo(_rank(b));
  if (doneCmp != 0) return doneCmp;
  switch (sort) {
    case TaskSort.importance:
      final p = b.importance.index.compareTo(a.importance.index);
      if (p != 0) return p;
      final d = _dueRank(a).compareTo(_dueRank(b));
      if (d != 0) return d;
    case TaskSort.due:
      final d = _dueRank(a).compareTo(_dueRank(b));
      if (d != 0) return d;
      final p = b.importance.index.compareTo(a.importance.index);
      if (p != 0) return p;
    case TaskSort.title:
      final t = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      if (t != 0) return t;
    case TaskSort.created:
      final c = a.createdAt.compareTo(b.createdAt);
      if (c != 0) return c;
  }
  if (a.createdAt != b.createdAt) return a.createdAt.compareTo(b.createdAt);
  return a.id.compareTo(b.id);
}

int _rank(TaskRecord t) {
  if (t.isOpen) return 0;
  if (t.isDone) return 1;
  return 2;
}

/// Tasks without a due date sort after dated ones. The sentinel must fit in
/// JavaScript's 53-bit safe integer so `flutter build web --wasm` can compile.
const int _noDueDateRank = 0x1fffffffffffff;

int _dueRank(TaskRecord t) => t.dueAt ?? _noDueDateRank;
