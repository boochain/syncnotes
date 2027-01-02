import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';
import '../studio/studio_theme.dart';
import '../theme/typography.dart';
import 'models.dart';

/// Active UI generation. Defaults to the clean-sheet Studio UI (with selectable
/// Minimal / Apple / Material 3 design skins inside Settings); legacy UI remains
/// available only if explicitly switched in code/tests.
enum AppUiMode { studio, legacy }

String uiModeWire(AppUiMode mode) => switch (mode) {
  AppUiMode.studio => 'studio',
  AppUiMode.legacy => 'legacy',
};

AppUiMode uiModeFromWire(String? raw) => switch (raw) {
  'legacy' => AppUiMode.legacy,
  _ => AppUiMode.studio,
};

/// Curated Apple System accent colors for the Apple HIG UI style.
enum AppleAccent { blue, indigo, purple, green, orange, graphite }

String appleAccentWire(AppleAccent accent) => accent.name;

AppleAccent appleAccentFromWire(String? raw) {
  for (final v in AppleAccent.values) {
    if (v.name == raw) return v;
  }
  return AppleAccent.blue;
}

/// Curated Google Material You tonal seed palettes for the M3 Expressive UI.
enum M3SeedPalette { googleBlue, sageGreen, indigo, terracotta, graphite }

String m3SeedWire(M3SeedPalette seed) => seed.name;

M3SeedPalette m3SeedFromWire(String? raw) {
  for (final v in M3SeedPalette.values) {
    if (v.name == raw) return v;
  }
  return M3SeedPalette.googleBlue;
}

/// Persisted appearance and reading preferences. Not a liquid-glass toggle.
class AppSettings {
  AppSettings(this.prefs);
  final SharedPreferences prefs;

  static const themeKey = 'settings.theme_mode';
  static const wallpaperKey = 'settings.wallpaper';
  static const notificationsKey = 'settings.notifications';
  static const globalReadKey = 'settings.global_read';
  static const fontPresetKey = 'settings.font_preset';
  static const localeModeKey = 'settings.locale_mode';
  static const autoUpdateCheckKey = 'settings.auto_update_check';
  static const uiModeKey = 'settings.ui_mode';
  static const studioStyleKey = 'settings.studio_style';
  static const studioAccentKey = 'settings.studio_accent';
  static const m3SeedKey = 'settings.m3_seed';
  static const m3FrostedKey = 'settings.m3_frosted';
  static const appleAccentKey = 'settings.apple_accent';

  AppUiMode uiMode() => uiModeFromWire(prefs.getString(uiModeKey));

  Future<void> setUiMode(AppUiMode mode) => prefs.setString(uiModeKey, uiModeWire(mode));

  StudioStyle studioStyle() => studioStyleFromWire(prefs.getString(studioStyleKey));

  Future<void> setStudioStyle(StudioStyle style) => prefs.setString(studioStyleKey, studioStyleWire(style));

  StudioAccent studioAccent() => studioAccentFromWire(prefs.getString(studioAccentKey));

  Future<void> setStudioAccent(StudioAccent accent) => prefs.setString(studioAccentKey, studioAccentWire(accent));

  M3SeedPalette m3Seed() => m3SeedFromWire(prefs.getString(m3SeedKey));

  Future<void> setM3Seed(M3SeedPalette seed) => prefs.setString(m3SeedKey, m3SeedWire(seed));

  AppleAccent appleAccent() => appleAccentFromWire(prefs.getString(appleAccentKey));

  Future<void> setAppleAccent(AppleAccent accent) => prefs.setString(appleAccentKey, appleAccentWire(accent));

  bool get m3Frosted => prefs.getBool(m3FrostedKey) ?? true;

  Future<void> setM3Frosted(bool value) => prefs.setBool(m3FrostedKey, value);

  AppFontPreset fontPreset() => fontPresetFromWire(prefs.getString(fontPresetKey));

  Future<void> setFontPreset(AppFontPreset preset) =>
      prefs.setString(fontPresetKey, fontPresetWire(preset));

  AppLocaleMode localeMode() => localeModeFromWire(prefs.getString(localeModeKey));

  Future<void> setLocaleMode(AppLocaleMode mode) =>
      prefs.setString(localeModeKey, localeModeWire(mode));

  bool get autoUpdateCheck => prefs.getBool(autoUpdateCheckKey) ?? true;

  Future<void> setAutoUpdateCheck(bool value) =>
      prefs.setBool(autoUpdateCheckKey, value);

  String? avatarDataFor(String userId) {
    final v = prefs.getString('settings.avatar_data.$userId');
    return v == null || v.isEmpty ? null : v;
  }

  Future<void> setAvatarDataFor(String userId, String? base64Png) {
    final k = 'settings.avatar_data.$userId';
    if (base64Png == null || base64Png.isEmpty) return prefs.remove(k);
    return prefs.setString(k, base64Png);
  }

  String? avatarColorFor(String userId) {
    final v = prefs.getString('settings.avatar_color.$userId');
    return v == null || v.isEmpty ? null : v;
  }

  Future<void> setAvatarColorFor(String userId, String? hex) {
    final k = 'settings.avatar_color.$userId';
    if (hex == null || hex.isEmpty) return prefs.remove(k);
    return prefs.setString(k, hex);
  }

  ThemeMode themeMode() {
    return switch (prefs.getString(themeKey)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  String? get wallpaperPath {
    final value = prefs.getString(wallpaperKey);
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Future<void> setWallpaper(String? path) {
    if (path == null || path.isEmpty) return prefs.remove(wallpaperKey);
    return prefs.setString(wallpaperKey, path);
  }

  Future<void> setThemeMode(ThemeMode mode) {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    return prefs.setString(themeKey, value);
  }

  bool get notificationsEnabled => prefs.getBool(notificationsKey) ?? true;

  Future<void> setNotificationsEnabled(bool value) => prefs.setBool(notificationsKey, value);

  /// When true, marking a row read or unread is written into the synced payload.
  /// When false (the default, 按设备), read state stays on this device.
  bool get globalRead => prefs.getBool(globalReadKey) ?? false;

  Future<void> setGlobalRead(bool value) => prefs.setBool(globalReadKey, value);


  static const closeToTrayKey = 'close_to_tray';
  static const startMinimizedKey = 'start_minimized';
  static const autoStartKey = 'auto_start';
  static const windowExpandedKey = 'window_expanded';

  /// 桌面：点关闭按钮时隐藏到托盘（默认开）还是直接退出。
  bool get closeToTray => prefs.getBool(closeToTrayKey) ?? true;

  Future<void> setCloseToTray(bool value) => prefs.setBool(closeToTrayKey, value);

  /// 桌面：登录后启动只留托盘图标。没有托盘时启动必须显示窗口。
  bool get startMinimized => prefs.getBool(startMinimizedKey) ?? false;

  Future<void> setStartMinimized(bool value) => prefs.setBool(startMinimizedKey, value);

  /// 桌面：开机 / 登录自启。自启命令不加 --hidden，由 [startMinimized] 决定是否藏进托盘。
  bool get autoStart => prefs.getBool(autoStartKey) ?? false;

  Future<void> setAutoStart(bool value) => prefs.setBool(autoStartKey, value);

  /// 桌面窗口用侧边栏布局。默认开；收起为小窗后记住。
  bool get windowExpanded => prefs.getBool(windowExpandedKey) ?? true;

  Future<void> setWindowExpanded(bool value) => prefs.setBool(windowExpandedKey, value);

  /// 桌面：记住窗口位置和大小（[mode] = compact / expanded），单位是逻辑像素。
  Rect? windowBounds(String mode) {
    final v = prefs.getStringList('window_$mode');
    if (v == null || v.length != 4) return null;
    final n = v.map(double.tryParse).toList();
    if (n.any((e) => e == null)) return null;
    return Rect.fromLTWH(n[0]!, n[1]!, n[2]!, n[3]!);
  }

  Future<void> setWindowBounds(String mode, Rect r) => prefs.setStringList(
        'window_$mode',
        [r.left, r.top, r.width, r.height].map((e) => e.toStringAsFixed(0)).toList(),
      );

  String _readKey(String userId) => 'settings.device_read.$userId';
  String _unreadKey(String userId) => 'settings.device_unread.$userId';

  Set<String> _ids(String key) => (prefs.getStringList(key) ?? const []).toSet();

  Future<void> _setIds(String key, Set<String> ids) => prefs.setStringList(key, ids.toList()..sort());

  bool isDeviceRead(String userId, String id) => _ids(_readKey(userId)).contains(id);

  bool isDeviceUnread(String userId, String id) => _ids(_unreadKey(userId)).contains(id);

  bool appearsUnread(Item item, {String? userId}) {
    if (globalRead) return item.payload['unread'] == true;
    if (userId != null && isDeviceUnread(userId, item.id)) return true;
    if (userId != null && isDeviceRead(userId, item.id)) return false;
    return item.payload['unread'] == true;
  }

  Future<void> markReadLocal(String userId, String id) async {
    final read = _ids(_readKey(userId))..add(id);
    final unread = _ids(_unreadKey(userId))..remove(id);
    await _setIds(_readKey(userId), read);
    await _setIds(_unreadKey(userId), unread);
  }

  Future<void> markUnreadLocal(String userId, String id) async {
    final read = _ids(_readKey(userId))..remove(id);
    final unread = _ids(_unreadKey(userId))..add(id);
    await _setIds(_readKey(userId), read);
    await _setIds(_unreadKey(userId), unread);
  }
}
