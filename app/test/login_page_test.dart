import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';
import 'package:syncnotes/sync/settings_prefs.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('unsigned users see the login form, not the shell', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
        themeMode: ThemeMode.light,
        prefs: prefs,
        pollInterval: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageLogin')), findsOneWidget);
    expect(find.byKey(const Key('loginServer')), findsOneWidget);
    expect(find.byKey(const Key('loginUsername')), findsOneWidget);
    expect(find.byKey(const Key('loginPassword')), findsOneWidget);
    expect(find.byKey(const Key('loginSubmit')), findsOneWidget);
    expect(find.byKey(const Key('registerSubmit')), findsOneWidget);
    expect(find.byKey(const Key('pageInbox')), findsNothing);
  });

  testWidgets(
    'login card scrolls instead of overflowing on a short phone with the keyboard up',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        SyncNotesApp(
      initialUiMode: AppUiMode.legacy,
          themeMode: ThemeMode.dark,
          prefs: prefs,
          pollInterval: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('pageLogin')), findsOneWidget);
      expect(tester.takeException(), isNull);
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('showRecover')),
        48,
        scrollable: scrollable,
      );
      await tester.tap(find.byKey(const Key('showRecover')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('loginRecoveryCode')),
        48,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('loginRecoveryCode')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
