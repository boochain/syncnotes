
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/sync/app_lock.dart';
import 'package:syncnotes/theme/theme.dart';
import 'package:syncnotes/widgets/app_lock_gate.dart';

/// The PIN check runs on a background isolate, which needs real time.
Future<void> _settle(WidgetTester tester, Finder target, {bool untilPresent = false}) async {
  for (var i = 0; i < 200; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final present = target.evaluate().isNotEmpty;
    if (present == untilPresent) return;
  }
}

void main() {
  test('PIN is stored as a salted hash and verified', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final lock = AppLock(prefs);
    expect(lock.enabled, isFalse);
    await expectLater(lock.setPin('12'), throwsArgumentError);
    await lock.setPin('2468');
    expect(lock.enabled, isTrue);
    expect(prefs.getKeys().any((k) => (prefs.get(k)?.toString() ?? '').contains('2468')), isFalse);
    expect(await lock.verify('2468'), isTrue);
    expect(await lock.verify('2469'), isFalse);
    await lock.clear();
    expect(lock.enabled, isFalse);
    expect(await lock.verify('2468'), isFalse);
  });

  testWidgets('lock screen covers the app until the right PIN is entered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final lock = AppLock(prefs, derive: (pin, salt) async => 'test:$pin:${salt.length}');
    await lock.setPin('1357');
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: AppLockGate(lock: lock, child: const Scaffold(body: Text('内容'))),
    ));
    await tester.pump();
    expect(find.byKey(const Key('appLockScreen')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('appLockPinField')), '0000');
    tester.widget<TextField>(find.byKey(const Key('appLockPinField'))).onSubmitted!('0000');
    final wrong = find.byWidgetPredicate((w) => w is TextField && w.decoration?.errorText == 'PIN 不对');
    await _settle(tester, wrong, untilPresent: true);
    expect(wrong, findsOneWidget);
    await tester.enterText(find.byKey(const Key('appLockPinField')), '1357');
    await tester.tap(find.byKey(const Key('appLockUnlock')));
    await _settle(tester, find.byKey(const Key('appLockScreen')));
    expect(find.byKey(const Key('appLockScreen')), findsNothing);
    expect(find.text('内容'), findsOneWidget);
  });
}
