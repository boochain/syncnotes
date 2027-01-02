import '../sync/models.dart';
import '../tasks/model.dart';
import 'dates.dart';
import 'model.dart';

/// Whether dragging this occurrence to another day can move the stored item:
/// a one-off calendar entry (no repeat, not a subscription billing series) or
/// a task with a due date.
bool canMoveOccurrence(Item? item) {
  if (item == null || item.lifecycle != Lifecycle.active) return false;
  if (TaskRecord.isTaskItem(item)) return TaskRecord.fromItem(item).dueAt != null;
  final entry = CalendarEntry.fromItem(item);
  if (entry == null || entry.startDate == null) return false;
  if (entry.role == CalendarRole.subscription) return false;
  if (entry.recur.freq != RecurFreq.none) return false;
  if (entry.count?.repeatYearly == true) return false;
  return true;
}

/// Payload changes that shift [item] by [deltaDays] calendar days, keeping
/// clock times (DST-safe) and the length of a multi-day entry. Null when the
/// item cannot move.
Map<String, dynamic>? movedPayload(Item item, int deltaDays) {
  if (deltaDays == 0 || !canMoveOccurrence(item)) return null;
  if (TaskRecord.isTaskItem(item)) {
    final task = TaskRecord.fromItem(item);
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
    task.dueAt = addDays(due, deltaDays).millisecondsSinceEpoch;
    if (task.startAt != null) {
      task.startAt = addDays(DateTime.fromMillisecondsSinceEpoch(task.startAt!), deltaDays).millisecondsSinceEpoch;
    }
    return task.toPayload();
  }
  final payload = Map<String, dynamic>.from(item.payload);
  final start = parseIsoDate(payload['start_date'] as String?);
  if (start == null) return null;
  payload['start_date'] = formatIsoDate(addDays(start, deltaDays));
  final end = parseIsoDate(payload['end_date'] as String?);
  if (end != null) payload['end_date'] = formatIsoDate(addDays(end, deltaDays));
  return payload;
}

/// Calendar days from one date to another.
int dayDelta(DateTime from, DateTime to) => daysBetween(dateOnly(from), dateOnly(to));
