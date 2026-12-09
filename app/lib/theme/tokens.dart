/// Layout and shape tokens for the v0.9 client.
/// Values are taken from public Material 3, Apple HIG and Fluent 2 scales.
/// See docs/v0.9-design-system.md.
library;

import 'package:flutter/widgets.dart';

/// Width at which the sidebar stays visible. Below this, the shell uses a drawer.
const double kWideBreakpoint = 720;

/// Height scale. Items in the same row must share one of these and be centered.
abstract final class Sizes {
  static const compact = 28.0;
  static const control = 32.0;
  static const input = 36.0;
  static const bar = 44.0;
  static const listRow = 56.0;
  static const navItem = 36.0;
  static const iconTile = 36.0;
  static const sidebarWidth = 260.0;
  static const sidebarCollapsedWidth = 56.0;
}

/// 4dp spacing grid (Material 3 / Fluent ramp).
abstract final class Space {
  static const xxs = 2.0;
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
  static const huge = 48.0;
}

/// Corner radii. Cards and menus use [card]; dialogs use [dialog].
abstract final class Radii {
  static const extraSmall = 4.0;
  static const small = 8.0;
  static const medium = 10.0;
  static const card = 12.0;
  static const dialog = 16.0;
  static const large = 20.0;
  static const pill = 999.0;
}

/// Material 3 elevation steps, in dp.
abstract final class Elevation {
  static const level0 = 0.0;
  static const level1 = 1.0;
  static const level2 = 3.0;
  static const level3 = 6.0;
  static const level4 = 8.0;
  static const level5 = 12.0;
}

/// Outer margin around cards and the main content pane.
/// Mobile (narrow, including a narrow Flutter web window): 12dp.
/// Desktop / wide web: 24px. Both add the system safe area.
abstract final class PageInsets {
  static const mobile = 16.0;
  static const desktop = 24.0;

  static bool isWide(Size size) => size.width >= kWideBreakpoint;

  static double marginFor(Size size) => isWide(size) ? desktop : mobile;

  /// Left/right/bottom include [marginFor] plus [MediaQuery] padding.
  /// [includeTop] is false when a custom app bar already consumed the top inset.
  static EdgeInsets of(BuildContext context, {bool includeTop = true}) {
    final mq = MediaQuery.of(context);
    final margin = marginFor(mq.size);
    final pad = mq.padding;
    return EdgeInsets.fromLTRB(
      pad.left + margin,
      includeTop ? pad.top + margin : margin,
      pad.right + margin,
      pad.bottom + margin,
    );
  }
}
