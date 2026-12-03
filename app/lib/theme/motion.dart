import 'package:flutter/animation.dart';

/// Motion tokens. Call sites must not invent raw Durations or curves.
/// Exit is the exact reverse of enter (same curve, played backwards).
/// See docs/v0.9-design-system.md §3.
abstract final class Motion {
  static const pageEnter = Duration(milliseconds: 250);
  static const pageExit = Duration(milliseconds: 200);
  static const dialogEnter = Duration(milliseconds: 250);
  static const dialogExit = Duration(milliseconds: 200);
  static const menuEnter = Duration(milliseconds: 200);
  static const menuExit = Duration(milliseconds: 150);
  static const sidebar = Duration(milliseconds: 250);
  static const microShort = Duration(milliseconds: 100);
  static const micro = Duration(milliseconds: 150);
  static const sharedAxisSlide = 12.0;
}

/// Material 3 emphasized decelerate: cubic-bezier(0.05, 0.7, 0.1, 1).
abstract final class MotionCurves {
  static const emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const standard = Cubic(0.2, 0.0, 0, 1.0);
}
