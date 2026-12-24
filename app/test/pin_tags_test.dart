import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/pages/inbox_actions.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/theme/theme.dart';

Item _note(String id, {Map<String, Object?> extra = const {}, int created = 1}) =>
    Item(id: id, type: 'note', revision: 1, createdAt: created, payload: {'title': id, ...extra});

void main() {
  test('pinned items sort first, and tags are normalised and counted', () {
    final items = {
      'a': _note('a', created: 1),
      'b': _note('b', created: 2, extra: {'pinned': true, 'tags': ['工作', '#工作', 'Home']}),
      'c': _note('c', created: 3, extra: {'tags': ['home']}),
    };
    final rows = selectInboxItems(items: items, kindMatches: (_) => true);
    expect(rows.first.id, 'b');
    expect(itemTags(items['b']!), ['工作', 'Home']);
    expect(normalizeTags(['x, y', '#z', 'X']), ['x', 'y', 'z']);
    final tags = allTags(items.values);
    expect(tags.first.$2, 2);
    expect(tags.first.$1.toLowerCase(), 'home');
    final filtered = selectInboxItems(items: items, kindMatches: (_) => true, tag: 'HOME');
    expect(filtered.map((i) => i.id).toSet(), {'b', 'c'});
  });

  testWidgets('tag editor adds typed and suggested tags and saves pending text', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ada',
        accessToken: 'a',
        accessExpiresAt: 0,
        refreshToken: 'r',
        deviceId: 'd1',
        deviceName: 'Test',
      );
    addTearDown(sync.dispose);
    sync.items['other'] = _note('other', extra: {'tags': ['项目']});
    List<String>? result;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTagEditor(context: context, sync: sync, current: const ['已有']),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tagSuggest-项目')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('tagField')), '新标签');
    await tester.tap(find.byKey(const Key('tagSave')));
    await tester.pumpAndSettle();
    expect(result, ['已有', '项目', '新标签']);
  });
}
