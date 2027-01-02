import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/tasks/model.dart';
import 'package:syncnotes/theme/app_icons.dart';
import 'package:syncnotes/theme/tokens.dart';

/// Completion without a leading checkbox: swipe, long-press menu, right-click
/// menu; completed rows show the success bar inside the card's left edge.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<SyncController> boot(WidgetTester tester, Size size, {bool doneToo = false}) async {
    tester.view.physicalSize = size;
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
    sync.items['t1'] = Item(
      id: 't1',
      type: 'task',
      revision: 1,
      createdAt: 1,
      payload: TaskRecord(id: 't1', title: '写周报', importance: TaskImportance.high).toPayload(),
    );
    if (doneToo) {
      sync.items['t2'] = Item(
        id: 't2',
        type: 'task',
        revision: 1,
        createdAt: 2,
        payload: TaskRecord(id: 't2', title: '订酒店', status: TaskStatus.done).toPayload(),
      );
    }
    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();
    if (size.width >= kWideBreakpoint) {
      await tester.tap(find.byKey(const Key('sidebarTasks')));
    } else {
      await tester.tap(find.byKey(const Key('openDrawer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sidebarTasks')).last);
    }
    await tester.pumpAndSettle();
    return sync;
  }

  bool isDone(SyncController sync, String id) => sync.items[id]!.payload['status'] == 'done';

  testWidgets('rows have no leading check control', (tester) async {
    await boot(tester, const Size(1280, 800));
    expect(find.byKey(const Key('taskDone-t1')), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    // Text starts on the shared column: padH + tile + gap.
    const m = Metrics.desktop;
    final card = tester.getRect(find.byKey(const Key('taskRow-t1')));
    final title = tester.getRect(find.byKey(const Key('taskTitle-t1')));
    expect(title.left - card.left, closeTo(m.rowPadH + m.leadTile + m.leadGap, 0.5));
  });

  testWidgets('swiping a row to the right completes it, with undo', (tester) async {
    final sync = await boot(tester, const Size(412, 915));
    await tester.drag(find.byKey(const Key('taskRow-t1')), const Offset(260, 0));
    await tester.pumpAndSettle();
    expect(isDone(sync, 't1'), isTrue);
    expect(find.byKey(const Key('undoDone')), findsOneWidget);
    await tester.tap(find.byKey(const Key('undoDone')));
    await tester.pumpAndSettle();
    expect(isDone(sync, 't1'), isFalse);
  });

  testWidgets('a short swipe snaps back without completing', (tester) async {
    final sync = await boot(tester, const Size(412, 915));
    await tester.drag(find.byKey(const Key('taskRow-t1')), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(isDone(sync, 't1'), isFalse);
  });

  testWidgets('long-press opens the sheet and 标为已完成 completes', (tester) async {
    final sync = await boot(tester, const Size(412, 915));
    await tester.longPress(find.byKey(const Key('taskRow-t1')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.byKey(const Key('taskActionDone')));
    await tester.pumpAndSettle();
    expect(isDone(sync, 't1'), isTrue);
  });

  testWidgets('right-click opens a context menu at the pointer that completes', (tester) async {
    final sync = await boot(tester, const Size(1280, 800));
    final at = tester.getCenter(find.byKey(const Key('taskTitle-t1')));
    await tester.tapAt(at, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    final menu = tester.getRect(find.byKey(const Key('taskActionDone')));
    expect((menu.top - at.dy).abs(), lessThan(120));
    await tester.tap(find.byKey(const Key('taskActionDone')));
    await tester.pumpAndSettle();
    expect(isDone(sync, 't1'), isTrue);
  });

  testWidgets('completed rows render the success bar inside the card edge', (tester) async {
    await boot(tester, const Size(1280, 800), doneToo: true);
    await tester.tap(find.byKey(const Key('taskList-done')));
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byKey(const Key('taskRow-t2')));
    final bar = find.descendant(of: find.byKey(const Key('taskRow-t2')), matching: find.byKey(const Key('doneBar')));
    expect(bar, findsOneWidget);
    final r = tester.getRect(bar);
    expect(r.left, closeTo(card.left, 0.5));
    expect(r.width, Metrics.desktop.doneBar);
    expect(r.height, closeTo(card.height, 0.5));
    expect(card.left, greaterThan(0)); // never touches the window edge
    // Slim 3px bar holds no cramped glyph; the check moves to the leading slot.
    expect(find.descendant(of: bar, matching: find.byIcon(AppIcons.check)), findsNothing);
    expect(
      find.descendant(of: find.byKey(const Key('taskLead-t2')), matching: find.byIcon(AppIcons.check)),
      findsOneWidget,
    );
    final titleWidget = tester.widget<Text>(find.byKey(const Key('taskTitle-t2')));
    expect(titleWidget.style?.decoration, TextDecoration.lineThrough);
    // Text column unchanged.
    final title = tester.getRect(find.byKey(const Key('taskTitle-t2')));
    const m = Metrics.desktop;
    expect(title.left - card.left, closeTo(m.rowPadH + m.leadTile + m.leadGap, 0.5));
  });
}
