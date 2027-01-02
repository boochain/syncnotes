import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optional PIN that locks the app's screen on this device.
///
/// Only a salted, stretched hash of the PIN is stored. This gates the UI; it
/// does not encrypt local data (the project keeps storage unencrypted).
typedef PinDeriver = Future<String> Function(String pin, List<int> salt);

class AppLock {
  AppLock(this.prefs, {PinDeriver? derive}) : _deriveOverride = derive;
  final SharedPreferences prefs;
  final PinDeriver? _deriveOverride;

  static const _hashKey = 'settings.app_lock.hash';
  static const _saltKey = 'settings.app_lock.salt';
  static const _iterations = 60000;

  bool get enabled => (prefs.getString(_hashKey) ?? '').isNotEmpty;

  static bool validPin(String pin) => RegExp(r'^\d{4,12}$').hasMatch(pin);

  /// PBKDF2 on a background isolate in the app (the pure-Dart KDF would stall
  /// the UI thread). Widget tests inject a synchronous deriver: isolates do
  /// not complete inside their fake-async zone.
  Future<String> _derive(String pin, List<int> salt) =>
      _deriveOverride?.call(pin, salt) ?? compute(_derivePin, (pin, salt));

  Future<void> setPin(String pin) async {
    if (!validPin(pin)) throw ArgumentError('PIN 需要 4–12 位数字');
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = await _derive(pin, salt);
    await prefs.setString(_saltKey, base64Encode(salt));
    await prefs.setString(_hashKey, hash);
  }

  Future<void> clear() async {
    await prefs.remove(_hashKey);
    await prefs.remove(_saltKey);
  }

  Future<bool> verify(String pin) async {
    final stored = prefs.getString(_hashKey);
    final salt = prefs.getString(_saltKey);
    if (stored == null || stored.isEmpty || salt == null) return false;
    final candidate = await _derive(pin, base64Decode(salt));
    if (candidate.length != stored.length) return false;
    var diff = 0;
    for (var i = 0; i < stored.length; i++) {
      diff |= stored.codeUnitAt(i) ^ candidate.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// PBKDF2 on a background isolate: the pure-Dart KDF takes seconds on the UI
/// thread.
Future<String> _derivePin((String, List<int>) args) async {
  final (pin, salt) = args;
  final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: AppLock._iterations, bits: 256);
  final key = await kdf.deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
  return base64Encode(await key.extractBytes());
}
