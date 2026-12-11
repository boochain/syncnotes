/// Layout, proportion and shape tokens for the v0.9 client (v0.8.5 HIG /
/// Linear visual craft + Material 3 touch ergonomics).
library;

import 'package:flutter/widgets.dart';

/// Width at which the sidebar stays visible. Below this, the shell uses a drawer.
const double kWideBreakpoint = 720;

/// Maximum content column widths so wide monitors keep comfortable line length
/// and Fitts's-law scanning distance (Things 3 / Linear / Notion proportions).
abstract final class LayoutMax {
  static const inboxList = 880.0;
  static const tasksList = 880.0;
  static const systemPage = 760.0;
  static const composer = 680.0;
}

/// Height scale. Items in the same row share one of these and sit centered.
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

/// 4dp spacing grid.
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

/// Per-platform component metrics.
///
/// Desktop / wide web combines v0.8.5's tactile 12px card geometry and 8px
/// rounded controls with compact 32px desktop pointer controls.
/// Phones follow Material 3: 40dp controls inside 48dp touch targets, 56/72dp
/// list rows, 12dp card corners, 8dp card gaps, 24dp icons.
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

  final double control;
  final double hitTarget;
  final double rowOneLine;
  final double rowTwoLine;
  final double rowPadH;
  final double rowPadV;
  final double leadTile;
  final double leadGlyph;
  final double leadGap;
  final double cardRadius;
  final double cardGap;
  final double panelPadding;
  final double sectionGap;
  final double icon;
  final double navItem;
  final double navGap;
  final double navIcon;
  final double appBar;
  final double trailing;
  final double doneBar;
  final double controlRadius;

  static const desktop = Metrics._(
    control: 32,
    hitTarget: 32,
    rowOneLine: 42,
    rowTwoLine: 58,
    rowPadH: 14,
    rowPadV: 9,
    leadTile: 20,
    leadGlyph: 20,
    leadGap: 12,
    cardRadius: 12,
    cardGap: 6,
    panelPadding: 16,
    sectionGap: 20,
    icon: 16,
    navItem: 36,
    navGap: 4,
    navIcon: 18,
    appBar: 48,
    trailing: 32,
    doneBar: 3,
    controlRadius: 8,
  );

  static const mobile = Metrics._(
    control: 40,
    hitTarget: 48,
    rowOneLine: 56,
    rowTwoLine: 72,
    rowPadH: 16,
    rowPadV: 12,
    leadTile: 24,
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
    doneBar: 4,
    controlRadius: 20,
  );

  static Metrics forWidth(double width) => width >= kWideBreakpoint ? desktop : mobile;

  static Metrics of(BuildContext context) => forWidth(MediaQuery.sizeOf(context).width);
}

/// Corner radii.
abstract final class Radii {
  static const extraSmall = 4.0;
  static const small = 8.0;
  static const medium = 10.0;
  static const card = 12.0;
  static const dialog = 16.0;
  static const large = 20.0;
  static const pill = 999.0;
}

/// Elevation steps, in dp.
abstract final class Elevation {
  static const level0 = 0.0;
  static const level1 = 1.0;
  static const level2 = 3.0;
  static const level3 = 6.0;
  static const level4 = 8.0;
  static const level5 = 12.0;
}

/// Outer margin around cards and the main content pane.
abstract final class PageInsets {
  static const mobile = 16.0;
  static const desktop = 24.0;

  static bool isWide(Size size) => size.width >= kWideBreakpoint;

  static double marginFor(Size size) => isWide(size) ? desktop : mobile;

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
