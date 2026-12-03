import 'package:flutter/services.dart';

/// Double-back-to-exit at the shell root, with a short confirmation window.
/// Android back otherwise steps up one level (handled by [AppShell]).
class BackExitController {
  BackExitController({this.window = const Duration(seconds: 2), DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final Duration window;
  final DateTime Function() _clock;
  DateTime? _first;

  /// Returns true when this press should leave the app.
  bool shouldExit() {
    final now = _clock();
    if (_first != null && now.difference(_first!) <= window) {
      _first = null;
      return true;
    }
    _first = now;
    return false;
  }

  void reset() => _first = null;
}

/// Pops the process. No-op on web if the engine ignores it.
Future<void> leaveApp() => SystemNavigator.pop();
