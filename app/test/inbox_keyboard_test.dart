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
  testWidgets('Ctrl+F opens inbox search even while the composer has focus', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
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
    await tester.tap(find.byKey(const Key('inboxComposer')));
    await tester.pumpAndSettle();
    // Send with Enter: the composer keeps focus for the next message.
    await tester.enterText(find.byKey(const Key('inboxComposer')), '第二条');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byKey(const Key('inboxComposer')));
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.text, isEmpty);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inboxSearch')), findsOneWidget);
  });
}
