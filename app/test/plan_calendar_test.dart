import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/fx.dart';
import 'package:syncnotes/calendar/ics.dart';
import 'package:syncnotes/calendar/lunar.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/natural.dart';
import 'package:syncnotes/calendar/recurrence.dart';
import 'package:syncnotes/calendar/widget_snapshot.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/tasks/plan.dart';

void main() {
  test('lunar birthday lands on the same lunar month and day next year', () {
    final solar = DateTime(2024, 2, 10);
    final lunar = lunarOf(solar);
    expect(lunar, isNotNull);
    final back = solarOfLunar(year: 2024, month: lunar!.month, day: lunar.day, leap: lunar.leap);
    expect(back, solar);
    final next = nextLunarDate(month: lunar.month, day: lunar.day, leap: lunar.leap, after: solar);
    expect(next, isNotNull);
    expect(next!.year, greaterThan(2024));
    final again = lunarOf(next);
    expect(again!.month, lunar.month);
    expect(again.day, lunar.day);
    expect(again.leap, lunar.leap);

    final dates = expandRecurrence(
      start: solar,
      rule: const RecurRule(freq: RecurFreq.yearly, lunar: true),
      rangeStart: DateTime(2024, 1, 1),
      rangeEnd: DateTime(2026, 12, 31),
    );
    expect(dates.first, solar);
    expect(dates.length, greaterThan(1));
    expect(lunarOf(dates[1])!.month, lunar.month);
  });

  test('a sentence becomes a dated subscription or event', () {
    final friday = parseNaturalEvent('下周五网飞续费', today: DateTime(2026, 12, 5));
    expect(friday, isNotNull);
    expect(friday!.date.weekday, DateTime.friday);
    expect(friday.date.isAfter(DateTime(2026, 12, 5)), isTrue);
    expect(friday.role, CalendarRole.subscription);
    expect(friday.title, contains('网飞'));

    final meeting = parseNaturalEvent('明天下午3点开会', today: DateTime(2026, 12, 5));
    expect(meeting!.date, DateTime(2026, 12, 6));
    expect(meeting.time, '15:00');
    expect(meeting.role, CalendarRole.event);

    final rent = parseNaturalEvent('每月15号房租 3000元', today: DateTime(2026, 12, 5));
    expect(rent!.recur.freq, RecurFreq.monthly);
    expect(rent.amount, 3000);
    expect(rent.currency, 'CNY');
  });

  test('exchange rates convert a mixed total and survive a bad response', () {
    final table = parseFrankfurter('{"base":"CNY","date":"2026-12-04","rates":{"USD":0.14,"EUR":0.13}}');
    expect(table, isNotNull);
    expect(table!.convert(100, 'CNY', 'USD'), closeTo(14, 0.001));
    final total = sumInCurrency({'CNY': 50, 'USD': 7}, table, 'CNY');
    expect(total, closeTo(100, 0.01));
    expect(parseFrankfurter('not-json'), isNull);
    expect(fallbackFx().convert(10, 'USD', 'CNY'), isNotNull);
  });

  test('ics export and import keep the title, day and lunar flag', () {
    final entry = CalendarEntry(
      id: 'cal-1',
      title: '农历生日',
      role: CalendarRole.important,
      startDate: DateTime(2026, 2, 16),
      allDay: true,
      notes: '家里',
      recur: const RecurRule(freq: RecurFreq.yearly, lunar: true),
    );
    final text = exportIcs([entry]);
    final drafts = importIcs(text);
    expect(drafts, hasLength(1));
    expect(drafts.single.title, '农历生日');
    expect(drafts.single.start, DateTime(2026, 2, 16));
    expect(drafts.single.notes, '家里');
    expect(drafts.single.recur.lunar, isTrue);
    expect(drafts.single.recur.freq, RecurFreq.yearly);
  });

  test('task plan stores people, comments, hours, dependencies and burndown', () {
    final task = TaskRecord(id: 't1', title: '写文档', startAt: DateTime(2026, 12, 1).millisecondsSinceEpoch, dueAt: DateTime(2026, 12, 10).millisecondsSinceEpoch);
    setTaskAssignees(task, const [TaskAssignee(name: '阿达')]);
    addTaskComment(task, const TaskComment(id: 'c1', text: '先列大纲', at: 1));
    addWorkLog(task, const WorkLog(id: 'w1', minutes: 90, at: 2));
    setTaskDependencies(task, const ['t2']);
    setTaskRecur(task, const RecurRule(freq: RecurFreq.weekly));
    final again = TaskRecord.fromPayload(id: 't1', payload: task.toPayload());
    expect(taskAssignees(again).single.name, '阿达');
    expect(taskComments(again).single.text, '先列大纲');
    expect(workMinutes(again), 90);
    expect(taskDependencies(again), ['t2']);
    expect(taskRecur(again).freq, RecurFreq.weekly);
    expect(
      dependencyCycle(id: 't1', other: 't2', dependsOn: {'t1': ['t2'], 't2': ['t1']}),
      isTrue,
    );
    final bars = ganttBars([again]);
    expect(bars.single.title, '写文档');
    expect(bars.single.spanEndInclusive(bars.single.start, bars.single.end), 1);
    final history = recordBurndown(const [], day: DateTime(2026, 12, 5), openCount: 3, remainingMinutes: 90);
    final next = recordBurndown(history, day: DateTime(2026, 12, 6), openCount: 1, remainingMinutes: 30);
    expect(next, hasLength(2));
    expect(next.last.openCount, 1);
  });

  test('widget snapshot lists today without reading a system calendar', () {
    final today = DateTime(2026, 12, 5, 9);
    final snapshot = buildWidgetSnapshot(
      now: today,
      items: [
        Item(
          id: 'task-1',
          type: 'task',
          revision: 1,
          payload: {
            'title': '交稿',
            'is_task': true,
            'status': 'todo',
            'due_at': DateTime(2026, 12, 5, 18).millisecondsSinceEpoch,
          },
        ),
        Item(
          id: 'cal-1',
          type: 'calendar',
          revision: 1,
          payload: {
            'title': '例会',
            'role': 'event',
            'start_date': '2026-12-05',
            'all_day': true,
          },
        ),
      ],
    );
    expect(snapshot.text, contains('交稿'));
    expect(snapshot.text, contains('例会'));
  });
}
