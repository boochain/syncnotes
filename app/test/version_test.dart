import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/version.dart';

void main() {
  test('product version is 0.9.12 and matches pubspec versionName', () {
    expect(appVersion, '0.9.12');
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      RegExp(r'^version:\s*0\.9\.12\+45\s*$', multiLine: true).hasMatch(pubspec),
      isTrue,
      reason: 'pubspec.yaml must match appVersion 0.9.12+45',
    );
  });
}
