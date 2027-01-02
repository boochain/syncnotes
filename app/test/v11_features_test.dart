import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/editor/page_editor.dart';
import 'package:syncnotes/l10n/strings.dart';
import 'package:syncnotes/sync/backup.dart';
import 'package:syncnotes/sync/controller.dart';
import 'package:syncnotes/sync/inbox.dart';
import 'package:syncnotes/sync/models.dart';
import 'package:syncnotes/sync/session.dart';
import 'package:syncnotes/sync/transfers.dart';
import 'package:syncnotes/theme/typography.dart';
import 'package:syncnotes/update/updater.dart';
import 'package:syncnotes/widgets/user_avatar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FontTokens.activePreset = AppFontPreset.noto;
    AppI18n.setLocaleMode(AppLocaleMode.zh);
  });

  tearDown(() {
    FontTokens.activePreset = AppFontPreset.noto;
    AppI18n.setLocaleMode(AppLocaleMode.zh);
  });

  test('font presets switch FontTokens.family while keeping Noto Sans SC default', () {
    expect(FontTokens.family, 'Noto Sans SC');
    FontTokens.activePreset = AppFontPreset.wenkai;
    expect(FontTokens.family, 'SyncNotes WenKai');
    expect(FontTokens.activeFallback.first, 'SyncNotes WenKai');
    expect(FontTokens.activeFallback.contains('Noto Sans SC'), isTrue);
    FontTokens.activePreset = AppFontPreset.system;
    expect(FontTokens.family, isNot('Segoe UI Variable Text'));
    FontTokens.activePreset = AppFontPreset.noto;
    expect(FontTokens.family, 'Noto Sans SC');
  });

  test('CenteredHeader uses proportional 16px AppText.title scale', () {
    expect(AppText.title.size, 16);
    expect(AppText.title.lineHeight, 22);
    expect(AppText.display.size, 24);
  });

  test('bilingual i18n switches live between Simplified Chinese and English', () {
    AppI18n.setLocaleMode(AppLocaleMode.zh);
    expect(tr('收件箱', 'Inbox'), '收件箱');
    expect(typeLabel('note'), '笔记');
    AppI18n.setLocaleMode(AppLocaleMode.en);
    expect(tr('收件箱', 'Inbox'), 'Inbox');
    expect(typeLabel('note'), 'Note');
  });

  test('transfer diagnostics map HTTP 413, 502, 404, and network errors cleanly', () {
    expect(diagnoseTransferError('HTTP 413 Payload Too Large'), contains('413'));
    expect(diagnoseTransferError('502 Bad Gateway'), contains('502/504'));
    expect(diagnoseTransferError('404 Not Found'), contains('404'));
    expect(diagnoseTransferError('SocketException: Connection reset'), contains('网络'));
    AppI18n.setLocaleMode(AppLocaleMode.en);
    expect(diagnoseTransferError('HTTP 413 Payload Too Large'), contains('Reverse proxy'));
  });

  test('compareSemver and UpdateService detect server hot updates accurately', () async {
    expect(compareSemver('0.9.3', '0.9.2'), greaterThan(0));
    expect(compareSemver('v0.9.2+35', '0.9.2'), 0);
    expect(compareSemver('0.9.1', '0.9.2'), lessThan(0));

    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/health')) {
        return http.Response(jsonEncode({'version': '9.9.9', 'protocol': 'syncnotes-9'}), 200);
      }
      if (req.url.path.endsWith('/v1/updates')) {
        return http.Response(
          jsonEncode({
            'server_version': '9.9.9',
            'protocol': 'syncnotes-9',
            'assets': [
              {
                'name': 'SyncNotes-v9.9.9-android.apk',
                'platform': 'android',
                'size': 71000000,
                'sha256': 'a' * 64,
                'path': '/v1/updates/SyncNotes-v9.9.9-android.apk',
              },
              {
                'name': 'SyncNotes-windows-x64.zip',
                'platform': 'windows',
                'size': 28000000,
                'sha256': 'b' * 64,
                'path': '/v1/updates/SyncNotes-windows-x64.zip',
              },
              {
                'name': 'SyncNotes-linux-x64.tar.gz',
                'platform': 'linux',
                'size': 24000000,
                'sha256': 'c' * 64,
                'path': '/v1/updates/SyncNotes-linux-x64.tar.gz',
              },
            ],
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });
    final updater = UpdateService(client: mock);
    addTearDown(updater.dispose);
    await updater.checkForUpdates(serverUrl: 'https://notes.example.com');
    expect(updater.phase, UpdatePhase.available);
    expect(updater.available?.version, '9.9.9');
    expect(updater.available?.source, 'server');
  });

  testWidgets('custom user avatar syncs via user_profile without leaking into inbox or trash', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ben',
        accessToken: 'a',
        accessExpiresAt: 0,
        refreshToken: 'r',
        deviceId: 'd1',
        deviceName: 'Desktop',
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);

    await sync.setUserAvatar(colorHex: '2E9E66');
    expect(sync.userAvatarColor, '2E9E66');
    final inbox = selectInboxItems(items: sync.items, kindMatches: (_) => true);
    expect(inbox.any((i) => i.id == SyncController.userProfileItemId), isFalse);
    expect(selectTrashItems(items: sync.items.values).any((i) => i.id == SyncController.userProfileItemId), isFalse);
    expect(sync.visible().any((i) => i.id == SyncController.userProfileItemId), isFalse);

    await tester.pumpWidget(
      SyncNotesApp(initialUiMode: AppUiMode.legacy, themeMode: ThemeMode.light, prefs: prefs, controller: sync, pollInterval: Duration.zero),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UserAvatar), findsWidgets);

    // Switch to English via Settings -> Appearance
    await tester.tap(find.byKey(const Key('sidebarSettings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lang-en')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Inbox'), findsWidgets);

    // Switch font preset to WenKai
    final wenkaiFinder = find.byKey(const Key('font-wenkai'));
    await tester.ensureVisible(wenkaiFinder);
    await tester.tap(wenkaiFinder);
    await tester.pumpAndSettle();
    expect(FontTokens.activePreset, AppFontPreset.wenkai);
    expect(FontTokens.family, 'SyncNotes WenKai');
  });

  testWidgets('Notion-grade PageEditor renders inside-box callout, code header copy, and floating format dock', (tester) async {
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    final sync = SyncController(prefs: prefs, pollInterval: Duration.zero)
      ..ready = true
      ..session = Session(
        serverUrl: 'http://127.0.0.1:7700',
        userId: 'u1',
        username: 'ben',
        accessToken: 'a',
        accessExpiresAt: 0,
        refreshToken: 'r',
        deviceId: 'd1',
        deviceName: 'Desktop',
      )
      ..status = SyncStatus.offline;
    addTearDown(sync.dispose);

    final page = Item(
      id: 'p1',
      type: 'page',
      revision: 1,
      createdAt: 1,
      payload: {'title': '架构设计笔记'},
    );
    sync.items['p1'] = page;
    sync.items['b1'] = Item(
      id: 'b1',
      type: 'block',
      parentId: 'p1',
      revision: 1,
      createdAt: 2,
      payload: {'block_type': 'callout', 'text': '关键提示写在框内', 'emoji': '💡', 'order': 1000},
    );
    sync.items['b2'] = Item(
      id: 'b2',
      type: 'block',
      parentId: 'p1',
      revision: 1,
      createdAt: 3,
      payload: {'block_type': 'code', 'text': 'cargo test --all', 'language': 'rust', 'order': 2000},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageEditor(sync: sync, item: page, onClose: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('codeCopy-b2')), findsOneWidget);
    expect(find.text('rust'), findsOneWidget);
    expect(find.byKey(const Key('calloutIcon-b1')), findsOneWidget);
    expect(find.byKey(const Key('editorStats')), findsOneWidget);
    expect(find.byKey(const Key('fmtBold')), findsOneWidget);
  });
}
