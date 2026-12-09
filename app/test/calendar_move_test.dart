import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/calendar/move.dart';
import 'package:syncnotes/sync/models.dart';

void main() {
  test('a one-off multi-day event keeps its length when moved', () {
    final item = Item(id: 'e', type: 'calendar', revision: 1, payload: {
      'title': '出差',
      'role': 'event',
      'start_date': '2026-12-03',
      'end_date': '2026-12-05',
    });
    final moved = movedPayload(item, 3)!;
    expect(moved['start_date'], '2026-12-06');
    expect(moved['end_date'], '2026-12-08');
  });

  test('a task keeps its time of day and start/due gap', () {
    final item = Item(id: 't', type: 'task', revision: 1, payload: {
      'title': '交稿',
      'is_task': true,
      'start_at': DateTime(2026, 12, 1, 9).millisecondsSinceEpoch,
      'due_at': DateTime(2026, 12, 2, 18, 30).millisecondsSinceEpoch,
      'all_day': false,
    });
    final moved = movedPayload(item, -1)!;
    expect(DateTime.fromMillisecondsSinceEpoch(moved['due_at'] as int), DateTime(2026, 12, 1, 18, 30));
    expect(DateTime.fromMillisecondsSinceEpoch(moved['start_at'] as int), DateTime(2026, 11, 30, 9));
  });

  test('repeating entries, subscriptions and yearly days are not draggable', () {
    Item cal(Map<String, Object?> p) => Item(id: 'x', type: 'calendar', revision: 1, payload: {'start_date': '2026-12-03', ...p});
    expect(canMoveOccurrence(cal({'role': 'event', 'recur': const RecurRule(freq: RecurFreq.weekly).toJson()})), isFalse);
    expect(canMoveOccurrence(cal({'role': 'subscription'})), isFalse);
    expect(canMoveOccurrence(cal({'role': 'event'})), isTrue);
    expect(movedPayload(cal({'role': 'event'}), 0), isNull);
    expect(dayDelta(DateTime(2026, 12, 3, 23), DateTime(2026, 12, 5, 1)), 2);
  });
}
