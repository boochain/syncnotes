import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Compile-time flag. flutter test does not always pass this as a dart-define,
/// so runtime checks should also use [inFlutterTest].
const bool kFlutterTest = bool.fromEnvironment('FLUTTER_TEST');

/// True in widget / integration tests. Safe on web (no dart:io).
bool get inFlutterTest {
  if (kFlutterTest) return true;
  try {
    return WidgetsBinding.instance.runtimeType.toString().contains('Test');
  } catch (_) {
    return false;
  }
}

/// Windows / Linux / macOS desktop shells. False on web even if the user-agent looks like a desktop OS.
bool get isDesktop =>
    !kIsWeb &&
    !inFlutterTest &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

bool get isAndroid => !kIsWeb && !inFlutterTest && defaultTargetPlatform == TargetPlatform.android;
