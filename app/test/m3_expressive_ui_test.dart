import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/m3/m3_theme.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/tasks/model.dart';

Future<(SharedPreferences, SyncController)> _seededWorkspace() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final sync = SyncController(prefs: prefs, pollInterval: Duration.zero, liveUpdates: false)
    ..ready = true
    ..session = Session(
      serverUrl: 'http://127.0.0.1:7700',
      userId: 'u_m3',
      username: 'ben',
      deviceId: 'dev_m3',
      deviceName: 'Test',
      accessToken: 'tok_a',
      accessExpiresAt: DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch,
      refreshToken: 'tok_r',
    )
    ..status = SyncStatus.online;
  final now = DateTime.now();
  final nowMs = now.millisecondsSinceEpoch;
  final tomorrowDate = dateOnly(now.add(const Duration(days: 1)));
  final inTenDaysDate = dateOnly(now.add(const Duration(days: 10)));
  final tomorrowMs = tomorrowDate.millisecondsSinceEpoch;

  sync.items['m1'] = Item(
    id: 'm1',
    type: 'message',
    revision: 1,
    payload: const {'text': '整理 Material 3 Expressive 视觉规范', 'done': false, 'unread': true},
    updatedAt: nowMs,
    createdAt: nowMs,
  );
  sync.items['p1'] = Item(
    id: 'p1',
    type: 'page',
    revision: 1,
    payload: const {'title': '产品路线图', 'body': 'Q1 发布计划与设计审校', 'done': false},
    updatedAt: nowMs,
    createdAt: nowMs,
  );
  sync.items['f1'] = Item(
    id: 'f1',
    type: 'file',
    revision: 1,
    payload: const {
      'filename': 'design-spec.pdf',
      'title': 'design-spec.pdf',
      'size': 204800,
      'mime': 'application/pdf',
      'blob_id': 'blob_1',
    },
    updatedAt: nowMs,
    createdAt: nowMs,
  );
  sync.items['t1'] = Item(
    id: 't1',
    type: 'task',
    revision: 1,
    payload: TaskRecord(
      id: 't1',
      title: '完成 M3 Expressive 验收测试',
      dueAt: tomorrowMs,
      importance: TaskImportance.high,
      milestone: true,
    ).toPayload(),
    updatedAt: nowMs,
    createdAt: nowMs,
  );
  sync.items['c1'] = Item(
    id: 'c1',
    type: calendarItemType,
    revision: 1,
    payload: CalendarEntry(
      id: 'c1',
      title: 'v0.9 正式发布',
      role: CalendarRole.countdown,
      startDate: inTenDaysDate,
      allDay: true,
      count: const CountInfo(enabled: true, mode: CountMode.countdown),
      pinned: true,
    ).toPayload(),
    updatedAt: nowMs,
    createdAt: nowMs,
  );
  sync.items['sub1'] = Item(
    id: 'sub1',
    type: calendarItemType,
    revision: 1,
    payload: CalendarEntry(
      id: 'sub1',
      title: '云服务器续费',
      role: CalendarRole.subscription,
      startDate: inTenDaysDate,
      allDay: true,
      billing: const BillingInfo(amount: 98.0, currency: 'CNY', cycle: BillingCycle.monthly),
    ).toPayload(),
    updatedAt: nowMs,
    createdAt: nowMs,
  );
  sync.items['tr1'] = Item(
    id: 'tr1',
    type: 'message',
    revision: 1,
    lifecycle: Lifecycle.trashed,
    payload: const {'text': '旧草稿'},
    updatedAt: nowMs,
    createdAt: nowMs,
  );
  return (prefs, sync);
}

void main() {
  testWidgets('New M3 Expressive UI is enabled by default for auth and workspace', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.binding.setSurfaceSize(const Size(1280, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Default signed-out launches M3AuthPage
    await tester.pumpWidget(
      SyncNotesApp(key: const ValueKey('auth'), themeMode: ThemeMode.light, prefs: prefs, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3AuthPage')), findsOneWidget);

    // Default signed-in launches M3WorkspaceShell
    final (prefs2, sync) = await _seededWorkspace();
    await tester.pumpWidget(
      SyncNotesApp(
        key: const ValueKey('signedIn'),
        themeMode: ThemeMode.light,
        prefs: prefs2,
        controller: sync,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3WorkspaceShell')), findsOneWidget);
    expect(find.byKey(const Key('m3PageToday')), findsOneWidget);
  });

  testWidgets('Windows platform guard strictly disables BackdropFilter blur', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    bool? windowsAllowed;
    await tester.pumpWidget(
      MaterialApp(
        home: M3ConfigScope(
          seed: M3SeedPalette.googleBlue,
          frostedEnabled: true,
          child: Builder(
            builder: (ctx) {
              windowsAllowed = M3Tokens.allowBlur(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(windowsAllowed, isFalse);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    bool? androidAllowed;
    await tester.pumpWidget(
      MaterialApp(
        home: M3ConfigScope(
          seed: M3SeedPalette.googleBlue,
          frostedEnabled: true,
          child: Builder(
            builder: (ctx) {
              androidAllowed = M3Tokens.allowBlur(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(androidAllowed, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Desktop Light & Dark navigate all 7 M3 pages cleanly with zero overflow', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      final (prefs, sync) = await _seededWorkspace();
      await tester.pumpWidget(
        SyncNotesApp(
          key: ValueKey('desk-$mode'),
          themeMode: mode,
          prefs: prefs,
          controller: sync,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      // Desktop uses left persistent sidebar/rail, NEVER a phone bottom floating dock!
      expect(find.byKey(const Key('m3DesktopNav')), findsOneWidget);
      expect(find.byKey(const Key('m3FloatingDock')), findsNothing);
      expect(find.byKey(const Key('m3MobileFab')), findsNothing);
      expect(find.byKey(const Key('m3PageToday')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Sidebar can collapse to compact rail and expand back cleanly
      await tester.tap(find.byKey(const Key('m3SidebarToggle')));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const Key('m3DesktopNav'))).width, M3Tokens.railCompact);
      await tester.tap(find.byKey(const Key('m3SidebarToggle')));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const Key('m3DesktopNav'))).width, M3Tokens.railExpanded);

      for (final (navKey, pageKey) in [
        ('m3Nav-stream', 'm3PageStream'),
        ('m3Nav-tasks', 'm3PageTasks'),
        ('m3Nav-schedule', 'm3PageSchedule'),
        ('m3Nav-files', 'm3PageFiles'),
        ('m3Nav-trash', 'm3PageTrash'),
        ('m3Nav-settings', 'm3PageSettings'),
      ]) {
        await tester.tap(find.byKey(Key(navKey)));
        await tester.pumpAndSettle();
        expect(find.byKey(Key(pageKey)), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // Opening a dedicated editor on desktop keeps the left sidebar visible (right-pane editor)
      await tester.tap(find.byKey(const Key('m3Nav-tasks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('m3TaskRow-t1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('m3TaskEditor')), findsOneWidget);
      expect(find.byKey(const Key('m3DesktopNav')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Tablet (760x900) renders compact left Navigation Rail without phone bottom dock', (tester) async {
    tester.view.physicalSize = const Size(760, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final (prefs, sync) = await _seededWorkspace();
    await tester.pumpWidget(
      SyncNotesApp(
        key: const ValueKey('tablet'),
        themeMode: ThemeMode.light,
        prefs: prefs,
        controller: sync,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3DesktopNav')), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('m3DesktopNav'))).width, M3Tokens.railCompact);
    expect(find.byKey(const Key('m3FloatingDock')), findsNothing);
    expect(find.byKey(const Key('m3PageToday')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mobile renders frosted floating pill dock and navigates cleanly', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final (prefs, sync) = await _seededWorkspace();
    await tester.pumpWidget(
      SyncNotesApp(
        key: const ValueKey('mobile'),
        themeMode: ThemeMode.light,
        prefs: prefs,
        controller: sync,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3DesktopNav')), findsNothing);
    expect(find.byKey(const Key('m3FloatingDock')), findsOneWidget);
    expect(find.byKey(const Key('m3MobileFab')), findsOneWidget);
    expect(find.byKey(const Key('m3PageToday')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('m3Dock-stream')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3PageStream')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('m3Dock-tasks')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3PageTasks')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('m3Dock-schedule')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3PageSchedule')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('m3Dock-files')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3PageFiles')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Switching to Legacy UI requires explicit confirmation and can switch back to M3', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final (prefs, sync) = await _seededWorkspace();
    await tester.pumpWidget(
      SyncNotesApp(themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();

    // Go to M3 Settings
    await tester.tap(find.byKey(const Key('m3Nav-settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3PageSettings')), findsOneWidget);

    // Scroll to the Legacy UI switch button
    await tester.scrollUntilVisible(
      find.byKey(const Key('m3SwitchToLegacy')),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // Tap switch -> confirmation dialog appears; cancel keeps M3
    await tester.tap(find.byKey(const Key('m3SwitchToLegacy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3ConfirmLegacySwitch')), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3WorkspaceShell')), findsOneWidget);
    expect(prefs.getString('settings.ui_mode'), isNot('legacy'));

    // Tap switch -> confirm switches to Legacy AppShell and persists
    await tester.tap(find.byKey(const Key('m3SwitchToLegacy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('m3ConfirmLegacySwitch')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3WorkspaceShell')), findsNothing);
    expect(find.byKey(const Key('sidebarSettings')), findsOneWidget);
    expect(prefs.getString('settings.ui_mode'), 'legacy');

    // In Legacy Settings, 1-click returns to M3 Expressive UI
    await tester.tap(find.byKey(const Key('sidebarSettings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('legacySwitchToM3')), findsOneWidget);
    await tester.tap(find.byKey(const Key('legacySwitchToM3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('m3WorkspaceShell')), findsOneWidget);
    expect(prefs.getString('settings.ui_mode'), 'm3');
  });
}
