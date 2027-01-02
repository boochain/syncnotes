import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('unsigned inbox still exposes filters, search and list/canvas toggles', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageInbox')), findsOneWidget);
    expect(find.byKey(const Key('inboxFilter-messages')), findsOneWidget);
    expect(find.byKey(const Key('inboxSearchToggle')), findsOneWidget);
    expect(find.byKey(const Key('inboxViewList')), findsOneWidget);
    expect(find.byKey(const Key('inboxViewCanvas')), findsOneWidget);

    await tester.tap(find.byKey(const Key('inboxFilter-messages')));
    await tester.pumpAndSettle();
    expect(find.text('快速消息将显示在这里。'), findsOneWidget);

    await tester.tap(find.byKey(const Key('inboxViewCanvas')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inboxViewCanvas')), findsOneWidget);
  });

  testWidgets('signed-in inbox can filter, search, and open a note in the block editor', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);

    sync.items['n1'] = Item(
      id: 'n1',
      type: 'note',
      revision: 1,
      createdAt: 1,
      payload: {'title': '旅行计划', 'body': '先订车票', 'priority': 'important'},
    );
    sync.items['m1'] = Item(
      id: 'm1',
      type: 'message',
      revision: 1,
      createdAt: 2,
      payload: {'text': '你好世界', 'priority': 'default'},
    );
    sync.items['f1'] = Item(
      id: 'f1',
      type: 'folder',
      revision: 1,
      createdAt: 3,
      payload: {'title': '资料库'},
    );
    sync.items['file1'] = Item(
      id: 'file1',
      type: 'file',
      parentId: 'f1',
      revision: 1,
      createdAt: 4,
      payload: {'filename': '门票.pdf', 'size': 4096},
    );

    await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
      themeMode: ThemeMode.light,
      prefs: prefs,
      controller: sync,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();

    final inbox = find.byKey(const Key('pageInbox'));
    Finder inInbox(String text) => find.descendant(of: inbox, matching: find.text(text));
    expect(inInbox('旅行计划'), findsOneWidget);
    expect(inInbox('你好世界'), findsOneWidget);
    expect(inInbox('资料库'), findsOneWidget);
    // File lives inside the folder, not at the root.
    expect(inInbox('门票.pdf'), findsNothing);
    // The same page also appears in the sidebar tree.
    expect(find.byKey(const Key('pageTree-n1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('inboxSearchToggle')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('inboxSearch')), '门票');
    await tester.pumpAndSettle();
    expect(inInbox('门票.pdf'), findsOneWidget);
    expect(inInbox('旅行计划'), findsNothing);

    await tester.enterText(find.byKey(const Key('inboxSearch')), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inboxFilter-notes')));
    await tester.pumpAndSettle();
    expect(inInbox('旅行计划'), findsOneWidget);
    expect(inInbox('你好世界'), findsNothing);

    await tester.tap(inInbox('旅行计划'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageNoteEditor')), findsOneWidget);
    expect(find.byKey(const Key('noteBody')), findsOneWidget);
    expect(find.textContaining('先订车票'), findsOneWidget);
    expect(find.textContaining('完整块编辑器将在后续里程碑提供'), findsNothing);
    // One selection in the sidebar: the open page, not 收件箱 as well.
    await tester.pump();
    bool sel(String key) => (tester.widget(find.byKey(Key(key)).first) as dynamic).selected as bool;
    expect(sel('pageTree-n1'), isTrue);
    expect(sel('sidebarInbox'), isFalse);

    await tester.enterText(find.byKey(const Key('noteBody')), '/h1');
    await tester.pump();
    expect(find.byKey(const Key('slashMenu')), findsOneWidget);
    await tester.tap(find.byKey(const Key('slashItem-heading1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('slashMenu')), findsNothing);

    await tester.tap(find.byKey(const Key('noteBack')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageNoteEditor')), findsNothing);
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);
  });

  testWidgets('opening a folder shows its files and the breadcrumb', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);
    sync.items['f1'] = Item(id: 'f1', type: 'folder', revision: 1, payload: {'title': '资料库'});
    sync.items['file1'] = Item(
      id: 'file1',
      type: 'file',
      parentId: 'f1',
      revision: 1,
      payload: {'filename': '门票.pdf', 'size': 4096},
    );

    await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
      themeMode: ThemeMode.light,
      prefs: prefs,
      controller: sync,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('资料库'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inboxBreadcrumb')), findsOneWidget);
    expect(find.text('门票.pdf'), findsOneWidget);
    await tester.tap(find.byKey(const Key('inboxCrumbRoot')));
    await tester.pumpAndSettle();
    expect(find.text('资料库'), findsOneWidget);
    expect(find.text('门票.pdf'), findsNothing);
  });
}
