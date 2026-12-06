import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/occurrences.dart';
import 'package:syncnotes/calendar/recurrence.dart';
import 'package:syncnotes/calendar/widget_snapshot.dart';
import 'package:syncnotes/sync/models.dart';

Item _cal(String id, Map<String, Object?> payload) =>
    Item(id: id, type: 'calendar', revision: 1, payload: payload);

Item _task(String id, String title, DateTime due) => Item(
      id: id,
      type: 'task',
      revision: 1,
      payload: {'title': title, 'is_task': true, 'status': 'todo', 'due_at': due.millisecondsSinceEpoch},
    );

void main() {
  test('yearly days and multi-day events show today; overdue comes first', () {
    final now = DateTime(2026, 12, 5, 9);
    final snapshot = buildWidgetSnapshot(now: now, items: [
      _task('t-today', '交稿', DateTime(2026, 12, 5, 18)),
      _task('t-tomorrow', '体检', DateTime(2026, 12, 6, 8)),
      _task('t-later', '远期', DateTime(2026, 12, 20)),
      _cal('bday', {
        'title': '妈妈生日',
        'role': 'event',
        'start_date': '1970-12-05',
        'recur': const RecurRule(freq: RecurFreq.yearly).toJson(),
      }),
      _cal('trip', {'title': '出差', 'role': 'event', 'start_date': '2026-12-03', 'end_date': '2026-12-07'}),
      _task('t-old', '报销', DateTime(2026, 12, 1)),
    ]);
    expect(snapshot.lines.first, '逾期 报销');
    expect(snapshot.text, contains('妈妈生日'));
    expect(snapshot.text, contains('出差'));
    expect(snapshot.lines.last, '明天 体检');
    expect(snapshot.text, isNot(contains('远期')));
    expect(calendarRoleLabel(CalendarRole.event), isNotEmpty);
  });

  test('the limit keeps the most urgent lines', () {
    final now = DateTime(2026, 12, 5);
    final items = [
      for (var i = 0; i < 8; i++) _task('a$i', '明天$i', DateTime(2026, 12, 6)),
      _task('late', '已逾期', DateTime(2026, 11, 1)),
    ];
    final snapshot = buildWidgetSnapshot(now: now, items: items, limit: 3);
    expect(snapshot.lines, hasLength(3));
    expect(snapshot.lines.first, '逾期 已逾期');
  });

  test('a multi-day event that began before the range is still painted inside it', () {
    final items = [_cal('trip', {'title': '出差', 'role': 'event', 'start_date': '2026-11-28', 'end_date': '2026-12-03'})];
    final days = occurrencesInRange(items: items, start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31))
        .map((o) => o.date.day)
        .toList();
    expect(days, [1, 2, 3]);
    final weekly = [
      _cal('w', {
        'title': '周末露营',
        'role': 'event',
        'start_date': '2026-11-07',
        'end_date': '2026-11-08',
        'recur': const RecurRule(freq: RecurFreq.weekly).toJson(),
      }),
    ];
    final sunday = occurrencesOnDay(items: weekly, day: DateTime(2026, 12, 6));
    expect(sunday, hasLength(1));
  });
}
