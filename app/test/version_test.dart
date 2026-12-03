import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/version.dart';

void main() {
  test('product version is 0.9.0 and matches pubspec versionName', () {
    expect(appVersion, '0.9.0');
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      RegExp(r'^version:\s*0\.9\.0\+33\s*$', multiLine: true).hasMatch(pubspec),
      isTrue,
      reason: 'pubspec.yaml must stay at 0.9.0+33 until a later formal release',
    );
  });
}
