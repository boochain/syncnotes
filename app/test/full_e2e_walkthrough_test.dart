import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/l10n/strings.dart';
import 'package:syncnotes/pages/calendar_editor.dart';
import 'package:syncnotes/pages/task_editor.dart';
import 'package:syncnotes/platform/open_path.dart';
import 'package:syncnotes/platform/save_file.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/disk_blob_store.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/transfers.dart';
import 'package:syncnotes/theme/typography.dart';

import 'support/test_server.dart';

final _samplePng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

void main() {
  final bin = TestServer.binaryOrSkip();
  if (bin == null) {
    test('full real-server app walkthrough', () {}, skip: 'no syncnotes-server binary');
    return;
  }

  late TestServer server;
  late IOClient ioClient;

  setUpAll(() async {
    HttpOverrides.global = RealHttp();
    ioClient = IOClient(HttpClient()..idleTimeout = const Duration(milliseconds: 1));
    server = await TestServer.start(bin);
  });

  tearDownAll(() async {
    await server.stop();
    ioClient.close();
  });

  setUp(() {
    HttpOverrides.global = RealHttp();
    SharedPreferences.setMockInitialValues({});
    FontTokens.activePreset = AppFontPreset.noto;
    AppI18n.setLocaleMode(AppLocaleMode.zh);
  });

  tearDown(() {
    FileUploadPickHook.debugPick = null;
    SaveFileHook.debugSave = null;
    OpenPathHook.debugOpen = null;
    FontTokens.activePreset = AppFontPreset.noto;
    AppI18n.setLocaleMode(AppLocaleMode.zh);
  });

  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() predicate, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (predicate()) return;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Advance UI animations cleanly while allowing real network futures to finish.
  Future<void> settle(WidgetTester tester, {int steps = 6}) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('Full real-server end-to-end walkthrough across Inbox, Files, Notes, Tasks, Calendar, Trash, Settings, and Mobile', (tester) async {
    HttpOverrides.global = RealHttp();
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dir1 = Directory.systemTemp.createTempSync('sn-walk-dev1-');
    addTearDown(() {
      if (dir1.existsSync()) dir1.deleteSync(recursive: true);
    });
    final prefs1 = await SharedPreferences.getInstance();
    final sync1 = SyncController(
      prefs: prefs1,
      httpClient: ioClient,
      pollInterval: Duration.zero,
      wsPingInterval: Duration.zero,
      files: DiskBlobStore(dir1),
      deviceName: 'Desktop-QA',
    )..restoreLocal();
    addTearDown(sync1.dispose);

    // 1. Register via real LoginPage UI
    await tester.pumpWidget(
      SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
        themeMode: ThemeMode.light,
        prefs: prefs1,
        controller: sync1,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('loginServer')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('loginServer')), server.baseUrl);
    await tester.enterText(find.byKey(const Key('loginUsername')), 'walkuser');
    await tester.enterText(find.byKey(const Key('loginPassword')), 'Password123!');
    await tester.tap(find.byKey(const Key('registerSubmit')));
    await tester.pump();
    await pumpUntil(
      tester,
      () => find.byKey(const Key('ackRecoveryCode')).evaluate().isNotEmpty || find.byKey(const Key('loginError')).evaluate().isNotEmpty,
    );
    if (find.byKey(const Key('loginError')).evaluate().isNotEmpty) {
      fail('Register failed: ${tester.widget<Text>(find.byKey(const Key('loginError'))).data}');
    }
    await tester.tap(find.byKey(const Key('ackRecoveryCode')));
    await tester.pump();
    await pumpUntil(tester, () => find.byKey(const Key('pageInbox')).evaluate().isNotEmpty && sync1.status == SyncStatus.online);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);

    // 2. Inbox: send 2 messages, create folder, search, switch canvas/list
    await tester.enterText(find.byKey(const Key('inboxComposer')), '测试消息一');
    await tester.pump();
    await tester.tap(find.byKey(const Key('inboxSend')));
    await tester.pump();
    await pumpUntil(tester, () => sync1.outbox.isEmpty && find.text('测试消息一').evaluate().isNotEmpty);
    expect(find.text('测试消息一'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('inboxComposer')), '测试消息二');
    await tester.pump();
    await tester.tap(find.byKey(const Key('inboxSend')));
    await tester.pump();
    await pumpUntil(tester, () => sync1.outbox.isEmpty && find.text('测试消息二').evaluate().isNotEmpty);
    expect(find.text('测试消息二'), findsOneWidget);

    // Create folder
    await tester.tap(find.byKey(const Key('inboxCreate')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inboxCreateFolder')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('folderNameField')), '工作资料');
    await tester.tap(find.byKey(const Key('folderCreateSubmit')));
    await tester.pump();
    await pumpUntil(tester, () => sync1.outbox.isEmpty && sync1.status == SyncStatus.online && find.text('工作资料').evaluate().isNotEmpty);
    await settle(tester);
    expect(find.text('工作资料'), findsOneWidget);

    // Open folder & breadcrumb return
    await tester.tap(find.text('工作资料'));
    await settle(tester);
    expect(find.byKey(const Key('inboxBreadcrumb')), findsOneWidget);
    await tester.tap(find.byKey(const Key('inboxCrumbRoot')));
    await settle(tester);

    // Toggle Canvas & back to List
    await tester.tap(find.byKey(const Key('inboxViewCanvas')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inboxViewList')));
    await settle(tester);

    // Search
    await tester.tap(find.byKey(const Key('inboxSearchToggle')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('inboxSearch')), '消息二');
    await settle(tester);
    expect(find.text('测试消息二'), findsOneWidget);
    expect(find.text('测试消息一'), findsNothing);
    await tester.tap(find.byKey(const Key('inboxSearchToggle')));
    await settle(tester);

    // 3. Upload REAL files (txt + png) via Transfers page
    final txtBytes = Uint8List.fromList(utf8.encode('SyncNotes real file content 中文测试 12345'));
    final tmpTxt = File('${dir1.path}${Platform.pathSeparator}qa-doc.txt')..writeAsBytesSync(txtBytes);
    final tmpPng = File('${dir1.path}${Platform.pathSeparator}qa-photo.png')..writeAsBytesSync(_samplePng);
    FileUploadPickHook.debugPick = () async => [
      XFile(tmpTxt.path, name: 'qa-doc.txt', mimeType: 'text/plain'),
      XFile(tmpPng.path, name: 'qa-photo.png', mimeType: 'image/png'),
    ];

    await tester.tap(find.byKey(const Key('sidebarTransfers')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('transfersUpload')));
    await tester.pump();
    await pumpUntil(
      tester,
      () =>
          sync1.transfers.jobs.length == 2 &&
          sync1.transfers.jobs.every((j) => j.phase == TransferPhase.done) &&
          sync1.items.values.where((i) => i.type == 'file' && i.payload['blob_id'] != null).length == 2 &&
          sync1.outbox.isEmpty,
    );
    await settle(tester);

    expect(find.text('qa-doc.txt'), findsOneWidget);
    expect(find.text('qa-photo.png'), findsOneWidget);
    expect(find.textContaining('仅元数据'), findsNothing);
    expect(find.textContaining('补充文件'), findsNothing);
    expect(find.byKey(const Key('transferIssueBanner')), findsNothing);

    // Go back to Inbox -> check Files filter & preview image
    await tester.tap(find.byKey(const Key('sidebarInbox')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inboxFilter-files')));
    await settle(tester);
    expect(find.text('qa-doc.txt'), findsOneWidget);
    expect(find.text('qa-photo.png'), findsOneWidget);

    // Open image file info dialog & verify real image preview + save exact bytes
    String? savedName;
    Uint8List? savedBytes;
    SaveFileHook.debugSave = (name, bytes, mime) async {
      savedName = name;
      savedBytes = bytes;
      return '/tmp/$name';
    };
    await tester.tap(find.text('qa-photo.png'));
    await tester.pump();
    await pumpUntil(tester, () => find.byKey(const Key('fileImagePreview')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('fileInfoDialog')), findsOneWidget);
    expect(find.byKey(const Key('fileImagePreview')), findsOneWidget);
    await tester.tap(find.byKey(const Key('fileSaveAsButton')));
    await tester.pump();
    await pumpUntil(tester, () => savedBytes != null);
    await settle(tester);
    expect(savedName, 'qa-photo.png');
    expect(savedBytes, equals(_samplePng));

    await tester.tap(find.byKey(const Key('inboxFilter-all')));
    await settle(tester);

    // 4. Notes: create Note A & Note B, switch directly in sidebar, exit via sidebar Inbox
    await tester.tap(find.byKey(const Key('inboxCreate')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inboxCreateNote')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('noteTitleField')), '项目周报');
    await tester.tap(find.byKey(const Key('noteCreateSubmit')));
    await tester.pump();
    await pumpUntil(tester, () => find.byKey(const Key('pageNoteEditor')).evaluate().isNotEmpty && sync1.outbox.isEmpty);
    await settle(tester);
    expect(find.byKey(const Key('pageNoteEditor')), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const Key('pageNoteEditor'))).dx, 260);
    expect(tester.widget<TextField>(find.byKey(const Key('noteTitle'))).controller?.text, '项目周报');

    // Create Note B via sidebar new page button
    await tester.tap(find.byKey(const Key('sidebarNewPage')));
    await settle(tester);
    if (find.byKey(const Key('noteTitleField')).evaluate().isNotEmpty) {
      await tester.enterText(find.byKey(const Key('noteTitleField')), '会议纪要');
      await tester.tap(find.byKey(const Key('noteCreateSubmit')));
      await tester.pump();
    } else {
      await pumpUntil(tester, () => sync1.items.values.where((i) => i.type == 'page').length == 2);
      await settle(tester);
      await tester.enterText(find.byKey(const Key('noteTitle')), '会议纪要');
      await tester.tap(find.byKey(const Key('noteSave')));
      await tester.pump();
    }
    await pumpUntil(tester, () => sync1.items.values.any((i) => i.type == 'page' && i.displayTitle == '会议纪要') && sync1.outbox.isEmpty);
    await settle(tester);

    // Switch directly from Note B to Note A in sidebar
    final noteA = sync1.items.values.firstWhere((i) => i.type == 'page' && i.displayTitle == '项目周报');
    await tester.tap(find.byKey(Key('pageTree-${noteA.id}')));
    await settle(tester);
    expect(tester.widget<TextField>(find.byKey(const Key('noteTitle'))).controller?.text, '项目周报');

    // Click Inbox in sidebar -> exits standalone editor back to Inbox
    await tester.tap(find.byKey(const Key('sidebarInbox')));
    await settle(tester);
    expect(find.byKey(const Key('pageNoteEditor')), findsNothing);
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);

    // 5. Tasks: create task -> auto-opens standalone TaskEditor, close, verify in list, reopen
    await tester.tap(find.byKey(const Key('sidebarTasks')));
    await settle(tester);
    expect(find.byKey(const Key('pageTasks')), findsOneWidget);
    await tester.tap(find.byKey(const Key('taskCreate')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('taskTitleField')), '买咖啡');
    await tester.pump();
    await tester.tap(find.byKey(const Key('taskCreateSubmit')));
    await tester.pump();
    await pumpUntil(tester, () => find.byKey(const Key('taskEditor')).evaluate().isNotEmpty && sync1.outbox.isEmpty);
    await settle(tester);
    expect(find.byKey(const Key('taskEditor')), findsOneWidget);
    expect(tester.getTopLeft(find.byType(TaskEditor)).dx, 260);
    await tester.tap(find.byKey(const Key('taskBack')));
    await settle(tester);
    expect(find.byKey(const Key('taskEditor')), findsNothing);
    expect(find.text('买咖啡'), findsOneWidget);
    await tester.tap(find.text('买咖啡'));
    await settle(tester);
    expect(find.byKey(const Key('taskEditor')), findsOneWidget);
    await tester.tap(find.byKey(const Key('taskBack')));
    await settle(tester);
    expect(find.byKey(const Key('taskEditor')), findsNothing);

    // 6. Calendar: open Calendar, standalone CalendarEditor, natural language dialog, switch views
    await tester.tap(find.byKey(const Key('sidebarCalendar')));
    await settle(tester);
    expect(find.byKey(const Key('pageCalendar')), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendarCreate')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('calendarRole-event')));
    await settle(tester);
    expect(find.byType(CalendarEditor), findsOneWidget);
    expect(tester.getTopLeft(find.byType(CalendarEditor)).dx, 260);
    expect(find.byKey(const Key('calendarTitleField')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('calendarTitleField')), '团队评审');
    await tester.pump();
    await tester.tap(find.byKey(const Key('calendarEditorBack')));
    await tester.pump();
    await pumpUntil(tester, () => sync1.items.values.any((i) => i.type == 'calendar' && i.displayTitle == '团队评审') && sync1.outbox.isEmpty);
    await settle(tester);
    expect(find.byKey(const Key('calendarTitleField')), findsNothing);

    // Calendar natural-language creation dialog (exercises StatefulWidget promptText disposal)
    await tester.tap(find.byKey(const Key('calendarCreate')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('calendarNatural')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('calendarSentence')), '明天下午3点产品例会');
    await tester.tap(find.byKey(const Key('calendarSentenceSubmit')));
    await tester.pump();
    await pumpUntil(
      tester,
      () => sync1.items.values.any((i) => i.type == 'calendar' && i.displayTitle.contains('产品例会')) && sync1.outbox.isEmpty,
    );
    await settle(tester);

    // Switch Calendar views: Week -> Agenda -> Month
    await tester.tap(find.byKey(const Key('calendarView-week')));
    await settle(tester);
    expect(find.byKey(const Key('calendarWeekView')), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendarView-agenda')));
    await settle(tester);
    expect(find.byKey(const Key('calendarAgenda')), findsOneWidget);
    await tester.tap(find.byKey(const Key('calendarView-month')));
    await settle(tester);
    expect(find.byKey(const Key('calendarMonthGrid')), findsOneWidget);

    // 7. Trash: trash a message, visit Trash, restore via real UI selection bar
    final msg2 = sync1.items.values.firstWhere((i) => i.bodyText == '测试消息二');
    await tester.runAsync(() => sync1.trashItem(msg2.id));
    await pumpUntil(tester, () => sync1.outbox.isEmpty);
    await tester.tap(find.byKey(const Key('sidebarTrash')));
    await settle(tester);
    expect(find.byKey(const Key('pageTrash')), findsOneWidget);
    expect(find.text('测试消息二'), findsOneWidget);
    await tester.tap(find.byKey(const Key('trashSelectToggle')));
    await settle(tester);
    await tester.tap(find.byKey(Key('trashItem-${msg2.id}')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('trashRestoreSelected')));
    await tester.pump();
    await pumpUntil(tester, () => sync1.outbox.isEmpty && sync1.items[msg2.id]?.lifecycle == Lifecycle.active);
    await settle(tester);
    expect(find.text('测试消息二'), findsNothing);

    // 8. Settings: theme, font, language, change-password dialog, reconnect, check update
    await tester.tap(find.byKey(const Key('sidebarSettings')));
    await settle(tester);
    expect(find.byKey(const Key('pageSettings')), findsOneWidget);
    await tester.tap(find.byKey(Key('theme-${ThemeMode.dark}')));
    await settle(tester);
    await tester.tap(find.byKey(Key('theme-${ThemeMode.light}')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('font-wenkai')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('font-noto')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('lang-en')));
    await settle(tester);
    expect(find.text('Settings'), findsWidgets);
    await tester.tap(find.byKey(const Key('lang-zh')));
    await settle(tester);
    expect(find.text('设置'), findsWidgets);
    final settingsScroll = find.descendant(
      of: find.byKey(const Key('pageSettings')),
      matching: find.byType(Scrollable),
    );
    final reconnectRow = find.byKey(const Key('settingsReconnect'));
    await tester.scrollUntilVisible(reconnectRow, 200, scrollable: settingsScroll);
    await settle(tester);
    await tester.tap(reconnectRow);
    await tester.pump();
    await pumpUntil(tester, () => find.text('完成').evaluate().isNotEmpty && sync1.status == SyncStatus.online);
    await tester.tap(find.text('完成'));
    await settle(tester);

    // Open & cancel Change Password dialog (verifies _ChangePasswordCard disposal)
    final changePwBtn = find.byKey(const Key('settingsChangePassword'));
    await tester.scrollUntilVisible(changePwBtn, 200, scrollable: settingsScroll);
    await settle(tester);
    await tester.tap(changePwBtn);
    await settle(tester);
    expect(find.byKey(const Key('changePasswordCurrent')), findsOneWidget);
    await tester.tap(find.text('取消'));
    await settle(tester);
    expect(find.byKey(const Key('changePasswordCurrent')), findsNothing);

    // 9. CRITICAL SECOND DEVICE FRESH LOGIN & INBOX PULL WITH FILES!
    final dir2 = Directory.systemTemp.createTempSync('sn-walk-dev2-');
    addTearDown(() {
      if (dir2.existsSync()) dir2.deleteSync(recursive: true);
    });
    SharedPreferences.setMockInitialValues({});
    final prefs2 = await SharedPreferences.getInstance();
    final sync2 = SyncController(
      prefs: prefs2,
      httpClient: ioClient,
      pollInterval: Duration.zero,
      wsPingInterval: Duration.zero,
      files: DiskBlobStore(dir2),
      deviceName: 'Device2-QA',
    );
    addTearDown(sync2.dispose);
    await tester.runAsync(() async {
      sync2.restoreLocal();
      await sync2.login(server: server.baseUrl, username: 'walkuser', password: 'Password123!');
    });

    // CRITICAL ASSERTIONS:
    // - All messages, folder, notes, tasks, calendar, and BOTH files pulled cleanly!
    expect(sync2.items.values.any((i) => i.bodyText == '测试消息一'), isTrue);
    expect(sync2.items.values.any((i) => i.bodyText == '测试消息二'), isTrue);
    expect(sync2.items.values.any((i) => i.isFolder && i.displayTitle == '工作资料'), isTrue);
    expect(sync2.items.values.any((i) => i.type == 'calendar' && i.displayTitle == '团队评审'), isTrue);
    expect(sync2.items.values.where((i) => i.type == 'file').length, 2);
    // - ZERO auto-downloads triggered by pulling Inbox!
    expect(sync2.transfers.jobs, isEmpty);

    // Mount Device 2 UI on Mobile 412x915 and verify Inbox + On-demand Image Preview + Save As + Fullscreen Editor!
    tester.view.physicalSize = const Size(412, 915);
    await tester.pumpWidget(
      SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
        key: const ValueKey('device2'),
        themeMode: ThemeMode.light,
        prefs: prefs2,
        controller: sync2,
        pollInterval: Duration.zero,
      ),
    );
    await settle(tester);
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);
    expect(find.text('qa-doc.txt'), findsOneWidget);
    expect(find.text('qa-photo.png'), findsOneWidget);

    // Tap qa-photo.png on Device 2 -> _BlobImagePreview downloads on demand & renders!
    await tester.tap(find.text('qa-photo.png'));
    await settle(tester);
    expect(find.byKey(const Key('fileInfoDialog')), findsOneWidget);
    await pumpUntil(tester, () => find.byKey(const Key('fileImagePreview')).evaluate().isNotEmpty);
    await tester.tap(find.text('关闭'));
    await settle(tester);
    expect(find.byKey(const Key('fileInfoDialog')), findsNothing);

    // Tap qa-doc.txt on Device 2 -> Save As -> triggers on-demand download & verifies exact bytes!
    savedName = null;
    savedBytes = null;
    await tester.tap(find.text('qa-doc.txt'));
    await settle(tester);
    expect(find.byKey(const Key('fileInfoDialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('fileSaveAsButton')));
    await tester.pump();
    await pumpUntil(tester, () => savedBytes != null);
    await settle(tester);
    expect(savedName, 'qa-doc.txt');
    expect(savedBytes, equals(txtBytes));
    expect(sync2.transfers.jobs.where((j) => j.direction == TransferDirection.download && j.phase == TransferPhase.done), hasLength(2));

    // Also test mobile clearCacheAndResync while files exist -> STILL ZERO auto-downloads!
    await tester.runAsync(() => sync2.clearCacheAndResync());
    await settle(tester);
    expect(sync2.items.values.where((i) => i.type == 'file').length, 2);
    expect(
      sync2.transfers.jobs.where((j) => j.phase == TransferPhase.active || j.phase == TransferPhase.queued),
      isEmpty,
    );

    // Mobile drawer -> open Note A -> verify 100% fullscreen (no narrowTitle overlapping!) -> back to Inbox
    await tester.tap(find.byKey(const Key('openDrawer')));
    await settle(tester);
    await tester.tap(find.byKey(Key('pageTree-${noteA.id}')));
    await settle(tester);
    expect(find.byKey(const Key('pageNoteEditor')), findsOneWidget);
    expect(find.byKey(const Key('narrowTitle')), findsNothing);
    expect(tester.getSize(find.byKey(const Key('pageNoteEditor'))), const Size(412, 915));
    await tester.tap(find.byKey(const Key('noteBack')));
    await settle(tester);
    expect(find.byKey(const Key('pageNoteEditor')), findsNothing);
    expect(find.byKey(const Key('pageInbox')), findsOneWidget);

    // Mobile drawer -> visit Tasks, Calendar, Transfers, Settings cleanly with zero layout overflows
    for (final nav in [
      ('sidebarTasks', 'pageTasks'),
      ('sidebarCalendar', 'pageCalendar'),
      ('sidebarTransfers', 'pageTransfers'),
      ('sidebarSettings', 'pageSettings'),
    ]) {
      await tester.tap(find.byKey(const Key('openDrawer')));
      await settle(tester);
      await tester.tap(find.byKey(Key(nav.$1)));
      await settle(tester);
      expect(find.byKey(Key(nav.$2)), findsOneWidget);
    }
  });
}
