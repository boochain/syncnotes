import '../sync/models.dart';
import '../tasks/model.dart';
import 'dates.dart';
import 'model.dart';

/// Text a home-screen or desktop widget can show. No system calendar access.
class WidgetSnapshot {
  const WidgetSnapshot({required this.lines});
  final List<String> lines;

  String get text => lines.isEmpty ? '今天没有待办' : lines.join('\n');
}

WidgetSnapshot buildWidgetSnapshot({
  required Iterable<Item> items,
  DateTime? now,
  int limit = 6,
}) {
  final today = now ?? DateTime.now();
  final day = DateTime(today.year, today.month, today.day);
  final lines = <String>[];
  for (final item in items) {
    if (item.lifecycle != Lifecycle.active) continue;
    if (item.type == 'task') {
      final task = TaskRecord.fromItem(item);
      if (!task.isOpen) continue;
      final due = task.dueAt;
      if (due == null) continue;
      final dueDay = DateTime.fromMillisecondsSinceEpoch(due);
      if (DateTime(dueDay.year, dueDay.month, dueDay.day).isAfter(addDays(day, 1))) continue;
      lines.add(dueDay.isBefore(day) ? '逾期 ${task.title}' : '任务 ${task.title}');
    } else if (item.type == 'calendar') {
      final entry = CalendarEntry.fromItem(item);
      if (entry == null || entry.startDate == null) continue;
      final start = entry.startDate!;
      if (start.year == day.year && start.month == day.month && start.day == day.day) {
        lines.add('${calendarRoleLabel(entry.role)} ${entry.title}');
      }
    }
    if (lines.length >= limit) break;
  }
  return WidgetSnapshot(lines: lines);
}
