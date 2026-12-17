import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/editor/block_tree.dart';
import 'package:syncnotes/editor/page_tree.dart';
import 'package:syncnotes/pages/template_picker.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';

void main() {
  test('save as template hides it; creating from it copies blocks into the chosen folder', () async {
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
    sync.items['p1'] = Item(id: 'p1', type: 'page', revision: 1, payload: {'title': '会议记录'});
    sync.items['b1'] = Item(id: 'b1', type: 'block', revision: 1, parentId: 'p1', payload: {'block_type': 'heading2', 'text': '议题', 'order': 1000});
    sync.items['f1'] = Item(id: 'f1', type: 'folder', revision: 1, payload: {'name': '工作'});

    final template = await sync.saveAsTemplate('p1');
    expect(template, isNotNull);
    expect(isTemplate(template!), isTrue);
    expect(template.payload['title'], '会议记录');
    expect(templateItems(sync.items).map((i) => i.id), [template.id]);
    expect(buildPageTree(sync.items, expanded: {}).map((e) => e.item.id), ['p1']);
    final listed = selectInboxItems(items: sync.items, kindMatches: (_) => true).map((i) => i.id).toSet();
    expect(listed.contains(template.id), isFalse);
    expect(listed.contains('p1'), isTrue);

    final page = await sync.createFromTemplate(template.id, parentId: 'f1');
    expect(page, isNotNull);
    expect(isTemplate(page!), isFalse);
    expect(page.parentId, 'f1');
    expect(page.payload['title'], '会议记录');
    expect(blockIdsBelongingTo(page.id, sync.items), hasLength(1));

    final root = await sync.createFromTemplate(template.id, parentId: null);
    expect(root!.parentId, isNull);
    expect(await sync.createFromTemplate('p1'), isNull);
  });
}
