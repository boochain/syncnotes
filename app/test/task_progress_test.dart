import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/tasks/progress.dart';

TaskRecord t({
  required String id,
  String? parentId,
  TaskStatus status = TaskStatus.todo,
  ProgressMode mode = ProgressMode.weighted,
  double manual = 0,
  List<ProgressItem>? items,
  int? startAt,
  int? dueAt,
  bool allDay = true,
  bool autoParent = true,
  bool autoChildren = false,
}) =>
    TaskRecord(
      id: id,
      parentId: parentId,
      title: id,
      status: status,
      progressMode: mode,
      manualProgress: manual,
      items: items,
      startAt: startAt,
      dueAt: dueAt,
      allDay: allDay,
      autoCompleteParent: autoParent,
      autoCompleteChildren: autoChildren,
    );

void main() {
  final noon = DateTime(2026, 12, 4, 12, 0); // Friday

  test('weighted and equal progress, cancelled children drop out of the denominator', () {
    final byId = {
      'p': t(
        id: 'p',
        items: [
          ProgressItem(id: 'a', title: 'A', weight: 1, done: true),
          ProgressItem(id: 'b', title: 'B', weight: 3, done: false),
          ProgressItem(id: 'c', title: 'C', weight: 1, kind: ProgressItemKind.subtask, subtaskId: 's'),
        ],
      ),
      's': t(id: 's', parentId: 'p', status: TaskStatus.cancelled),
    };
    // cancelled subtask excluded; A=1*1, B=0*3, denom=4 → 0.25
    expect(taskProgress('p', byId), 0.25);

    byId['p']!.progressMode = ProgressMode.equal;
    // A=1, B=0, C skipped, denom=2 → 0.5
    expect(taskProgress('p', byId), 0.5);
  });

  test('manual progress ignores items; done tasks are 100%', () {
    final byId = {
      'm': t(id: 'm', mode: ProgressMode.manual, manual: 0.4, items: [
        ProgressItem(id: 'a', done: true, weight: 10),
      ]),
      'd': t(id: 'd', status: TaskStatus.done, items: [ProgressItem(id: 'a', done: false)]),
    };
    expect(taskProgress('m', byId), 0.4);
    expect(taskProgress('d', byId), 1);
  });

  test('unlisted subtasks count with weight 1 and roll their own progress', () {
    final byId = {
      'p': t(id: 'p'),
      'c': t(id: 'c', parentId: 'p', mode: ProgressMode.manual, manual: 0.5),
    };
    expect(taskProgress('p', byId), 0.5);
  });

  test('all-day overdue is by local date, not clock time', () {
    final dueToday = DateTime(2026, 12, 4).millisecondsSinceEpoch;
    final dueYesterday = DateTime(2026, 12, 3).millisecondsSinceEpoch;
    final open = t(id: 'a', dueAt: dueToday);
    final late = t(id: 'b', dueAt: dueYesterday);
    expect(isOverdue(open, noon), isFalse);
    expect(isOverdue(late, noon), isTrue);
  });

  test('health: overdue, at-risk, on-track, not started', () {
    final start = DateTime(2026, 12, 1).millisecondsSinceEpoch;
    final due = DateTime(2026, 12, 8).millisecondsSinceEpoch; // 7-day window, Friday is day 3/7 ≈ 0.57 expected
    final behind = t(id: 'r', startAt: start, dueAt: due, mode: ProgressMode.manual, manual: 0.1);
    final ok = t(id: 'o', startAt: start, dueAt: due, mode: ProgressMode.manual, manual: 0.6);
    final late = t(id: 'l', dueAt: DateTime(2026, 12, 3).millisecondsSinceEpoch);
    final fresh = t(id: 'n');
    final byId = {for (final x in [behind, ok, late, fresh]) x.id: x};
    expect(taskHealth('l', byId, now: noon), TaskHealth.overdue);
    expect(taskHealth('r', byId, now: noon), TaskHealth.atRisk);
    expect(taskHealth('o', byId, now: noon), TaskHealth.onTrack);
    expect(taskHealth('n', byId, now: noon), TaskHealth.notStarted);
  });

  test('at risk when due within 48 hours and progress is under 70%', () {
    final dueSoon = DateTime(2026, 12, 5, 12).millisecondsSinceEpoch; // 24h later, not all-day
    final task = t(id: 's', dueAt: dueSoon, allDay: false, mode: ProgressMode.manual, manual: 0.2);
    expect(taskHealth('s', {task.id: task}, now: noon), TaskHealth.atRisk);
  });

  test('auto-complete parent and optional child cascade', () {
    final now = DateTime(2026, 12, 4);
    final parent = t(id: 'p', autoParent: true, autoChildren: true, items: [
      ProgressItem(id: 'link', kind: ProgressItemKind.subtask, subtaskId: 'c1', weight: 1),
    ]);
    final c1 = t(id: 'c1', parentId: 'p', status: TaskStatus.done, autoChildren: false);
    final c2 = t(id: 'c2', parentId: 'c1');
    final byId = {'p': parent, 'c1': c1, 'c2': c2};
    // c1 done but unlisted? c2 is child of c1, parent p only has c1 in items and c1 is done.
    expect(allContributorsComplete(parent, byId), isTrue);
    final up = autoCompletePatches(changedId: 'c1', byId: byId, now: now);
    expect(up.map((e) => e.$1), contains('p'));

    // completing parent with reverse cascade marks open descendants
    parent.status = TaskStatus.done;
    c1.status = TaskStatus.done;
    c2.status = TaskStatus.todo;
    final down = autoCompletePatches(changedId: 'p', byId: byId, now: now);
    expect(down.map((e) => e.$1), contains('c2'));
  });

  test('date warnings do not apply when dates are consistent', () {
    final parent = t(id: 'p', startAt: 100, dueAt: 300);
    final inverted = t(id: 'c', parentId: 'p', startAt: 400, dueAt: 200);
    final outside = t(id: 'o', parentId: 'p', startAt: 50, dueAt: 400);
    final byId = {'p': parent, 'c': inverted, 'o': outside};
    expect(dateWarnings(parent, byId), isEmpty);
    expect(dateWarnings(inverted, byId), ['开始时间晚于截止时间']);
    expect(dateWarnings(outside, byId), containsAll(['开始时间早于父任务', '截止时间晚于父任务']));
  });
}
