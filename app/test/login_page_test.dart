import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/app.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('unsigned users see the login form, not the shell', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(SyncNotesApp(
      themeMode: ThemeMode.light,
      prefs: prefs,
      pollInterval: Duration.zero,
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pageLogin')), findsOneWidget);
    expect(find.byKey(const Key('loginServer')), findsOneWidget);
    expect(find.byKey(const Key('loginUsername')), findsOneWidget);
    expect(find.byKey(const Key('loginPassword')), findsOneWidget);
    expect(find.byKey(const Key('loginSubmit')), findsOneWidget);
    expect(find.byKey(const Key('registerSubmit')), findsOneWidget);
    expect(find.byKey(const Key('pageInbox')), findsNothing);
  });
}
