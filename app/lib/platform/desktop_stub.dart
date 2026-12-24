import 'package:flutter/material.dart';

import '../sync/settings_prefs.dart';
import 'window_layout.dart';

/// Web / non-IO stub. No tray, no window manager, no autostart.
class DesktopShell {
  static final DesktopShell instance = DesktopShell._();
  DesktopShell._();

  static const Size windowSize = WindowLayout.compact;
  static const Size expandedSize = WindowLayout.expanded;
  static const Size minimumSize = WindowLayout.minimum;

  Future<void> Function()? onQuit;
  VoidCallback? onRestore;
  bool trayAvailable = false;
  final expanded = ValueNotifier<bool>(true);

  static String bundledAssetPath(String executable, String asset, {String? separator}) =>
      WindowLayout.bundledAssetPath(executable, asset, separator: separator ?? '/');

  static bool plausibleBounds(Rect r) => WindowLayout.plausibleBounds(r);

  static Size fitWithin(Size want, {required Size physical, required double devicePixelRatio}) =>
      WindowLayout.fitWithin(want, physical: physical, devicePixelRatio: devicePixelRatio);

  static Size sizeForToggle({required bool expand, required Size current, Size? saved}) =>
      WindowLayout.sizeForToggle(expand: expand, current: current, saved: saved);

  static bool shouldHideOnClose({required bool trayAvailable, required bool closeToTray}) =>
      WindowLayout.shouldHideOnClose(trayAvailable: trayAvailable, closeToTray: closeToTray);

  bool get closeHides => false;

  Future<void> init({required bool startHidden, AppSettings? settings}) async {}

  Future<void> syncWindowTheme(Brightness brightness) async {}

  Future<bool> ensureTray() async => false;

  Future<void> updateUnread(int unread) async {}

  Future<void> toggle() async {}

  Future<void> showNearTray() async {}

  Future<void> toggleExpanded() async {}

  Future<void> applyClosePolicy() async {}

  Future<void> quit() async {}

  static Future<bool> isAutoStartEnabled() async => false;

  static Future<bool> setAutoStart(bool v) async => false;
}
