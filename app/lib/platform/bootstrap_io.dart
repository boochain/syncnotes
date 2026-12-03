import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../sync/settings_prefs.dart';
import 'desktop.dart';
import 'share_receive.dart';
import 'single_instance.dart';
import 'support.dart';

/// Desktop tray/window and Android share-in setup. Skipped in widget tests.
Future<void> preparePlatform(SharedPreferences prefs) async {
  if (inFlutterTest) return;
  if (isDesktop) {
    final ok = await SingleInstance.acquire(onActivate: () {
      DesktopShell.instance.showNearTray();
    });
    if (!ok) {
      exit(0);
    }
    final settings = AppSettings(prefs);
    await DesktopShell.instance.init(
      startHidden: settings.startMinimized,
      settings: settings,
    );
  }
  if (isAndroid) {
    await ShareReceiver.init();
  }
}
