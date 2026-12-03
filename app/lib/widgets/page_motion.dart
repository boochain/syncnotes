import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// Shared-axis cross-fade: outgoing and incoming overlap, 12px slide, no scale.
/// Exits play the entrance backwards. At least one layer stays visible.
class SharedAxisSwitcher extends StatelessWidget {
  const SharedAxisSwitcher({
    super.key,
    required this.child,
    this.axis = Axis.horizontal,
  });

  final Widget child;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : Motion.pageEnter,
      reverseDuration: reduce ? Duration.zero : Motion.pageExit,
      switchInCurve: MotionCurves.emphasizedDecelerate,
      switchOutCurve: MotionCurves.emphasizedDecelerate,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) {
        final incoming = animation.status != AnimationStatus.reverse;
        final delta = Motion.sharedAxisSlide / 200;
        final begin = axis == Axis.horizontal
            ? Offset((incoming ? 1 : -1) * delta, 0)
            : Offset(0, (incoming ? 1 : -1) * delta);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(begin: begin, end: Offset.zero).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Opens an opaque foreground from a trigger rect (container transform).
/// When [origin] is missing (keyboard / deep link), falls back to a shared-axis
/// slide from the trailing edge. Closing is the exact reverse.
class OpenFromOrigin extends StatefulWidget {
  const OpenFromOrigin({
    super.key,
    required this.open,
    required this.background,
    required this.foreground,
    this.origin,
  });

  final bool open;
  final Widget background;
  final Widget? foreground;
  final Rect? origin;

  @override
  State<OpenFromOrigin> createState() => _OpenFromOriginState();
}

class _OpenFromOriginState extends State<OpenFromOrigin> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.pageEnter,
    reverseDuration: Motion.pageExit,
  );
  Widget? _held;
  Rect? _heldOrigin;

  @override
  void initState() {
    super.initState();
    if (widget.open) {
      _held = widget.foreground;
      _heldOrigin = widget.origin;
      _c.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant OpenFromOrigin oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _c.duration = Duration.zero;
      _c.reverseDuration = Duration.zero;
    } else {
      _c.duration = Motion.pageEnter;
      _c.reverseDuration = Motion.pageExit;
    }
    if (widget.open && !oldWidget.open) {
      _held = widget.foreground;
      _heldOrigin = widget.origin;
      _c.forward(from: 0);
    } else if (!widget.open && oldWidget.open) {
      _held = oldWidget.foreground ?? _held;
      _heldOrigin = oldWidget.origin ?? _heldOrigin;
      _c.reverse();
    } else if (widget.open) {
      _held = widget.foreground;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layer = _held;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = MotionCurves.emphasizedDecelerate.transform(_c.value);
        return Stack(
          fit: StackFit.expand,
          children: [
            // Background stays put (opaque card already); fade only slightly so
            // it never flashes blank, and is hidden when fully open.
            IgnorePointer(
              ignoring: _c.value > 0.99,
              child: Opacity(
                opacity: (1 - t).clamp(0.0, 1.0),
                child: widget.background,
              ),
            ),
            if (layer != null && _c.value > 0)
              _expanding(
                t: t,
                child: IgnorePointer(ignoring: _c.value < 0.99, child: layer),
              ),
          ],
        );
      },
    );
  }

  Widget _expanding({required double t, required Widget child}) {
    return LayoutBuilder(
      builder: (context, box) {
        final dest = Offset.zero & Size(box.maxWidth, box.maxHeight);
        final origin = _localOrigin(context, dest) ?? dest;
        final rect = Rect.lerp(origin, dest, t)!;
        // Fade the new page in as it grows so text never appears clipped mid-jump.
        final fade = t < 0.4 ? 0.0 : ((t - 0.4) / 0.6).clamp(0.0, 1.0);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: ClipRect(
                child: Opacity(
                  opacity: fade,
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: dest.width,
                    maxWidth: dest.width,
                    minHeight: dest.height,
                    maxHeight: dest.height,
                    child: child,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Rect? _localOrigin(BuildContext context, Rect dest) {
    final global = _heldOrigin;
    if (global == null) {
      // No recorded trigger: enter from the trailing 12px edge, not the screen center.
      return Rect.fromLTWH(dest.width - Motion.sharedAxisSlide, 0, Motion.sharedAxisSlide, dest.height);
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final topLeft = box.globalToLocal(global.topLeft);
    final bottomRight = box.globalToLocal(global.bottomRight);
    return Rect.fromPoints(topLeft, bottomRight);
  }
}
