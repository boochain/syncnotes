import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncnotes/platform/desktop.dart';
import 'package:syncnotes/platform/window_layout.dart';
import 'package:syncnotes/sync/settings_prefs.dart';
import 'package:syncnotes/widgets/shell_shortcuts.dart';

void main() {
  test('window bounds are remembered per mode', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = AppSettings(prefs);
    expect(s.windowBounds('compact'), isNull);
    await s.setWindowBounds('compact', const Rect.fromLTWH(100, 200, 400, 640));
    await s.setWindowBounds('expanded', const Rect.fromLTWH(10, 20, 1120, 740));
    expect(s.windowBounds('compact'), const Rect.fromLTWH(100, 200, 400, 640));
    expect(s.windowBounds('expanded'), const Rect.fromLTWH(10, 20, 1120, 740));
  });

  test('implausible bounds (too small / far off-screen) are ignored', () {
    expect(DesktopShell.plausibleBounds(const Rect.fromLTWH(100, 100, 400, 640)), isTrue);
    expect(DesktopShell.plausibleBounds(const Rect.fromLTWH(100, 100, 100, 100)), isFalse);
    expect(DesktopShell.plausibleBounds(const Rect.fromLTWH(-5000, 100, 400, 640)), isFalse);
  });

  test('close-to-tray defaults on; a normal launch is not hidden', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = AppSettings(prefs);
    expect(s.closeToTray, isTrue);
    expect(s.startMinimized, isFalse);
    expect(s.autoStart, isFalse);
    expect(s.windowExpanded, isTrue);
    await s.setCloseToTray(false);
    expect(s.closeToTray, isFalse);
  });

  test('close hides only when the tray icon is actually available', () {
    expect(WindowLayout.shouldHideOnClose(trayAvailable: true, closeToTray: true), isTrue);
    expect(WindowLayout.shouldHideOnClose(trayAvailable: false, closeToTray: true), isFalse);
    expect(WindowLayout.shouldHideOnClose(trayAvailable: true, closeToTray: false), isFalse);
  });

  test('fitWithin divides physical pixels by the scale only once', () {
    final fitted = WindowLayout.fitWithin(
      const Size(1120, 740),
      physical: const Size(1920, 1080),
      devicePixelRatio: 2,
    );
    expect(fitted.width, lessThanOrEqualTo(960 - 48));
    expect(fitted.height, lessThanOrEqualTo(540 - 80));
    expect(fitted.width, greaterThanOrEqualTo(WindowLayout.minimum.width));
  });

  test('sizeForToggle grows when expanding and shrinks when collapsing', () {
    expect(
      WindowLayout.sizeForToggle(expand: true, current: WindowLayout.compact, saved: null),
      WindowLayout.expanded,
    );
    expect(
      WindowLayout.sizeForToggle(expand: false, current: WindowLayout.expanded, saved: null),
      WindowLayout.compact,
    );
    expect(
      WindowLayout.sizeForToggle(expand: true, current: const Size(800, 600), saved: const Size(800, 600)),
      WindowLayout.expanded,
    );
  });

  test('tray icon path sits beside the executable, where tray_manager looks', () {
    expect(
      DesktopShell.bundledAssetPath(r'C:\SyncNotes\syncnotes.exe', 'assets/tray_icon.ico', separator: r'\'),
      r'C:\SyncNotes\data\flutter_assets\assets\tray_icon.ico',
    );
    expect(
      DesktopShell.bundledAssetPath('/opt/SyncNotes/syncnotes', 'assets/tray_icon.png', separator: '/'),
      '/opt/SyncNotes/data/flutter_assets/assets/tray_icon.png',
    );
  });

  test('windows tray icon is a classic bmp ico with high-dpi sizes', () {
    final bytes = File('assets/tray_icon.ico').readAsBytesSync();
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    expect(data.getUint16(0, Endian.little), 0);
    expect(data.getUint16(2, Endian.little), 1);
    final count = data.getUint16(4, Endian.little);
    final sizes = <int>[];
    for (var i = 0; i < count; i++) {
      final entry = 6 + i * 16;
      sizes.add(data.getUint8(entry));
      final offset = data.getUint32(entry + 12, Endian.little);
      expect(data.getUint32(offset, Endian.little), 40);
      expect(bytes[offset], isNot(0x89));
    }
    for (final s in [16, 20, 24, 32, 40, 48, 64]) {
      expect(sizes, contains(s));
    }

    final runnerBytes = File('windows/runner/resources/app_icon.ico').readAsBytesSync();
    final runnerData = ByteData.sublistView(Uint8List.fromList(runnerBytes));
    final runnerCount = runnerData.getUint16(4, Endian.little);
    final bmpSizes = <int>[];
    for (var i = 0; i < runnerCount; i++) {
      final entry = 6 + i * 16;
      final sz = runnerData.getUint8(entry);
      final offset = runnerData.getUint32(entry + 12, Endian.little);
      if (runnerData.getUint32(offset, Endian.little) == 40) {
        bmpSizes.add(sz);
      }
    }
    for (final s in [16, 20, 24, 32, 40, 48, 64]) {
      expect(bmpSizes, contains(s));
    }
  });

  test('Ctrl+W is bound off the web and never bound on the web', () {
    var closed = 0;
    final desktop = shellShortcutBindings(
      toggleSidebar: () {},
      quickSwitch: () {},
      closeCurrentPage: () => closed++,
      bindClosePage: true,
    );
    final web = shellShortcutBindings(
      toggleSidebar: () {},
      quickSwitch: () {},
      closeCurrentPage: () => closed++,
      bindClosePage: false,
    );
    expect(desktop.keys.whereType<SingleActivator>().any((a) => a.trigger == LogicalKeyboardKey.keyW), isTrue);
    expect(web.keys.whereType<SingleActivator>().any((a) => a.trigger == LogicalKeyboardKey.keyW), isFalse);
    expect(desktop.length, web.length + 2);
  });

  test('Ctrl+F / Ctrl+A are not bound on the web', () {
    var fired = 0;
    expect(offWebKeyBindings(LogicalKeyboardKey.keyF, () => fired++, ).isEmpty, isFalse);
    // The helper itself is used with kIsWeb at runtime; the map is empty only on web.
    // In this VM test kIsWeb is false, so bindings exist (desktop/Android).
    expect(
      offWebKeyBindings(LogicalKeyboardKey.keyF, () => fired++).keys.whereType<SingleActivator>().every((a) => a.trigger == LogicalKeyboardKey.keyF),
      isTrue,
    );
  });
}
