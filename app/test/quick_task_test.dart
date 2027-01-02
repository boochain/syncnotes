import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/pages/task_quick_add.dart';
import 'package:syncnotes/theme/theme.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/tasks/quick_add.dart';

void main() {
  final now = DateTime(2026, 12, 10, 9); // Thursday

  test('date, clock, priority and repeat are pulled out of one line', () {
    final q = parseQuickTask('明天下午3点 交周报 p1 每天', now: now);
    expect(q.title, '交周报');
    expect(DateTime.fromMillisecondsSinceEpoch(q.dueAt!), DateTime(2026, 12, 11, 15));
    expect(q.allDay, isFalse);
    expect(q.importance, TaskImportance.urgent);
    expect(q.recur?.freq, RecurFreq.daily);
  });

  test('weekday phrases and a leading date keep the title', () {
    final q = parseQuickTask('下周一 开会', now: now);
    expect(q.title, '开会');
    expect(DateTime.fromMillisecondsSinceEpoch(q.dueAt!), DateTime(2026, 12, 14));
    expect(q.allDay, isTrue);
  });

  test('plain text stays the title', () {
    final q = parseQuickTask('买牛奶', now: now);
    expect(q.title, '买牛奶');
    expect(q.dueAt, isNull);
    expect(q.importance, TaskImportance.none);
  });

  testWidgets('quick add card previews hints and returns the parsed task', (tester) async {
    QuickTask? result;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await promptQuickTask(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('taskTitleField')), '明天 买菜 p2');
    await tester.pumpAndSettle();
    expect(find.text('高'), findsOneWidget);
    await tester.tap(find.byKey(const Key('taskCreateSubmit')));
    await tester.pumpAndSettle();
    expect(result?.title, '买菜');
    expect(result?.importance, TaskImportance.high);
    expect(result?.dueAt, isNotNull);
  });
}
