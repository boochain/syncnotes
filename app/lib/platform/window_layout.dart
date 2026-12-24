import 'package:flutter/material.dart';

/// Logical-pixel window sizes and bounds checks shared by the desktop shell and tests.
class WindowLayout {
  static const Size compact = Size(400, 640);
  static const Size expanded = Size(1120, 740);
  static const Size minimum = Size(340, 420);

  /// Saved position is trusted only if it still looks like a real window on a display.
  static bool plausibleBounds(Rect r) =>
      r.width >= minimum.width &&
      r.height >= minimum.height &&
      r.width <= 6000 &&
      r.height <= 4000 &&
      r.left > -200 &&
      r.top >= 0 &&
      r.left < 8000 &&
      r.top < 5000 &&
      r.left + r.width > 80;

  /// Fit [want] (logical pixels) into a display whose [physical] size is in physical pixels.
  /// Divide by [devicePixelRatio] only once — window_manager.setSize multiplies again.
  static Size fitWithin(Size want, {required Size physical, required double devicePixelRatio}) {
    final scale = devicePixelRatio <= 0 ? 1.0 : devicePixelRatio;
    final maxW = physical.width / scale - 48;
    final maxH = physical.height / scale - 80;
    final width = want.width <= maxW ? want.width : (maxW < minimum.width ? minimum.width : maxW);
    final height = want.height <= maxH ? want.height : (maxH < minimum.height ? minimum.height : maxH);
    return Size(width, height);
  }

  /// Expanding must grow the window; collapsing must shrink it. If both modes saved
  /// the same size, fall back to the built-in compact / expanded defaults.
  static Size sizeForToggle({required bool expand, required Size current, Size? saved}) {
    if (saved != null && saved.width >= minimum.width && saved.height >= minimum.height) {
      final distinct = expand ? saved.width >= current.width + 48 : saved.width <= current.width - 48;
      if (distinct) return saved;
    }
    return expand ? expanded : compact;
  }

  /// tray_manager looks for icons beside the executable under data/flutter_assets.
  static String bundledAssetPath(String executable, String asset, {required String separator}) {
    final cut = executable.lastIndexOf(separator);
    final dir = cut < 0 ? '.' : executable.substring(0, cut);
    return '$dir${separator}data${separator}flutter_assets$separator${asset.replaceAll('/', separator)}';
  }

  /// Close hides to the tray only when the icon is actually available.
  /// Without a tray, close must quit — never hide a window with no way back.
  static bool shouldHideOnClose({required bool trayAvailable, required bool closeToTray}) =>
      trayAvailable && closeToTray;
}
