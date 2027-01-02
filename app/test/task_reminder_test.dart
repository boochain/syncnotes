import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/reminders.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/tasks/model.dart';

Item _taskItem(TaskRecord t) => Item(id: t.id, type: 'task', revision: 1, payload: t.toPayload());

void main() {
  test('a task reminder fires the chosen offset before a timed due', () {
    final due = DateTime(2026, 12, 10, 15, 0);
    final t = TaskRecord(id: 't', title: '交稿', dueAt: due.millisecondsSinceEpoch, allDay: false);
    setTaskReminderMinutes(t, 30);
    final plan = planReminders(items: [_taskItem(t)], now: DateTime(2026, 12, 10, 9));
    expect(plan.single.fireAt, DateTime(2026, 12, 10, 14, 30));
    expect(plan.single.body, '30 分钟后截止');
  });

  test('all-day tasks count from 09:00; done tasks and tasks without a reminder stay quiet', () {
    final day = DateTime(2026, 12, 12);
    final allDay = TaskRecord(id: 'a', title: '缴费', dueAt: day.millisecondsSinceEpoch);
    setTaskReminderMinutes(allDay, 1440);
    final done = TaskRecord(id: 'd', title: '已做', dueAt: DateTime(2026, 12, 13).millisecondsSinceEpoch, status: TaskStatus.done);
    setTaskReminderMinutes(done, 0);
    final none = TaskRecord(id: 'n', title: '没设提醒', dueAt: DateTime(2026, 12, 13).millisecondsSinceEpoch);
    final plan = planReminders(items: [_taskItem(allDay), _taskItem(done), _taskItem(none)], now: DateTime(2026, 12, 10));
    expect(plan, hasLength(1));
    expect(plan.single.fireAt, DateTime(2026, 12, 11, 9));
  });

  test('the offset round-trips through the payload', () {
    final t = TaskRecord(id: 't', dueAt: 1);
    setTaskReminderMinutes(t, 10);
    final back = TaskRecord.fromPayload(id: 't', payload: t.toPayload());
    expect(taskReminderMinutes(back), 10);
    setTaskReminderMinutes(back, null);
    expect(taskReminderMinutes(back), isNull);
  });
}
