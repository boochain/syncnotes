import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keyboard shortcuts shared by all clients.
///
/// Ctrl / Cmd + W closes the current page on desktop and Android.
/// It must not be bound on web — that would steal the browser's close-tab shortcut.
Map<ShortcutActivator, VoidCallback> shellShortcutBindings({
  required VoidCallback toggleSidebar,
  required VoidCallback quickSwitch,
  required VoidCallback closeCurrentPage,
  bool? bindClosePage,
}) {
  final close = bindClosePage ?? !kIsWeb;
  return {
    const SingleActivator(LogicalKeyboardKey.backslash, control: true): toggleSidebar,
    const SingleActivator(LogicalKeyboardKey.backslash, meta: true): toggleSidebar,
    const SingleActivator(LogicalKeyboardKey.keyK, control: true): quickSwitch,
    const SingleActivator(LogicalKeyboardKey.keyK, meta: true): quickSwitch,
    if (close) ...{
      const SingleActivator(LogicalKeyboardKey.keyW, control: true): closeCurrentPage,
      const SingleActivator(LogicalKeyboardKey.keyW, meta: true): closeCurrentPage,
    },
  };
}
