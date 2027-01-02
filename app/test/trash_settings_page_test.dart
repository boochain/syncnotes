import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/pages/trash_page.dart';
import 'package:syncnotes/sync/backup.dart';
import 'package:syncnotes/sync/backup_io.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/settings_prefs.dart';

SyncController signedSync(SharedPreferences prefs, {BackupIo? backupIo}) {
  return SyncController(
    prefs: prefs,
    pollInterval: Duration.zero,
    backupIo: backupIo ?? MemoryBackupIo(),
  )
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
    ..status = SyncStatus.offline
    ..trashRetentionDays = 30;
}

Item note(String id, {Lifecycle life = Lifecycle.active, String title = 't'}) {
  return Item(
    id: id,
    type: 'note',
    revision: 1,
    lifecycle: life,
    payload: {'title': title},
    updatedAt: 1,
  );
}

Future<void> wideApp(WidgetTester tester, SyncController sync, SharedPreferences prefs) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
    themeMode: ThemeMode.light,
    prefs: prefs,
    controller: sync,
    pollInterval: Duration.zero,
  ));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('trash lists, searches, restores and asks before purge', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signedSync(prefs);
    addTearDown(sync.dispose);
    sync.items['keep'] = note('keep', title: '还在的笔记');
    sync.items['gone'] = note('gone', life: Lifecycle.trashed, title: '已删草稿');
    sync.items['other'] = note('other', life: Lifecycle.trashed, title: '旧照片');

    await wideApp(tester, sync, prefs);
    await tester.tap(find.byKey(const Key('sidebarTrash')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageTrash')), findsOneWidget);
    expect(find.textContaining('将在备份与回收站里程碑接入'), findsNothing);
    expect(find.byKey(const Key('trashRetention')), findsOneWidget);
    expect(find.textContaining('30 天'), findsWidgets);
    expect(find.byKey(const Key('trashItem-gone')), findsOneWidget);
    expect(find.byKey(const Key('trashItem-other')), findsOneWidget);
    expect(find.byKey(const Key('trashItem-keep')), findsNothing);
    expect(find.byType(Checkbox), findsNothing);

    await tester.tap(find.byKey(const Key('trashSearchToggle')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('trashSearch')), '草稿');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trashItem-gone')), findsOneWidget);
    expect(find.byKey(const Key('trashItem-other')), findsNothing);

    await tester.enterText(find.byKey(const Key('trashSearch')), '');
    await tester.pumpAndSettle();

    // Tapping a row opens the item menu with Restore / Permanent Delete.
    await tester.tap(find.byKey(const Key('trashItem-gone')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('trashRestore-gone')));
    await tester.pumpAndSettle();
    expect(sync.items['gone']!.lifecycle, Lifecycle.active);

    // Selection mode: toggle select, pick item, purge selected with confirmation.
    await tester.tap(find.byKey(const Key('trashSelectToggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('trashCheck-other')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('trashPurgeSelected')));
    await tester.pumpAndSettle();
    expect(find.text('永久删除'), findsWidgets);
    await tester.tap(find.byKey(const Key('trashPurgeConfirm')));
    await tester.pumpAndSettle();
    expect(sync.items['other']!.lifecycle, Lifecycle.purged);
  });

  testWidgets('trash back exits selection before leaving the page', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final sync = signedSync(prefs);
    addTearDown(sync.dispose);
    sync.items['gone'] = note('gone', life: Lifecycle.trashed, title: '已删草稿');

    await wideApp(tester, sync, prefs);
    await tester.tap(find.byKey(const Key('sidebarTrash')));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const Key('trashItem-gone')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trashCheck-gone')), findsOneWidget);
    expect(find.byKey(const Key('trashRestoreSelected')), findsOneWidget);

    final state = tester.state<TrashPageState>(find.byType(TrashPage));
    expect(state.handleBack(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trashRestoreSelected')), findsNothing);
    expect(find.byKey(const Key('pageTrash')), findsOneWidget);
    expect(state.handleBack(), isFalse);
  });

  testWidgets('settings replaces the placeholder and can export a real backup pack', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final io = MemoryBackupIo();
    final sync = signedSync(prefs, backupIo: io);
    addTearDown(sync.dispose);
    sync.items['n1'] = note('n1', title: '第一篇');
    sync.items['n2'] = note('n2', life: Lifecycle.trashed, title: '回收站里的');

    await wideApp(tester, sync, prefs);
    await tester.tap(find.byKey(const Key('sidebarSettings')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageSettings')), findsOneWidget);
    expect(find.byKey(const Key('settingsExampleDialog')), findsNothing);
    expect(find.text('打开示例对话框'), findsNothing);
    expect(find.byKey(const Key('settingsBackup')), findsOneWidget);
    expect(find.byKey(const Key('settingsExport')), findsOneWidget);
    expect(find.byKey(const Key('settingsRestore')), findsOneWidget);
    expect(find.byKey(const Key('settingsClearCache')), findsOneWidget);
    expect(find.byKey(const Key('settingsNotifications')), findsOneWidget);
    expect(find.byKey(const Key('settingsGlobalRead')), findsOneWidget);
    expect(find.textContaining('思源黑体'), findsWidgets);

    await tester.ensureVisible(find.byKey(const Key('settingsExport')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsExport')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsExportConfirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('workSuccess')), findsOneWidget);
    expect(io.lastSaved, isNotNull);
    final pack = decodeBackupZip(io.lastSaved!);
    expect(pack.manifest.format, backupFormat);
    expect(pack.items.map((i) => i.id).toSet(), {'n1', 'n2'});
    await tester.tap(find.byKey(const Key('workClose')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('settingsSyncNow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsSyncNow')));
    await tester.pumpAndSettle();
    // Offline signed-in session: immediate sync reports the offline queue, not a resend-all.
    expect(find.byKey(const Key('workError')), findsOneWidget);
    expect(find.textContaining('把本地已有内容再发一遍'), findsNothing);
    await tester.tap(find.byKey(const Key('workClose')));
    await tester.pumpAndSettle();
  });

  testWidgets('restore shows a confirmation, progress and an error when offline', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final pack = encodeBackupZip(BackupPack.build(items: [note('n1', title: '恢复来的')], source: 'test', now: 1));
    final io = MemoryBackupIo(nextPick: (name: 'syncnotes-backup-9-ada.zip', bytes: pack));
    final sync = signedSync(prefs, backupIo: io);
    addTearDown(sync.dispose);

    await wideApp(tester, sync, prefs);
    await tester.tap(find.byKey(const Key('sidebarSettings')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('settingsRestore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsRestore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsRestoreConfirm')));
    await tester.pumpAndSettle();
    // Skip the pre-restore backup.
    await tester.tap(find.text('跳过'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('workError')), findsOneWidget);
    expect(find.textContaining('恢复需要已登录'), findsOneWidget);
  });

  test('theme, notification and read-mode preferences persist', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs);
    expect(settings.themeMode(), ThemeMode.system);
    expect(settings.notificationsEnabled, isTrue);
    expect(settings.globalRead, isFalse);
    await settings.setThemeMode(ThemeMode.dark);
    await settings.setNotificationsEnabled(false);
    await settings.setGlobalRead(true);
    final again = AppSettings(prefs);
    expect(again.themeMode(), ThemeMode.dark);
    expect(again.notificationsEnabled, isFalse);
    expect(again.globalRead, isTrue);
  });

  test('device read state hides unread without writing a sync mutation', () async {
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettings(prefs);
    final item = Item(
      id: 'n1',
      type: 'message',
      revision: 1,
      payload: const {'title': 'hi', 'unread': true},
    );
    expect(settings.appearsUnread(item, userId: 'u1'), isTrue);
    await settings.markReadLocal('u1', 'n1');
    expect(settings.appearsUnread(item, userId: 'u1'), isFalse);
    expect(item.payload['unread'], isTrue);
  });

  testWidgets('660px window never shows duplicate titles across destinations', (tester) async {
    tester.view.physicalSize = const Size(660, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = await SharedPreferences.getInstance();
    final sync = signedSync(prefs);
    addTearDown(sync.dispose);
    await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
      themeMode: ThemeMode.light,
      prefs: prefs,
      controller: sync,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();

    Future<void> visit(String sidebarKey, String label) async {
      await tester.tap(find.byKey(const Key('openDrawer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(sidebarKey)).last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pageTitle')), findsNothing, reason: '$label should not duplicate title at 660px');
      expect(
        find.descendant(of: find.byKey(const Key('narrowTitle')), matching: find.text(label)),
        findsOneWidget,
      );
    }

    expect(find.byKey(const Key('pageTitle')), findsNothing);
    await visit('sidebarTasks', '任务');
    await visit('sidebarTransfers', '传输');
    await visit('sidebarTrash', '回收站');
    await visit('sidebarSettings', '设置');
  });

  testWidgets('change password dialog is centered and validates empty input', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = await SharedPreferences.getInstance();
    final sync = signedSync(prefs);
    addTearDown(sync.dispose);
    await tester.pumpWidget(SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
      themeMode: ThemeMode.light,
      prefs: prefs,
      controller: sync,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sidebarSettings')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('settingsChangePassword')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsChangePassword')));
    await tester.pumpAndSettle();

    final cardRect = tester.getRect(find.byKey(const Key('changePasswordSubmit')));
    // Centered on 1280px viewport (not pinned near left edge x=260).
    expect(cardRect.center.dx, greaterThan(480));

    await tester.tap(find.byKey(const Key('changePasswordSubmit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('changePasswordError')), findsOneWidget);
  });
}
