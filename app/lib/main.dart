import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'platform/bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  await preparePlatform(prefs);
  runApp(SyncNotesApp(prefs: prefs));
  unawaited(postRunPlatform(prefs));
}
