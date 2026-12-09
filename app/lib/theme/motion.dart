import 'package:flutter/animation.dart';
import 'package:flutter/widgets.dart';

/// Motion tokens (docs/v0.9-design-system.md §12). Call sites must not invent
/// raw durations or curves.
///
/// Durations are Material 3 duration tokens (short1 50 … long4 600), which
/// line up with Fluent 2's ramp (ultraFast 50, faster 100, fast 150, normal
/// 200, gentle 250, slow 300, slower 400). Exit is the exact reverse of enter:
/// routes and overlays reuse the enter duration and play the same curve
/// backwards, so the element returns along the path it came in on.
abstract final class Motion {
  // Material 3 duration tokens.
  static const short1 = Duration(milliseconds: 50);
  static const short2 = Duration(milliseconds: 100);
  static const short3 = Duration(milliseconds: 150);
  static const short4 = Duration(milliseconds: 200);
  static const medium1 = Duration(milliseconds: 250);
  static const medium2 = Duration(milliseconds: 300);
  static const medium3 = Duration(milliseconds: 350);
  static const medium4 = Duration(milliseconds: 400);

  /// Full-screen page push/pop (M3 shared axis / Fluent page entrance).
  static const pageEnter = medium2;
  static const pageExit = medium2;

  /// Dialog / sheet grows from its trigger (M3 container transform, medium2)
  /// and shrinks back into it on close: same duration, reversed.
  static const dialogEnter = medium2;
  static const dialogExit = medium2;

  /// Menus and context menus (M3 menu enter short4 / Fluent normal 200).
  static const menuEnter = short4;
  static const menuExit = short4;

  /// Sidebar collapse / expand width (M3 medium2, emphasized).
  static const sidebar = medium2;

  /// Hover fill / lift (Fluent faster 100) and press (Fluent ultraFast 50).
  static const hover = short2;
  static const press = short1;

  /// Small state changes: check mark, chevron turn, opacity reveal.
  static const microShort = short2;
  static const micro = short3;

  /// List insert (enter) and remove (exit) — M3 medium1 / short4.
  static const listInsert = medium1;
  static const listRemove = short4;

  /// Swipe released: the card settles back to rest (M3 short4, standard).
  static const swipeSettle = short4;

  /// Calendar month change: shared axis X (M3 medium2).
  static const monthChange = medium2;

  /// Shared axis slide distance (M3 spec uses ~30dp; we keep it quieter).
  static const sharedAxisSlide = 24.0;

  /// [d], or zero when the platform asks to reduce motion.
  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : d;

  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// Material 3 easing tokens (same values as Flutter's `Easing`).
abstract final class MotionCurves {
  /// Enter: emphasized decelerate cubic-bezier(0.05, 0.7, 0.1, 1).
  static const emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Exit off-screen (not reversible): emphasized accelerate (0.3, 0, 0.8, 0.15).
  static const emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  /// Emphasized (three-point) for transitions that begin and end on screen.
  static const emphasized = Curves.easeInOutCubicEmphasized;

  /// Small utility motion: standard (0.2, 0, 0, 1).
  static const standard = Cubic(0.2, 0.0, 0, 1.0);

  /// Fluent 2 hover / press: curveEasyEase (0.33, 0, 0.67, 1).
  static const easyEase = Cubic(0.33, 0.0, 0.67, 1.0);
}
