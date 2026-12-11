import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Motion tokens, curves, and 120Hz-ready spring physics.
///
/// Durations follow Material 3 / Fluent 2 tokens. Exit animations reverse the
/// enter curve so elements travel back along the exact path they arrived on.
/// Interactive gestures (card swipe snapback, drawer fling, scroll bounce)
/// use velocity-preserving [SpringDescription] physics so 90Hz/120Hz/144Hz
/// displays render smooth sub-frame trajectories without velocity jumps.
abstract final class Motion {
  static const short1 = Duration(milliseconds: 50);
  static const short2 = Duration(milliseconds: 100);
  static const short3 = Duration(milliseconds: 150);
  static const short4 = Duration(milliseconds: 200);
  static const medium1 = Duration(milliseconds: 250);
  static const medium2 = Duration(milliseconds: 300);
  static const medium3 = Duration(milliseconds: 350);
  static const medium4 = Duration(milliseconds: 400);

  /// Full-screen page push/pop.
  static const pageEnter = medium2;
  static const pageExit = medium2;

  /// Dialog / sheet grows from its trigger and shrinks back on close.
  static const dialogEnter = medium2;
  static const dialogExit = medium2;

  /// Menus and context menus.
  static const menuEnter = short4;
  static const menuExit = short4;

  /// Sidebar collapse / expand width.
  static const sidebar = medium2;

  /// Hover fill / lift and tactile press.
  static const hover = short2;
  static const press = short1;

  /// Small state changes: check mark, chevron turn, opacity reveal.
  static const microShort = short2;
  static const micro = short3;

  /// List insert and remove.
  static const listInsert = medium1;
  static const listRemove = short4;

  /// Fallback duration when reduced-motion is off and a fixed settle is needed.
  static const swipeSettle = short4;

  /// Calendar month change: shared axis X.
  static const monthChange = medium2;

  /// Shared axis slide distance in logical pixels.
  static const sharedAxisSlide = 24.0;

  /// [d], or zero when the platform asks to reduce motion.
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : d;

  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// Critically-damped springs tuned for 120Hz high-refresh displays.
abstract final class Springs {
  /// Snappy gesture return (swipe snapback, button/card release) — zero overshoot.
  static const snappy = SpringDescription(mass: 1.0, stiffness: 460.0, damping: 38.0);

  /// Smooth drawer / sheet settle inheriting finger velocity.
  static const drawer = SpringDescription(mass: 1.0, stiffness: 340.0, damping: 32.0);

  /// Tactile scroll overscroll bounce on 120Hz touch displays.
  static const scroll = SpringDescription(mass: 0.5, stiffness: 220.0, damping: 23.0);
}

/// Material 3 / Apple HIG easing curves.
abstract final class MotionCurves {
  static const emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);
  static const emphasized = Curves.easeInOutCubicEmphasized;
  static const standard = Cubic(0.2, 0.0, 0, 1.0);
  static const easyEase = Cubic(0.33, 0.0, 0.67, 1.0);
}

/// 120Hz-friendly touch scroll physics with responsive spring return.
class HighRefreshBouncingPhysics extends BouncingScrollPhysics {
  const HighRefreshBouncingPhysics({super.parent});

  @override
  SpringDescription get spring => Springs.scroll;

  @override
  HighRefreshBouncingPhysics applyTo(ScrollPhysics? ancestor) =>
      HighRefreshBouncingPhysics(parent: buildParent(ancestor));
}

/// Unified scroll behavior across Android (120Hz elastic bounce), desktop and
/// web (smooth trackpad/wheel clamping without glow artifacts).
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.mouse,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final platform = getPlatform(context);
    if (!kIsWeb && (platform == TargetPlatform.android || platform == TargetPlatform.iOS)) {
      return const HighRefreshBouncingPhysics(parent: AlwaysScrollableScrollPhysics());
    }
    return const ClampingScrollPhysics();
  }
}
