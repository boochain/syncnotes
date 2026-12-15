import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';
import 'wallpaper.dart';

/// Pixel offset for a shared-axis slide of [Motion.sharedAxisSlide] (24px).
///
/// [t] is the open amount, 0 at the start of the entrance and 1 when settled.
/// Incoming content starts [Motion.sharedAxisSlide] along [axis] and moves to
/// zero. Outgoing content moves the other way when queried directly.
Offset sharedAxisSlideOffset({
  required Axis axis,
  required bool incoming,
  required double t,
  bool backward = false,
}) {
  final signed =
      (incoming ? 1 : -1) * (backward ? -1 : 1) * Motion.sharedAxisSlide * (1 - t);
  return axis == Axis.horizontal ? Offset(signed, 0) : Offset(0, signed);
}

/// GPU-composited cohesive page / surface switcher:
/// - Wraps each child in [RepaintBoundary] so complex trees (like the 42-cell
///   Calendar month grid) rasterize once and composite at 120fps.
/// - Uses [FadeTransition] + [Transform.translate] with static `child` so zero
///   widget subtrees rebuild during transitions and no software Opacity
///   `saveLayer` is allocated per frame.
class SharedAxisSwitcher extends StatelessWidget {
  const SharedAxisSwitcher({
    super.key,
    required this.child,
    this.axis = Axis.horizontal,
    this.backward = false,
  });

  final Widget child;
  final Axis axis;

  /// Going back (previous month): content enters from the leading side.
  final bool backward;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : Motion.pageEnter,
      reverseDuration: reduce ? Duration.zero : Motion.pageExit,
      switchInCurve: MotionCurves.emphasizedDecelerate,
      switchOutCurve: Curves.linear,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final isolated = RepaintBoundary(child: child);
        final outFade = animation.drive(CurveTween(curve: const Interval(0.70, 1.0)));
        final inFade = animation.drive(CurveTween(curve: const Interval(0.0, 0.45)));
        return AnimatedBuilder(
          animation: animation,
          child: isolated,
          builder: (context, current) {
            final isOutgoing = animation.status == AnimationStatus.reverse;
            if (isOutgoing) {
              return IgnorePointer(
                child: FadeTransition(opacity: outFade, child: current),
              );
            }
            return FadeTransition(
              opacity: inFade,
              child: Transform.translate(
                offset: sharedAxisSlideOffset(
                  axis: axis,
                  incoming: true,
                  t: animation.value,
                  backward: backward,
                ),
                child: current,
              ),
            );
          },
        );
      },
      child: child,
    );
  }
}

/// Opens an opaque foreground from a trigger rect using pure GPU transforms on
/// cached [RepaintBoundary] layers (no per-frame widget rebuilds, shadow blurs,
/// or OverflowBox relayouts).
///
/// Direction always matches the trigger location: tapping near the bottom rises
/// smoothly upward from the bottom; tapping near the top expands cleanly from
/// that point; closing plays the exact spatial reverse.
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

class _OpenFromOriginState extends State<OpenFromOrigin>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.pageEnter,
    reverseDuration: Motion.pageExit,
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _c,
    curve: MotionCurves.emphasizedDecelerate,
  );
  late final Animation<double> _fgFade = _curved.drive(
    CurveTween(curve: const Interval(0.0, 0.42)),
  );
  Widget? _held;
  Rect? _heldOrigin;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener(_onStatus);
    if (widget.open) {
      _held = widget.foreground;
      _heldOrigin = widget.origin;
      _c.value = 1;
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.open && _held != null && mounted) {
      setState(() {
        _held = null;
        _heldOrigin = null;
      });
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
    _curved.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layer = _held;
    final colors = AppColors.ofContext(context);
    final surfaceColor =
        WallpaperScope.of(context) ? colors.elevated : colors.background;
    final cachedBackground = RepaintBoundary(child: widget.background);
    final cachedForeground = layer == null
        ? null
        : RepaintBoundary(
            child: Material(color: surfaceColor, child: layer),
          );
    return LayoutBuilder(
      builder: (context, box) {
        final dest = Offset.zero & Size(box.maxWidth, box.maxHeight);
        final origin = _localOrigin(dest);
        final wide = dest.width >= 720;
        final fromBottom = origin != null && origin.center.dy > dest.height * 0.5;
        return AnimatedBuilder(
          animation: _c,
          child: cachedBackground,
          builder: (context, bg) {
            final raw = _c.value;
            final t = _curved.value;
            final fullyOpen = cachedForeground != null && raw >= 1;
            final scrimAlpha = (colors.isDark ? 0.22 : 0.06) * t;
            Widget? fgLayer;
            if (cachedForeground != null && raw > 0) {
              if (fullyOpen) {
                fgLayer = cachedForeground;
              } else if (origin == null) {
                final startOffset = wide
                    ? Offset(Motion.sharedAxisSlide * (1 - t), 0)
                    : Offset(0, 32 * (1 - t));
                fgLayer = IgnorePointer(
                  child: FadeTransition(
                    opacity: _fgFade,
                    child: Transform.translate(
                      offset: startOffset,
                      child: cachedForeground,
                    ),
                  ),
                );
              } else {
                final rect = Rect.lerp(origin, dest, t)!;
                final radius = 14.0 * (1 - t);
                fgLayer = Positioned.fromRect(
                  rect: rect,
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: ColoredBox(
                        color: surfaceColor,
                        child: FadeTransition(
                          opacity: _fgFade,
                          child: OverflowBox(
                            alignment: fromBottom ? Alignment.bottomLeft : Alignment.topLeft,
                            minWidth: dest.width,
                            maxWidth: dest.width,
                            minHeight: dest.height,
                            maxHeight: dest.height,
                            child: cachedForeground,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: fullyOpen,
                  child: TickerMode(
                    enabled: !fullyOpen,
                    child: IgnorePointer(
                      ignoring: raw > 0.05,
                      child: bg!,
                    ),
                  ),
                ),
                if (cachedForeground != null && raw > 0 && !fullyOpen)
                  IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: scrimAlpha),
                    ),
                  ),
                ?fgLayer,
              ],
            );
          },
        );
      },
    );
  }

  Rect? _localOrigin(Rect dest) {
    final global = _heldOrigin;
    if (global == null) return null;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final topLeft = box.globalToLocal(global.topLeft);
    final bottomRight = box.globalToLocal(global.bottomRight);
    final local = Rect.fromPoints(topLeft, bottomRight);
    if (local.width < 16 || local.height < 16 || !local.overlaps(dest)) {
      return null;
    }
    // Reject accidental fullscreen ancestor rects (which would animate from
    // top-left (0, 0) instead of the actual tapped row/button).
    if (dest.width > 0 &&
        dest.height > 0 &&
        local.width > dest.width * 0.85 &&
        local.height > dest.height * 0.85) {
      return null;
    }
    return local;
  }
}
