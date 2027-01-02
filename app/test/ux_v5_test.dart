import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';

void main() {
  Future<void> boot(WidgetTester tester, {Size size = const Size(1280, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);
    sync.items['m1'] = Item(id: 'm1', type: 'message', revision: 1, createdAt: 1, payload: {'text': '设计评审'});
    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sidebar focus is a keyboard-only ring, never a second selection fill', (tester) async {
    await boot(tester);
    Finder ring(String key) =>
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(AnimatedContainer)).first;
    Color? border(String key) {
      final deco = tester.widget<AnimatedContainer>(ring(key)).foregroundDecoration as BoxDecoration?;
      return (deco?.border as Border?)?.top.color;
    }

    // Keyboard: Tab until 日历 has focus -> visible ring.
    var reached = false;
    for (var i = 0; i < 12 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      reached = border('sidebarCalendar') != Colors.transparent;
    }
    expect(reached, isTrue, reason: 'Tab reaches 日历 and shows a ring');
    // Mouse: clicking elsewhere hides the ring even if focus stays.
    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await tester.pumpAndSettle();
    expect(border('sidebarCalendar'), Colors.transparent);
  });

  testWidgets('calendar 新建 picker grows from its button, not the page corner', (tester) async {
    await boot(tester);
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();
    final button = tester.getRect(find.byKey(const Key('calendarCreate')));
    await tester.tap(find.byKey(const Key('calendarCreate')));
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byKey(const Key('calendarNatural')));
    // Opens under the button, right-aligned to it (within the card width).
    expect(card.top, greaterThan(button.top));
    expect((card.right - button.right).abs(), lessThan(48));
  });

  testWidgets('phone drawer frost is clipped to the drawer; the page behind only gets a light scrim', (tester) async {
    await boot(tester, size: const Size(412, 915));
    await tester.tap(find.byKey(const Key('openDrawer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drawerClip')), findsOneWidget);
    // M3 phone drawer: width = min(304, 412 - 56) = 304dp, nav rows = 56dp, icons = 24dp.
    expect(tester.getRect(find.byKey(const Key('drawerClip'))).width, closeTo(304, 0.5));
    expect(tester.getRect(find.byKey(const Key('sidebarInbox'))).height, closeTo(56, 0.5));
    final inboxIcon = tester.widget<Icon>(
      find.descendant(of: find.byKey(const Key('sidebarInbox')), matching: find.byType(Icon)),
    );
    expect(inboxIcon.size, 24);
    for (final e in find.byType(BackdropFilter).evaluate()) {
      final clipped = find.ancestor(of: find.byWidget(e.widget), matching: find.byKey(const Key('drawerClip')));
      final inDrawer = tester.getRect(find.byWidget(e.widget)).left < 304;
      if (inDrawer) expect(clipped, findsOneWidget);
    }
  });

  testWidgets('inbox context menu groups actions with dividers and tucks low-frequency items under 更多…', (tester) async {
    await boot(tester);
    final at = tester.getCenter(find.byKey(const Key('inboxTitle-m1')));
    await tester.tapAt(at, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    // Primary menu stays compact (<= 9 items), separated by dividers, with secondary actions under 更多….
    expect(find.byType(PopupMenuItem<dynamic>).evaluate().length, lessThanOrEqualTo(9));
    expect(find.byType(PopupMenuDivider), findsWidgets);
    expect(find.byKey(const Key('actionMoreSubmenu')), findsOneWidget);
    expect(find.byKey(const Key('actionCopy')), findsNothing);
    // Tapping 更多… opens the secondary menu with Copy / Share / Duplicate.
    await tester.tap(find.byKey(const Key('actionMoreSubmenu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('actionCopy')), findsOneWidget);
    expect(find.byKey(const Key('actionDuplicate')), findsOneWidget);
  });
}
