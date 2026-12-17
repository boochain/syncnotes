import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> testExecutable(Future<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loader = FontLoader('Noto Sans SC');
  loader.addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'));
  loader.addFont(rootBundle.load('assets/fonts/NotoSansSC-Medium.ttf'));
  loader.addFont(rootBundle.load('assets/fonts/NotoSansSC-SemiBold.ttf'));
  await loader.load();
  SharedPreferences.setMockInitialValues({});
  await testMain();
}
