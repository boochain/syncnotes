import '../calendar/model.dart';
import 'model.dart';

class TaskAssignee {
  const TaskAssignee({required this.name, this.id = ''});
  final String id;
  final String name;

  static TaskAssignee? fromJson(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) return TaskAssignee(name: raw.trim());
    if (raw is! Map) return null;
    final name = (raw['name'] ?? raw['title'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    return TaskAssignee(id: (raw['id'] ?? '').toString(), name: name);
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

class TaskComment {
  const TaskComment({required this.id, required this.text, required this.at, this.author = ''});
  final String id;
  final String author;
  final String text;
  final int at;

  static TaskComment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = (raw['text'] ?? '').toString().trim();
    if (text.isEmpty) return null;
    return TaskComment(
      id: (raw['id'] ?? '').toString(),
      author: (raw['author'] ?? '').toString(),
      text: text,
      at: (raw['at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'author': author, 'text': text, 'at': at};
}

class WorkLog {
  const WorkLog({required this.id, required this.minutes, required this.at, this.note = ''});
  final String id;
  final int minutes;
  final int at;
  final String note;

  static WorkLog? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final minutes = (raw['minutes'] as num?)?.toInt() ?? 0;
    if (minutes <= 0) return null;
    return WorkLog(
      id: (raw['id'] ?? '').toString(),
      minutes: minutes,
      at: (raw['at'] as num?)?.toInt() ?? 0,
      note: (raw['note'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'minutes': minutes, 'at': at, 'note': note};
}

class BurndownPoint {
  const BurndownPoint({required this.day, required this.openCount, required this.remainingMinutes});
  final DateTime day;
  final int openCount;
  final int remainingMinutes;
}

class GanttBar {
  const GanttBar({required this.id, required this.title, required this.start, required this.end, required this.done});
  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final bool done;

  /// 0–1 position inside [windowStart, windowEnd].
  double spanStart(DateTime windowStart, DateTime windowEnd) => _pos(start, windowStart, windowEnd);
  double spanEnd(DateTime windowStart, DateTime windowEnd) => _pos(end, windowStart, windowEnd);
}

double _pos(DateTime day, DateTime start, DateTime end) {
  final total = end.difference(start).inDays;
  if (total <= 0) return 0;
  return (day.difference(start).inDays / total).clamp(0.0, 1.0);
}

List<TaskAssignee> taskAssignees(TaskRecord task) => _list(task, 'assignees', TaskAssignee.fromJson);
List<TaskComment> taskComments(TaskRecord task) => _list(task, 'comments', TaskComment.fromJson);
List<WorkLog> taskWorkLogs(TaskRecord task) => _list(task, 'work_logs', WorkLog.fromJson);
List<String> taskDependencies(TaskRecord task) {
  final raw = task.extra['depends_on'];
  if (raw is! List) return const [];
  return [for (final id in raw) if (id is String && id.isNotEmpty) id];
}

RecurRule taskRecur(TaskRecord task) => RecurRule.fromJson(task.extra['recur']);

int workMinutes(TaskRecord task) => taskWorkLogs(task).fold(0, (sum, log) => sum + log.minutes);

void setTaskAssignees(TaskRecord task, List<TaskAssignee> people) {
  task.extra['assignees'] = [for (final p in people) p.toJson()];
}

void addTaskComment(TaskRecord task, TaskComment comment) {
  final next = [...taskComments(task), comment];
  task.extra['comments'] = [for (final c in next) c.toJson()];
}

void addWorkLog(TaskRecord task, WorkLog log) {
  final next = [...taskWorkLogs(task), log];
  task.extra['work_logs'] = [for (final c in next) c.toJson()];
}

void setTaskDependencies(TaskRecord task, List<String> ids) {
  task.extra['depends_on'] = ids;
}

void setTaskRecur(TaskRecord task, RecurRule rule) {
  task.extra['recur'] = rule.toJson();
}

/// True when [id] depends on [other] directly or through a chain.
bool dependencyCycle({
  required String id,
  required String other,
  required Map<String, List<String>> dependsOn,
}) {
  final seen = <String>{};
  var stack = <String>[other];
  while (stack.isNotEmpty) {
    final current = stack.removeLast();
    if (current == id) return true;
    if (!seen.add(current)) continue;
    stack.addAll(dependsOn[current] ?? const []);
  }
  return false;
}

List<GanttBar> ganttBars(Iterable<TaskRecord> tasks) {
  final bars = <GanttBar>[];
  for (final task in tasks) {
    if (task.isCancelled) continue;
    final startMs = task.startAt ?? task.dueAt ?? task.createdAt;
    final endMs = task.dueAt ?? task.startAt ?? task.createdAt;
    if (startMs <= 0 && endMs <= 0) continue;
    final start = DateTime.fromMillisecondsSinceEpoch(startMs > 0 ? startMs : endMs);
    final end = DateTime.fromMillisecondsSinceEpoch(endMs > 0 ? endMs : startMs);
    final from = DateTime(start.year, start.month, start.day);
    final to = DateTime(end.year, end.month, end.day);
    bars.add(GanttBar(
      id: task.id,
      title: task.title,
      start: to.isBefore(from) ? to : from,
      end: to.isBefore(from) ? from : to,
      done: task.isDone,
    ));
  }
  bars.sort((a, b) => a.start.compareTo(b.start));
  if (bars.isEmpty) return bars;
  return bars;
}

DateTime ganttWindowStart(List<GanttBar> bars, {DateTime? fallback}) {
  if (bars.isEmpty) return fallback ?? DateTime.now();
  return bars.map((b) => b.start).reduce((a, b) => a.isBefore(b) ? a : b);
}

DateTime ganttWindowEnd(List<GanttBar> bars, {DateTime? fallback}) {
  if (bars.isEmpty) return fallback ?? DateTime.now();
  return bars.map((b) => b.end).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// Keep one point per day. [openCount] is the number of tasks still open.
List<BurndownPoint> recordBurndown(
  List<BurndownPoint> history, {
  required DateTime day,
  required int openCount,
  required int remainingMinutes,
}) {
  final date = DateTime(day.year, day.month, day.day);
  final next = [
    for (final point in history)
      if (DateTime(point.day.year, point.day.month, point.day.day) != date) point,
    BurndownPoint(day: date, openCount: openCount, remainingMinutes: remainingMinutes),
  ]..sort((a, b) => a.day.compareTo(b.day));
  if (next.length > 180) return next.sublist(next.length - 180);
  return next;
}

List<T> _list<T>(TaskRecord task, String key, T? Function(Object? raw) parse) {
  final raw = task.extra[key];
  if (raw is! List) return const [];
  return [for (final item in raw) if (parse(item) != null) parse(item) as T];
}
