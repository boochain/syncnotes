import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keyboard-only focus visuals (Fluent "focus visual", WCAG 2.4.7): the ring
/// shows after Tab/arrow navigation and hides again on the next pointer press,
/// so a mouse click never leaves a second "selected-looking" row behind.
abstract final class FocusVisible {
  static final ValueNotifier<bool> keyboard = ValueNotifier(false);
  static bool _installed = false;

  static void ensureInstalled() {
    if (_installed) return;
    _installed = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerDownEvent) keyboard.value = false;
    });
    HardwareKeyboard.instance.addHandler((event) {
      if (event is KeyDownEvent) {
        final k = event.logicalKey;
        if (k == LogicalKeyboardKey.tab ||
            k == LogicalKeyboardKey.arrowDown ||
            k == LogicalKeyboardKey.arrowUp ||
            k == LogicalKeyboardKey.arrowLeft ||
            k == LogicalKeyboardKey.arrowRight) {
          keyboard.value = true;
        }
      }
      return false;
    });
  }
}
