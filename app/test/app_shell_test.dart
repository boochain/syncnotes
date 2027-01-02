import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/pages/inbox_page.dart';
import 'package:syncnotes/theme/tokens.dart';
import 'package:syncnotes/widgets/destination.dart';
import 'package:syncnotes/widgets/ui.dart';

void main() {
  testWidgets('wide shell shows the sidebar and hosts inbox, tasks and calendar', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageInbox')), findsOneWidget);
    expect(find.byKey(const Key('sidebarInbox')), findsOneWidget);
    expect(find.byKey(const Key('sidebarTasks')), findsOneWidget);
    expect(find.byKey(const Key('sidebarCalendar')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageTasks')), findsOneWidget);
    expect(find.text('任务'), findsWidgets);

    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageCalendar')), findsOneWidget);
    // The permission note lives in the 视图选项 menu, not as loose body text.
    expect(find.textContaining('不申请日历权限'), findsNothing);
    await tester.tap(find.byKey(const Key('calendarViewMenu')));
    await tester.pumpAndSettle();
    expect(find.text('不申请日历权限 · 提醒使用应用内本地通知，不写入系统日历'), findsOneWidget);
    expect(find.byKey(const Key('calendarLunarToggle')), findsOneWidget);
  });

  testWidgets('inbox keeps messages, notes and files as in-page filters', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('inboxFilter-messages')), findsOneWidget);
    expect(find.byKey(const Key('inboxFilter-notes')), findsOneWidget);
    expect(find.byKey(const Key('inboxFilter-files')), findsOneWidget);

    await tester.tap(find.byKey(const Key('inboxFilter-messages')));
    await tester.pumpAndSettle();
    expect(find.text('快速消息将显示在这里。'), findsOneWidget);
  });

  testWidgets('cards on a mobile window keep a 16dp outer margin', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();

    // v3 framework: the page itself sits on the base layer edge to edge; the
    // things that look like surfaces (cards, fields) keep the 16dp margin.
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final page = find.byKey(const Key('pageInbox'));
    final surfaces = find.descendant(
      of: page,
      matching: find.byWidgetPredicate(
        (w) =>
            w is SurfaceCard ||
            w is TextField ||
            w is PillSegmented<InboxFilter> ||
            (w.key == const Key('inboxCreate')),
      ),
    );
    expect(surfaces, findsWidgets);
    for (final element in surfaces.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      expect(rect.left, greaterThanOrEqualTo(PageInsets.mobile - 0.5));
      expect(size.width - rect.right, greaterThanOrEqualTo(PageInsets.mobile - 0.5));
    }
  });

  testWidgets('Android back steps from a section to inbox, then warns once', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sidebarSettings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageSettings')), findsOneWidget);

    final popped = await tester.binding.handlePopRoute();
    expect(popped, isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('再按一次退出'), findsOneWidget);
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);
  });

  testWidgets('shell pages fit phone, tablet and desktop in light and dark', (tester) async {
    const sizes = <Size>[Size(360, 640), Size(800, 1100), Size(1280, 800)];
    const keys = [
      'sidebarTasks',
      'sidebarCalendar',
      'sidebarSettings',
      'sidebarTrash',
      'sidebarTransfers',
      'sidebarInbox',
    ];
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      for (final size in sizes) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        tester.view.platformDispatcher.textScaleFactorTestValue = 1.3;
        await tester.pumpWidget(SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: theme, requireAuth: false, pollInterval: Duration.zero));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final wide = size.width >= kWideBreakpoint;
        for (final key in keys) {
          if (!wide) {
            await tester.tap(find.byKey(const Key('openDrawer')));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byKey(Key(key)));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$theme ${size.width}x${size.height} $key');
        }
      }
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.platformDispatcher.clearTextScaleFactorTestValue();
  });

  testWidgets('destination labels stay consistent', (tester) async {
    expect(ShellDestination.inbox.label, '收件箱');
    expect(ShellDestination.tasks.label, '任务');
    expect(ShellDestination.calendar.label, '日历');
    expect(ShellDestination.trash.label, '回收站');
    expect(ShellDestination.transfers.label, '传输');
    expect(ShellDestination.settings.label, '设置');
  });

  testWidgets('narrow phone keeps Transfers subtitle after switching from Tasks', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, requireAuth: false, pollInterval: Duration.zero));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openDrawer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openDrawer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarTransfers')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: find.byKey(const Key('narrowTitle')), matching: find.textContaining('进行中')),
      findsOneWidget,
    );
  });
}
