import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../sync/settings_prefs.dart';
import 'autostart.dart';
import 'single_instance.dart';
import 'support.dart';
import 'window_layout.dart';

/// 桌面端：托盘常驻、关闭到托盘、右下角小窗与常规窗口、开机自启、标题栏深浅色同步。
///
/// Windows 托盘走原生 `syncnotes/win_shell` 通道（tray_manager 在 Shell_NotifyIcon
/// 失败时仍回报成功）。Linux 用 tray_manager + libayatana-appindicator。
class DesktopShell with TrayListener, WindowListener {
  static final DesktopShell instance = DesktopShell._();
  DesktopShell._();

  static const Size windowSize = WindowLayout.compact;
  static const Size expandedSize = WindowLayout.expanded;
  static const Size minimumSize = WindowLayout.minimum;

  /// 退出前调用（例如把本地缓存写完）。
  Future<void> Function()? onQuit;

  /// 从托盘恢复窗口时调用（例如立即触发一次同步 / 重连）。
  VoidCallback? onRestore;

  /// 托盘是否可用；不可用时点关闭直接退出，否则窗口隐藏后就再也找不回来了。
  bool trayAvailable = false;

  AppSettings? _settings;
  String get _mode => expanded.value ? 'expanded' : 'compact';
  int _unread = 0;
  bool _trayListening = false;
  bool _winChannelListening = false;
  bool _sizing = false;
  bool _quitting = false;
  Brightness? _lastBrightness;
  static const _winShell = MethodChannel('syncnotes/win_shell');
  static const _linuxShell = MethodChannel('syncnotes/linux_shell');

  void _ensureWinChannelHandler() {
    if (_winChannelListening || !Platform.isWindows) return;
    _winChannelListening = true;
    _winShell.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onWindowHiddenToTray':
          await _saveBounds();
          break;
        case 'onTrayRestore':
          onRestore?.call();
          break;
        case 'onTrayQuit':
          await quit();
          break;
      }
    });
  }

  /// 同步 Windows DWM / Linux GTK 原生窗口标题栏的白天/黑夜主题状态。
  Future<void> syncWindowTheme(Brightness brightness) async {
    if (_lastBrightness == brightness) return;
    _lastBrightness = brightness;
    final dark = brightness == Brightness.dark;
    try {
      if (Platform.isWindows) {
        await _winShell.invokeMethod<void>('setDarkTitleBar', {'dark': dark});
      } else if (Platform.isLinux) {
        await _linuxShell.invokeMethod<void>('setDarkTitleBar', {'dark': dark});
      }
    } catch (_) {}
  }

  static String bundledAssetPath(String executable, String asset, {String? separator}) =>
      WindowLayout.bundledAssetPath(executable, asset, separator: separator ?? Platform.pathSeparator);

  static String get _trayAsset => Platform.isWindows ? 'assets/tray_icon.ico' : 'assets/tray_icon.png';

  /// Windows 的 LoadImage 读不了 PNG 压缩的 ico。图标必须是按尺寸展开的 BMP。
  static Future<bool> _ensureTrayIcon() async {
    final file = File(bundledAssetPath(Platform.resolvedExecutable, _trayAsset));
    try {
      if (await file.exists() && await file.length() > 0) return true;
      final data = await rootBundle.load(_trayAsset);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      return await file.exists();
    } catch (e) {
      debugPrint('tray icon file: $e');
      return false;
    }
  }

  static bool plausibleBounds(Rect r) => WindowLayout.plausibleBounds(r);

  static Size fitWithin(Size want, {required Size physical, required double devicePixelRatio}) =>
      WindowLayout.fitWithin(want, physical: physical, devicePixelRatio: devicePixelRatio);

  static Size fitToDisplay(Size want) {
    final displays = WidgetsBinding.instance.platformDispatcher.displays;
    if (displays.isEmpty) return want;
    final d = displays.first;
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final viewScale = views.isEmpty ? 0.0 : views.first.devicePixelRatio;
    final scale = d.devicePixelRatio > 0 ? d.devicePixelRatio : (viewScale > 0 ? viewScale : 1.0);
    return fitWithin(want, physical: d.size, devicePixelRatio: scale);
  }

  static Size sizeForToggle({required bool expand, required Size current, Size? saved}) =>
      WindowLayout.sizeForToggle(expand: expand, current: current, saved: saved);

  static bool shouldHideOnClose({required bool trayAvailable, required bool closeToTray}) =>
      WindowLayout.shouldHideOnClose(trayAvailable: trayAvailable, closeToTray: closeToTray);

  Future<bool> _restoreBounds() async {
    final r = _settings?.windowBounds(_mode);
    if (r == null || !plausibleBounds(r)) return false;
    await windowManager.setBounds(r);
    return true;
  }

  Future<void> _saveBounds() async {
    final s = _settings;
    if (s == null) return;
    try {
      final r = await windowManager.getBounds();
      if (plausibleBounds(r)) await s.setWindowBounds(_mode, r);
    } catch (_) {}
  }

  final expanded = ValueNotifier<bool>(true);

  @override
  void onWindowResized() {
    if (_sizing) return;
    _saveBounds();
  }

  @override
  void onWindowMoved() {
    if (_sizing) return;
    _saveBounds();
  }

  Future<void> init({required bool startHidden, AppSettings? settings}) async {
    _settings = settings;
    expanded.value = settings?.windowExpanded ?? true;
    var hidden = startHidden;
    _ensureWinChannelHandler();
    await windowManager.ensureInitialized();
    if (Platform.isWindows) {
      await _ensureTrayIcon();
      await ensureTray();
      try {
        await _winShell.invokeMethod<void>('setStartHidden', {'value': hidden && trayAvailable});
      } catch (_) {}
    }
    final size = fitToDisplay(expanded.value ? expandedSize : windowSize);
    // Do not pass a transparent backgroundColor. A layered Win32 window
    // composites undefined swap-chain alpha as TV static (雪花屏). The native
    // runner keeps an opaque brush and refuses DWM acrylic/mica.
    final opts = WindowOptions(
      size: size,
      minimumSize: minimumSize,
      title: 'SyncNotes',
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.normal,
    );
    try {
      await windowManager.waitUntilReadyToShow(opts, () async {
        try {
          if (!await _restoreBounds()) {
            await windowManager.setAlignment(expanded.value ? Alignment.center : Alignment.bottomRight);
          }
        } catch (e) {
          debugPrint('place window: $e');
        }
        if (Platform.isWindows && hidden && trayAvailable) {
          try {
            await _winShell.invokeMethod<void>('hideToTray');
          } catch (_) {
            await windowManager.hide();
          }
          return;
        }
        // 非 Windows 平台先显示一次，让系统把顶层窗口建出来后再挂托盘。
        await windowManager.show();
        if (!hidden) await windowManager.focus();
      });
    } catch (e) {
      debugPrint('window ready: $e');
      if (!hidden) {
        try {
          await windowManager.show();
          await windowManager.focus();
        } catch (_) {}
      }
    }
    windowManager.addListener(this);
    final trayOk = await ensureTray();
    if (!trayOk && Platform.isWindows) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await ensureTray();
    }
    if (!trayAvailable) {
      // 没有托盘：不能隐藏到托盘，关闭即退出，并且启动时必须显示窗口。
      await windowManager.setPreventClose(false);
      if (hidden) {
        hidden = false;
        if (Platform.isWindows) {
          try {
            await _winShell.invokeMethod<void>('setStartHidden', {'value': false});
            await _winShell.invokeMethod<void>('showFromTray');
          } catch (_) {}
        }
        await windowManager.show();
        await windowManager.focus();
      }
    } else if (hidden) {
      if (Platform.isWindows) {
        try {
          await _winShell.invokeMethod<void>('hideToTray');
        } catch (_) {
          await windowManager.hide();
        }
      } else {
        await windowManager.hide();
      }
    }
    if (Platform.isWindows && (_settings?.autoStart ?? false)) {
      unawaited(AutoStart.repairIfNeeded());
    }
  }

  /// 托盘没起来时（例如用户后来才打开「关闭到托盘」）再试一次。
  Future<bool> ensureTray() async {
    if (trayAvailable) return true;
    if (Platform.isWindows) return _ensureWindowsTray();
    try {
      if (!await _ensureTrayIcon()) return false;
      await trayManager.setIcon(_trayAsset);
      if (!Platform.isLinux) {
        await trayManager.setToolTip(_unread > 0 ? 'SyncNotes · $_unread 未读' : 'SyncNotes');
      }
      await _setMenu(unread: _unread);
      if (!_trayListening) {
        trayManager.addListener(this);
        _trayListening = true;
      }
      trayAvailable = true;
      await applyClosePolicy();
      return true;
    } catch (e) {
      debugPrint('tray unavailable: $e');
      trayAvailable = false;
      return false;
    }
  }

  /// Windows 不用 tray_manager。那个插件不管 Shell_NotifyIcon 成不成功都回报成功。
  Future<bool> _ensureWindowsTray() async {
    _ensureWinChannelHandler();
    try {
      await _ensureTrayIcon();
      final ok = await _winShell.invokeMethod<bool>('startTray') ?? false;
      trayAvailable = ok;
      await applyClosePolicy();
      if (ok) await updateUnread(_unread);
      return ok;
    } catch (e) {
      debugPrint('windows tray: $e');
      trayAvailable = false;
      await applyClosePolicy();
      return false;
    }
  }

  Future<void> _setMenu({required int unread}) async {
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'show', label: unread > 0 ? '显示窗口（$unread 未读）' : '显示窗口'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: '退出'),
    ]));
  }

  Future<void> updateUnread(int unread) async {
    _unread = unread;
    final tip = unread > 0 ? 'SyncNotes · $unread 未读' : 'SyncNotes';
    if (Platform.isWindows) {
      try {
        await _winShell.invokeMethod<void>('setTip', {'text': tip});
      } catch (_) {}
      return;
    }
    try {
      await _setMenu(unread: unread);
      if (!Platform.isLinux) await trayManager.setToolTip(tip);
    } catch (_) {}
  }

  Future<void> toggle() async {
    if (await windowManager.isVisible() && await windowManager.isFocused()) {
      await _saveBounds();
      if (Platform.isWindows && trayAvailable) {
        try {
          await _winShell.invokeMethod<void>('hideToTray');
          return;
        } catch (_) {}
      }
      await windowManager.hide();
    } else {
      await showNearTray();
    }
  }

  Future<void> showNearTray() async {
    if (!await _restoreBounds()) {
      await windowManager.setAlignment(expanded.value ? Alignment.center : Alignment.bottomRight);
    }
    if (Platform.isWindows) {
      try {
        await _winShell.invokeMethod<void>('showFromTray');
        onRestore?.call();
        return;
      } catch (_) {}
    }
    try {
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
    } catch (_) {}
    await windowManager.show();
    await windowManager.focus();
    onRestore?.call();
  }

  /// 在托盘小窗与大窗口（侧边栏 + 页面）之间切换。
  Future<void> toggleExpanded() async {
    if (_sizing) return;
    _sizing = true;
    final want = !expanded.value;
    expanded.value = want;
    await _settings?.setWindowExpanded(want);
    try {
      if (await windowManager.isFullScreen()) await windowManager.setFullScreen(false);
      if (await windowManager.isMaximized()) await windowManager.unmaximize();
      final current = await windowManager.getSize();
      final saved = _settings?.windowBounds(want ? 'expanded' : 'compact');
      final target = fitToDisplay(sizeForToggle(
        expand: want,
        current: current,
        saved: saved == null ? null : Size(saved.width, saved.height),
      ));
      await windowManager.setSize(target);
      if (saved != null && (saved.width - target.width).abs() < 2 && (saved.height - target.height).abs() < 2) {
        await windowManager.setPosition(Offset(saved.left, saved.top));
      } else if (want) {
        await windowManager.center();
      } else {
        await windowManager.setAlignment(Alignment.bottomRight);
      }
    } catch (e) {
      debugPrint('resize window: $e');
    } finally {
      _sizing = false;
      await _saveBounds();
    }
  }

  /// Windows 的关闭在原生代码里处理：托盘在，就藏窗口；托盘不在，就真的退出。
  Future<void> applyClosePolicy() async {
    try {
      if (Platform.isWindows) {
        await windowManager.setPreventClose(false);
        await _winShell.invokeMethod<void>('setCloseToTray', {'value': closeHides});
        return;
      }
      await windowManager.setPreventClose(closeHides);
    } catch (e) {
      debugPrint('close policy: $e');
    }
  }

  static Future<bool> isAutoStartEnabled() => AutoStart.isEnabled();

  static Future<bool> setAutoStart(bool v) => AutoStart.setEnabled(v);

  @override
  void onTrayIconMouseDown() => toggle();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'show':
        await showNearTray();
        break;
      case 'quit':
        await quit();
    }
  }

  Future<void> quit() async {
    if (inFlutterTest) return;
    if (_quitting) return;
    _quitting = true;
    try {
      await _saveBounds();
    } catch (_) {}
    try {
      await onQuit?.call().timeout(const Duration(seconds: 3));
    } catch (_) {}
    try {
      await SingleInstance.release();
    } catch (_) {}
    if (Platform.isWindows) {
      try {
        await _winShell.invokeMethod<void>('quit');
      } catch (_) {}
    }
    try {
      await windowManager.setPreventClose(false);
      if (!Platform.isWindows && trayAvailable) await trayManager.destroy();
      await windowManager.destroy();
    } catch (_) {}
    exit(0);
  }

  bool _closing = false;

  /// 点关闭 → 隐藏到托盘（可在设置里改为直接退出）。
  /// Windows 不走这里：原生窗口过程在插件之前处理 WM_CLOSE。
  /// 其它系统如果藏不住，就退出，不能把窗口留在原地。
  bool get closeHides => shouldHideOnClose(
        trayAvailable: trayAvailable,
        closeToTray: _settings?.closeToTray ?? true,
      );

  @override
  void onWindowClose() {
    if (Platform.isWindows || _closing) return;
    _closing = true;
    final hide = closeHides;
    Future<void>(() async {
      try {
        await _saveBounds();
        if (!hide) {
          await quit();
          return;
        }
        await windowManager.hide();
        if (await windowManager.isVisible()) await quit();
      } finally {
        _closing = false;
      }
    });
  }
}
