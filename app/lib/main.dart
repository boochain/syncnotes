import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'platform/bootstrap.dart';
import 'sync/settings_prefs.dart';
import 'theme/font_loader.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Guard against uncaught Flutter/platform async exceptions terminating the
  // process silently (e.g., native picker or network race conditions).
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('SyncNotes FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('SyncNotes unhandled async error: $error\n$stack');
    return true;
  };
  // Keep system chrome consistent; UTF-8 is Dart's default for all strings.
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
  ));
  if (kIsWeb) {
    // Prevent the browser's native right-click menu from stacking on top of
    // SyncNotes's own context menus.
    unawaited(BrowserContextMenu.disableContextMenu());
  }
  final prefs = await SharedPreferences.getInstance();
  final fontPreset = AppSettings(prefs).fontPreset();
  await preparePlatform(prefs);
  // Load only the primary Regular weight before frame 1 so Web first paint
  // never stalls on ~22 MB of extra weights / secondary font families.
  await AppFonts.ensurePrimaryLoaded(fontPreset);
  runApp(SyncNotesApp(prefs: prefs));
  unawaited(AppFonts.loadSecondaryWeights(fontPreset));
  unawaited(postRunPlatform(prefs));
}
