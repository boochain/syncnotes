import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/tasks/lists.dart';
import 'package:syncnotes/tasks/model.dart';

TaskRecord make({
  required String id,
  TaskStatus status = TaskStatus.todo,
  int? dueAt,
  int? startAt,
  int? completedAt,
  bool flagged = false,
  bool milestone = false,
  bool allDay = true,
  ProgressMode mode = ProgressMode.weighted,
  double manual = 0,
}) =>
    TaskRecord(
      id: id,
      title: id,
      status: status,
      dueAt: dueAt,
      startAt: startAt,
      completedAt: completedAt,
      flagged: flagged,
      milestone: milestone,
      allDay: allDay,
      progressMode: mode,
      manualProgress: manual,
    );

void main() {
  final now = DateTime(2026, 12, 4, 15, 0); // Friday
  int day(int d) => DateTime(2026, 12, d).millisecondsSinceEpoch;

  test('smart lists: today includes due, flagged, underway and overdue', () {
    final byId = {
      'due': make(id: 'due', dueAt: day(4)),
      'flag': make(id: 'flag', flagged: true, dueAt: day(10)),
      'late': make(id: 'late', dueAt: day(3)),
      'run': make(id: 'run', startAt: day(3), dueAt: day(6)),
      'later': make(id: 'later', dueAt: day(8)),
      'done': make(id: 'done', status: TaskStatus.done, dueAt: day(4), completedAt: day(4)),
    };
    bool has(SmartList list, String id) =>
        selectTasks(byId: byId, list: list, now: now).any((t) => t.id == id);

    expect(has(SmartList.today, 'due'), isTrue);
    expect(has(SmartList.today, 'flag'), isTrue);
    expect(has(SmartList.today, 'late'), isTrue);
    expect(has(SmartList.today, 'run'), isTrue);
    expect(has(SmartList.today, 'later'), isFalse);
    expect(has(SmartList.today, 'done'), isFalse);

    expect(has(SmartList.upcoming, 'later'), isTrue);
    expect(has(SmartList.upcoming, 'due'), isFalse);
    expect(has(SmartList.overdue, 'late'), isTrue);
    expect(has(SmartList.done, 'done'), isTrue);
    expect(has(SmartList.incomplete, 'due'), isTrue);
    expect(has(SmartList.incomplete, 'done'), isFalse);
  });

  test('overview cards and overall progress', () {
    final byId = {
      'late': make(id: 'late', dueAt: day(3)),
      'today': make(id: 'today', dueAt: day(4)),
      'done': make(id: 'done', status: TaskStatus.done, completedAt: day(4)),
    };
    final c = overviewCounts(byId, now: now);
    expect(c.overdue, 1);
    expect(c.today, 2); // late + today (overdue is included in today)
    expect(c.completedThisWeek, 1);
    expect(c.doneCount, 1);
    expect(c.openCount, 2);
    expect(c.totalActive, 3);
  });

  test('sort puts incomplete first, then importance or due date', () {
    final byId = {
      'low': make(id: 'low')..importance = TaskImportance.low,
      'urg': make(id: 'urg')..importance = TaskImportance.urgent,
      'done': make(id: 'done', status: TaskStatus.done)..importance = TaskImportance.urgent,
    };
    final rows = selectTasks(byId: byId, list: SmartList.overview, sort: TaskSort.importance, now: now);
    expect(rows.map((t) => t.id).toList(), ['urg', 'low', 'done']);
  });

  test('payload round-trip keeps unknown keys and writes done/completed together', () {
    final raw = TaskRecord.fromPayload(
      id: 'x',
      payload: {
        'title': '写报告',
        'status': 'in_progress',
        'priority': 3,
        'custom': 9,
        'progress_mode': 'manual',
        'manual_progress': 80,
      },
    );
    expect(raw.importance, TaskImportance.high);
    expect(raw.manualRatio, 0.8);
    final payload = raw.toPayload();
    expect(payload['custom'], 9);
    expect(payload['is_task'], isTrue);
    expect(payload['priority'], 3);
    expect(payload['done'], isFalse);
    raw.status = TaskStatus.done;
    expect(raw.toPayload()['done'], isTrue);
    expect(raw.toPayload()['completed'], isTrue);
  });
}
