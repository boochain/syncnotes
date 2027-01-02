import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/calendar/dates.dart';
import 'package:syncnotes/calendar/model.dart';
import 'package:syncnotes/editor/page_editor.dart';
import 'package:syncnotes/studio/studio_theme.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/tasks/model.dart';

Future<(SharedPreferences, SyncController)> _seedStudioController() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final client = MockClient((req) async => http.Response('{}', 200));
  final sync = SyncController(prefs: prefs, httpClient: client, pollInterval: Duration.zero, liveUpdates: false);
  sync.session = Session(
    serverUrl: 'https://demo.syncnotes.test',
    userId: 'u1',
    username: 'ben',
    deviceId: 'd1',
    deviceName: 'Test',
    accessToken: 'tok_a',
    accessExpiresAt: DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch,
    refreshToken: 'tok_r',
    cursor: 'r:1',
  );
  sync.status = SyncStatus.online;
  sync.ready = true;
  final now = DateTime.now().millisecondsSinceEpoch;
  final today = dateOnly(DateTime.now());
  sync.items['n1'] = Item(
    id: 'n1',
    type: 'note',
    revision: 1,
    payload: const {'title': '产品架构路线图', 'body': '多栏分屏与极简设计规范'},
    updatedAt: now,
    createdAt: now,
  );
  sync.items['t1'] = Item(
    id: 't1',
    type: 'task',
    revision: 1,
    payload: TaskRecord(
      id: 't1',
      title: '打磨桌面端三栏笔记体验',
      dueAt: today.millisecondsSinceEpoch,
      allDay: true,
      importance: TaskImportance.high,
    ).toPayload(),
    updatedAt: now,
    createdAt: now,
  );
  sync.items['e1'] = Item(
    id: 'e1',
    type: calendarItemType,
    revision: 1,
    payload: {
      ...CalendarEntry(
        id: 'e1',
        title: '季度产品评审',
        role: CalendarRole.event,
        startDate: today,
        allDay: false,
        startTime: '14:00',
      ).toPayload(),
      'title': '季度产品评审',
      'text': '季度产品评审',
    },
    updatedAt: now,
    createdAt: now,
  );
  sync.items['f1'] = Item(
    id: 'f1',
    type: 'file',
    revision: 1,
    payload: const {'name': 'design-spec.pdf', 'size': 204800, 'blob_id': 'blob_1'},
    updatedAt: now,
    createdAt: now,
  );
  return (prefs, sync);
}

void main() {
  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Studio defaults on launch, renders Desktop 3-pane Notes, Split Tasks, Full-Bleed Calendar & 2-col Settings', (tester) async {
    final (prefs, sync) = await _seedStudioController();
    setViewport(tester, const Size(1440, 900));

    await tester.pumpWidget(
      SyncNotesApp(
        themeMode: ThemeMode.light,
        prefs: prefs,
        controller: sync,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();

    // Desktop sidebar expanded (224px) + Today workspace + zero mobile bottom bar.
    expect(find.byKey(const Key('studioWorkspaceShell')), findsOneWidget);
    expect(find.byKey(const Key('studioSidebar')), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('studioSidebar'))).width, StudioTokens.sidebarExpanded);
    expect(find.byKey(const Key('studioMobileTabBar')), findsNothing);
    expect(find.byKey(const Key('studioPageToday')), findsOneWidget);

    // Collapse & expand sidebar cleanly.
    await tester.tap(find.byKey(const Key('studioSidebarToggle')));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('studioSidebar'))).width, StudioTokens.sidebarCompact);
    await tester.tap(find.byKey(const Key('studioSidebarToggle')));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('studioSidebar'))).width, StudioTokens.sidebarExpanded);

    // Notes 3-column Master-Detail mounts live PageEditor alongside the master list!
    await tester.tap(find.byKey(const Key('studioNav-notes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('studioPageNotes')), findsOneWidget);
    expect(find.byType(PageEditor), findsOneWidget);

    // Tasks Master-Detail mounts live Task Inspector alongside the task list!
    await tester.tap(find.byKey(const Key('studioNav-tasks')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('studioPageTasks')), findsOneWidget);
    expect(find.byKey(const Key('studioTaskInspector')), findsOneWidget);

    // Full-Bleed Calendar displays real readable event title pill inside the month grid!
    await tester.tap(find.byKey(const Key('studioNav-calendar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('studioPageCalendar')), findsOneWidget);
    expect(find.text('季度产品评审'), findsAtLeastNWidgets(1));

    // Files Master-Detail & Trash render cleanly.
    await tester.tap(find.byKey(const Key('studioNav-files')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('studioPageFiles')), findsOneWidget);
    expect(find.text('design-spec.pdf'), findsAtLeastNWidgets(1));

    await tester.tap(find.byKey(const Key('studioNav-trash')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('studioPageTrash')), findsOneWidget);

    // Settings 2-column & live 3-skin switching (Minimal -> Apple -> Material 3)
    await tester.tap(find.byKey(const Key('studioNav-settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('studioPageSettings')), findsOneWidget);
    expect(find.byKey(const Key('studioStyleSwitcher')), findsOneWidget);

    await tester.tap(find.byKey(const Key('studioStyle-apple')));
    await tester.pumpAndSettle();
    expect(AppSettings(prefs).studioStyle(), StudioStyle.apple);

    await tester.tap(find.byKey(const Key('studioStyle-material')));
    await tester.pumpAndSettle();
    expect(AppSettings(prefs).studioStyle(), StudioStyle.material);

    await tester.tap(find.byKey(const Key('studioStyle-minimal')));
    await tester.pumpAndSettle();
    expect(AppSettings(prefs).studioStyle(), StudioStyle.minimal);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Studio Tablet (760px) uses compact 60px left rail with no mobile tab bar', (tester) async {
    final (prefs, sync) = await _seedStudioController();
    setViewport(tester, const Size(760, 900));

    await tester.pumpWidget(
      SyncNotesApp(
        themeMode: ThemeMode.light,
        prefs: prefs,
        controller: sync,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('studioSidebar')), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('studioSidebar'))).width, StudioTokens.sidebarCompact);
    expect(find.byKey(const Key('studioMobileTabBar')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Studio Mobile (390px) uses clean 50px top bar + native 4-tab bottom bar', (tester) async {
    final (prefs, sync) = await _seedStudioController();
    setViewport(tester, const Size(390, 844));

    await tester.pumpWidget(
      SyncNotesApp(
        themeMode: ThemeMode.dark,
        prefs: prefs,
        controller: sync,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('studioSidebar')), findsNothing);
    expect(find.byKey(const Key('studioMobileTabBar')), findsOneWidget);
    expect(find.byKey(const Key('studioMobileCreateBtn')), findsOneWidget);
    expect(find.byKey(const Key('studioPageToday')), findsOneWidget);

    for (final (tab, page) in const [
      ('studioTab-notes', 'studioPageNotes'),
      ('studioTab-tasks', 'studioPageTasks'),
      ('studioTab-calendar', 'studioPageCalendar'),
      ('studioTab-today', 'studioPageToday'),
    ]) {
      await tester.tap(find.byKey(Key(tab)));
      await tester.pumpAndSettle();
      expect(find.byKey(Key(page)), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows native NEVER activates BackdropFilter blur (snow-screen guard)', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    bool? blurAllowed;
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildStudioTheme(Brightness.light),
          home: Builder(
            builder: (ctx) {
              blurAllowed = StudioTokens.allowBlur(ctx, enabled: true);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(blurAllowed, isFalse);
  });
}
