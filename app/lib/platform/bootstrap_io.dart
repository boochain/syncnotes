import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sync/settings_prefs.dart';
import 'desktop.dart';
import 'share_receive.dart';
import 'single_instance.dart';
import 'support.dart';

/// Pre-runApp platform check: fast single-instance guard on desktop and
/// Android share-in registration. Never blocks runApp() on window/tray I/O so
/// Windows always paints Frame 1 without hanging on a white Win32 surface.
Future<void> preparePlatform(SharedPreferences prefs) async {
  if (inFlutterTest) return;
  if (isDesktop) {
    final ok = await SingleInstance.acquire(onActivate: () {
      DesktopShell.instance.showNearTray();
    }).timeout(const Duration(seconds: 2), onTimeout: () => true);
    if (!ok) {
      exit(0);
    }
  }
  if (isAndroid) {
    await ShareReceiver.init();
  }
}

/// Desktop window bounds, tray icon, and autostart setup after Frame 1 has
/// been scheduled so the UI never freezes behind a blank white window.
Future<void> postRunPlatform(SharedPreferences prefs) async {
  if (inFlutterTest || !isDesktop) return;
  try {
    await WidgetsBinding.instance.endOfFrame;
  } catch (_) {}
  final settings = AppSettings(prefs);
  try {
    await DesktopShell.instance
        .init(
          startHidden: settings.startMinimized,
          settings: settings,
        )
        .timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('desktop shell init: $e');
  }
}
