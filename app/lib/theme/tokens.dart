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
  static const navPitch = 40.0;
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

/// Per-platform component metrics (docs/v0.9-design-system.md §11).
///
/// Wide windows (desktop and wide web) follow Fluent 2 / WinUI: 32px controls,
/// 40px one-line rows, 8px card corners, 4px card gaps, 16px command icons.
/// Narrow windows (Android, phone-sized web) follow Material 3: 40dp
/// controls inside 48dp touch targets, 56/72dp list items, 12dp card corners,
/// 8dp card gaps, 24dp icons. Use [Metrics.of]; never hard-code these.
class Metrics {
  const Metrics._({
    required this.control,
    required this.hitTarget,
    required this.rowOneLine,
    required this.rowTwoLine,
    required this.rowPadH,
    required this.rowPadV,
    required this.leadTile,
    required this.leadGlyph,
    required this.leadGap,
    required this.cardRadius,
    required this.cardGap,
    required this.panelPadding,
    required this.sectionGap,
    required this.icon,
    required this.navItem,
    required this.navGap,
    required this.navIcon,
    required this.appBar,
    required this.trailing,
    required this.doneBar,
    required this.controlRadius,
  });

  /// Buttons, text fields, segmented controls (Fluent 32 / M3 40).
  final double control;

  /// Minimum pointer / touch target (Fluent pointer 32 / M3 48).
  final double hitTarget;

  /// One-line list item (WinUI ListViewItemMinHeight 40 / M3 56).
  final double rowOneLine;

  /// Two-line list item (Fluent multi-line list with 32 icon / M3 72).
  final double rowTwoLine;

  /// Horizontal and vertical padding inside an item card (Fluent Card
  /// medium 12 / M3 list 16 horizontal, 8-12 vertical).
  final double rowPadH;
  final double rowPadV;

  /// Leading icon tile (Fluent multi-line list icon 32 / M3 leading 40).
  final double leadTile;

  /// Glyph inside the leading tile (Fluent 20 / M3 24).
  final double leadGlyph;

  /// Leading tile to text (Fluent 12 / M3 16).
  final double leadGap;

  /// Card corner (Windows 11 cards and containers 8 / M3 medium shape 12).
  final double cardRadius;

  /// Gap between sibling item cards (Fluent size40 = 4 / M3 card spacing 8).
  final double cardGap;

  /// Padding inside non-list panels (Fluent Card large 16 / M3 16).
  final double panelPadding;

  /// Space between groups: section header top (Fluent 24 / M3 24).
  final double sectionGap;

  /// Command and inline icons (Fluent 16 nav / 20 command, M3 24).
  final double icon;

  /// Sidebar / drawer item (WinUI NavigationViewItem 36 + 2+2 margin /
  /// M3 navigation drawer 56).
  final double navItem;
  final double navGap;
  final double navIcon;

  /// Top bar height on narrow windows (M3 small/center-aligned app bar 64).
  final double appBar;

  /// Trailing slot ("…" / chevron) width = desktop control size.
  final double trailing;

  /// Width of the completed-item bar inside the card's left edge. It fits in
  /// [rowPadH], so the text column never moves.
  final double doneBar;

  /// Control corner (WinUI ControlCornerRadius 4 / M3 buttons and segmented
  /// buttons are fully rounded). A track around a control adds its 2px inset.
  final double controlRadius;

  static const desktop = Metrics._(
    control: 32,
    hitTarget: 32,
    rowOneLine: 40,
    rowTwoLine: 56,
    rowPadH: 12,
    rowPadV: 8,
    leadTile: 32,
    leadGlyph: 18,
    leadGap: 12,
    cardRadius: 8,
    cardGap: 4,
    panelPadding: 16,
    sectionGap: 20,
    icon: 16,
    navItem: 36,
    navGap: 4,
    navIcon: 18,
    appBar: 48,
    trailing: 32,
    doneBar: 10,
    controlRadius: 4,
  );

  static const mobile = Metrics._(
    control: 40,
    hitTarget: 48,
    rowOneLine: 56,
    rowTwoLine: 72,
    rowPadH: 16,
    rowPadV: 12,
    leadTile: 40,
    leadGlyph: 24,
    leadGap: 16,
    cardRadius: 12,
    cardGap: 8,
    panelPadding: 16,
    sectionGap: 24,
    icon: 24,
    navItem: 56,
    navGap: 0,
    navIcon: 24,
    appBar: 64,
    trailing: 40,
    doneBar: 12,
    controlRadius: 20,
  );

  static Metrics forWidth(double width) => width >= kWideBreakpoint ? desktop : mobile;

  static Metrics of(BuildContext context) => forWidth(MediaQuery.sizeOf(context).width);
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
