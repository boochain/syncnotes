import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Persisted appearance and reading preferences. Not a liquid-glass toggle.
class AppSettings {
  AppSettings(this.prefs);
  final SharedPreferences prefs;

  static const themeKey = 'settings.theme_mode';
  static const notificationsKey = 'settings.notifications';
  static const globalReadKey = 'settings.global_read';

  ThemeMode themeMode() {
    return switch (prefs.getString(themeKey)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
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

  String _readKey(String userId) => 'settings.device_read.$userId';
  String _unreadKey(String userId) => 'settings.device_unread.$userId';

  Set<String> _ids(String key) => (prefs.getStringList(key) ?? const []).toSet();

  Future<void> _setIds(String key, Set<String> ids) => prefs.setStringList(key, ids.toList()..sort());

  bool isDeviceRead(String userId, String id) => _ids(_readKey(userId)).contains(id);

  bool isDeviceUnread(String userId, String id) => _ids(_unreadKey(userId)).contains(id);

  bool appearsUnread(Item item, {String? userId}) {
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
