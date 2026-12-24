import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/pages/task_plan_dialog.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/tasks/plan.dart';
import 'package:syncnotes/theme/theme.dart';

void main() {
  group('rollRecurringTask', () {
    test('moves an overdue weekly task past today and keeps the span', () {
      final start = DateTime(2026, 11, 2, 9);
      final due = DateTime(2026, 11, 3, 18);
      final task = TaskRecord(
        id: 't',
        title: '周报',
        startAt: start.millisecondsSinceEpoch,
        dueAt: due.millisecondsSinceEpoch,
      );
      setTaskRecur(task, const RecurRule(freq: RecurFreq.weekly));
      expect(rollRecurringTask(task, DateTime(2026, 11, 20, 10)), isTrue);
      expect(task.status, TaskStatus.todo);
      expect(DateTime.fromMillisecondsSinceEpoch(task.dueAt!), DateTime(2026, 11, 24, 18));
      expect(DateTime.fromMillisecondsSinceEpoch(task.startAt!), DateTime(2026, 11, 23, 9));
      expect(task.extra['completions'], 1);
    });

    test('an early finish moves to the next date after the current one', () {
      final task = TaskRecord(id: 't', dueAt: DateTime(2026, 1, 31).millisecondsSinceEpoch);
      setTaskRecur(task, const RecurRule(freq: RecurFreq.monthly));
      expect(rollRecurringTask(task, DateTime(2026, 1, 10)), isTrue);
      expect(DateTime.fromMillisecondsSinceEpoch(task.dueAt!), DateTime(2026, 2, 28));
    });

    test('no repeat, no date, or an ended rule completes normally', () {
      final plain = TaskRecord(id: 'a', dueAt: DateTime(2026, 1, 1).millisecondsSinceEpoch);
      expect(rollRecurringTask(plain, DateTime(2026, 1, 1)), isFalse);
      final undated = TaskRecord(id: 'b');
      setTaskRecur(undated, const RecurRule(freq: RecurFreq.daily));
      expect(rollRecurringTask(undated, DateTime(2026, 1, 1)), isFalse);
      final ended = TaskRecord(id: 'c', dueAt: DateTime(2026, 1, 1).millisecondsSinceEpoch);
      setTaskRecur(ended, RecurRule(freq: RecurFreq.daily, until: DateTime(2026, 1, 3)));
      expect(rollRecurringTask(ended, DateTime(2026, 1, 5)), isFalse);
    });
  });

  test('a one-day gantt bar has width and the last day is inside the window', () {
    final bars = ganttBars([
      TaskRecord(id: 'a', title: 'A', dueAt: DateTime(2026, 3, 1).millisecondsSinceEpoch),
      TaskRecord(id: 'b', title: 'B', startAt: DateTime(2026, 3, 1).millisecondsSinceEpoch, dueAt: DateTime(2026, 3, 4).millisecondsSinceEpoch),
    ]);
    final start = ganttWindowStart(bars);
    final end = ganttWindowEnd(bars);
    final a = bars.firstWhere((b) => b.id == 'a');
    final b = bars.firstWhere((b) => b.id == 'b');
    expect(a.spanEndInclusive(start, end) - a.spanStart(start, end), closeTo(0.25, 1e-9));
    expect(b.spanEndInclusive(start, end), 1.0);
  });

  test('burndown history round-trips', () {
    final points = recordBurndown(const [], day: DateTime(2026, 12, 1), openCount: 5, remainingMinutes: 30);
    final back = decodeBurndown(encodeBurndown(points));
    expect(back.single.openCount, 5);
    expect(back.single.day, DateTime(2026, 12, 1));
  });

  testWidgets('plan card picks dependencies by title, blocks cycles, and keeps unsent text', (tester) async {
    final task = TaskRecord(id: 'me', title: '我', dueAt: DateTime(2026, 12, 1).millisecondsSinceEpoch);
    final other = TaskRecord(id: 'other', title: '前置');
    final loop = TaskRecord(id: 'loop', title: '依赖我的');
    setTaskDependencies(loop, ['me']);
    final byId = {for (final t in [task, other, loop]) t.id: t};
    var changed = false;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => changed = await editTaskPlan(context, task, byId: byId),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final loopChip = tester.widget<FilterChip>(find.byKey(const Key('taskDepends-loop')));
    expect(loopChip.onSelected, isNull, reason: 'choosing it would form a cycle');
    await tester.tap(find.byKey(const Key('taskDepends-other')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('taskRecur-weekly')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskRecurHint')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('taskAssigneeField')), '阿达');
    await tester.enterText(find.byKey(const Key('taskCommentField')), '没按回车的评论');
    await tester.ensureVisible(find.byKey(const Key('taskPlanSave')));
    await tester.tap(find.byKey(const Key('taskPlanSave')));
    await tester.pumpAndSettle();

    expect(changed, isTrue);
    expect(taskDependencies(task), ['other']);
    expect(taskRecur(task).freq, RecurFreq.weekly);
    expect(taskAssignees(task).single.name, '阿达');
    expect(taskComments(task).single.text, '没按回车的评论');
  });
}
