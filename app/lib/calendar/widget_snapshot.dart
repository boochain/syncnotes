import '../sync/models.dart';
import '../tasks/model.dart';
import 'dates.dart';
import 'model.dart';
import 'occurrences.dart';

/// Text a home-screen or desktop widget can show. No system calendar access.
class WidgetSnapshot {
  const WidgetSnapshot({required this.lines});
  final List<String> lines;

  String get text => lines.isEmpty ? '今天没有待办' : lines.join('\n');
}

/// Overdue tasks first, then today's tasks and calendar occurrences, then
/// tasks due tomorrow. Calendar entries go through the same occurrence
/// expansion as the calendar page, so yearly birthdays, lunar dates,
/// renewals and multi-day events that started earlier all show up.
WidgetSnapshot buildWidgetSnapshot({
  required Iterable<Item> items,
  DateTime? now,
  int limit = 6,
}) {
  final today = now ?? DateTime.now();
  final day = dateOnly(today);
  final tomorrow = addDays(day, 1);
  final overdue = <(int, String)>[];
  final dueToday = <(int, String)>[];
  final dueTomorrow = <(int, String)>[];
  final list = items.toList(growable: false);
  for (final item in list) {
    if (item.lifecycle != Lifecycle.active || !TaskRecord.isTaskItem(item)) continue;
    final task = TaskRecord.fromItem(item);
    final due = task.dueAt;
    if (!task.isOpen || due == null) continue;
    final dueDay = dateOnly(DateTime.fromMillisecondsSinceEpoch(due));
    final title = task.title.trim().isEmpty ? '未命名任务' : task.title.trim();
    if (dueDay.isBefore(day)) {
      overdue.add((due, '逾期 $title'));
    } else if (dueDay == day) {
      dueToday.add((due, '任务 $title'));
    } else if (dueDay == tomorrow) {
      dueTomorrow.add((due, '明天 $title'));
    }
  }
  int byTime((int, String) a, (int, String) b) => a.$1.compareTo(b.$1);
  overdue.sort(byTime);
  dueToday.sort(byTime);
  dueTomorrow.sort(byTime);
  final calendar = occurrencesOnDay(items: list, day: day, today: today, includeTasks: false)
      .map((o) {
        final role = o.role;
        final label = role == null ? '日程' : calendarRoleLabel(role);
        final time = o.allDay || o.startTime == null ? '' : ' ${o.startTime}';
        return '$label$time ${o.title}';
      });
  final lines = [
    for (final e in overdue) e.$2,
    for (final e in dueToday) e.$2,
    ...calendar,
    for (final e in dueTomorrow) e.$2,
  ];
  return WidgetSnapshot(lines: lines.take(limit).toList(growable: false));
}
