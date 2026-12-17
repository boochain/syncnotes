import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Standard motion durations, Flutter built-in easing presets, and critically
/// damped spring physics.
///
/// Uses Flutter's official built-in curves ([Curves.easeOutCubic],
/// [Curves.easeInCubic], [Curves.easeInOutCubic], [Curves.fastOutSlowIn],
/// [Curves.easeInOut]) rather than hand-tweaked Bézier curves, with exit
/// transitions slightly faster than entrances per Material 3 / Apple HIG.
abstract final class Motion {
  static const short1 = Duration(milliseconds: 60);
  static const short2 = Duration(milliseconds: 100);
  static const short3 = Duration(milliseconds: 140);
  static const short4 = Duration(milliseconds: 180);
  static const medium1 = Duration(milliseconds: 220);
  static const medium2 = Duration(milliseconds: 240);
  static const medium3 = Duration(milliseconds: 280);
  static const medium4 = Duration(milliseconds: 320);

  /// Full-screen page push/pop (enter 280ms, exit 220ms).
  static const pageEnter = medium3;
  static const pageExit = medium1;

  /// Dialog / sheet enter & exit (enter 240ms, exit 180ms).
  static const dialogEnter = medium2;
  static const dialogExit = short4;

  /// Menus and context menus (enter 180ms, exit 140ms).
  static const menuEnter = short4;
  static const menuExit = short3;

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
  static const monthChange = Duration(milliseconds: 250);

  /// Shared axis slide distance in logical pixels.
  static const sharedAxisSlide = 24.0;

  /// [d], or zero when the platform asks to reduce motion.
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : d;

  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// Official critically-damped Flutter springs (ratio = 1.0, zero overshoot).
abstract final class Springs {
  /// Snappy gesture return (swipe snapback, card release).
  static final snappy = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 400.0,
    ratio: 1.0,
  );

  /// Smooth drawer / sheet settle inheriting finger velocity.
  static final drawer = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 360.0,
    ratio: 1.0,
  );
}

/// Flutter's official built-in easing presets (no custom hand-rolled Cubics).
abstract final class MotionCurves {
  static const Curve emphasizedDecelerate = Curves.easeOutCubic;
  static const Curve emphasizedAccelerate = Curves.easeInCubic;
  static const Curve emphasized = Curves.easeInOutCubic;
  static const Curve standard = Curves.fastOutSlowIn;
  static const Curve easyEase = Curves.easeInOut;
}

/// Unified scroll behavior using Flutter's official platform scroll physics
/// (BouncingScrollPhysics on touch mobile, ClampingScrollPhysics on desktop/web).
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
      return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
    }
    return const ClampingScrollPhysics();
  }
}
