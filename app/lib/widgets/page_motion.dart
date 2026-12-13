import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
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

/// Cohesive page / surface switcher:
/// - The outgoing layer stays anchored in place and exits quickly without
///   reverse-sliding its text across the incoming layer.
/// - The incoming layer slides [Motion.sharedAxisSlide] → 0 along [axis] while
///   reaching full opacity early, so an opaque [PageFrame] or [SurfaceCard]
///   glides in as a unified page without double-vision ghost text.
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
        return AnimatedBuilder(
          animation: animation,
          builder: (context, current) {
            final isOutgoing = animation.status == AnimationStatus.reverse;
            if (isOutgoing) {
              // Outgoing fades cleanly in the first ~30% of wall-clock exit
              // while remaining stationary so two text layers never shear
              // semi-transparently across each other.
              final outAlpha = ((animation.value - 0.70) / 0.30).clamp(0.0, 1.0);
              return IgnorePointer(
                child: Opacity(opacity: outAlpha, child: current),
              );
            }
            // Incoming reaches solid opacity quickly while continuing its
            // decelerated 24px → 0px glide, so the whole page slides in cleanly.
            final inAlpha = (animation.value / 0.42).clamp(0.0, 1.0);
            return Opacity(
              opacity: inAlpha,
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
          child: child,
        );
      },
      child: child,
    );
  }
}

/// Opens an opaque foreground from a trigger rect (container transform).
/// When [origin] is missing or off-screen (keyboard / sidebar / deep link),
/// glides the full-width opaque foreground sheet in cleanly instead of clipping
/// through a narrow sliver. Closing plays the exact reverse.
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
    final colors = AppColors.ofContext(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final raw = _c.value;
        final t = MotionCurves.emphasizedDecelerate.transform(raw);
        final fullyOpen = layer != null && raw >= 1;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Keep background rows anchored and legible until covered; never
            // fade uncovered rows to zero before the expanding sheet reaches them.
            Offstage(
              offstage: fullyOpen,
              child: TickerMode(
                enabled: !fullyOpen,
                child: IgnorePointer(
                  ignoring: raw > 0.05,
                  child: widget.background,
                ),
              ),
            ),
            if (layer != null && raw > 0 && !fullyOpen)
              IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: (colors.isDark ? 0.24 : 0.07) * t,
                  ),
                ),
              ),
            if (layer != null && raw > 0)
              _expanding(
                t: t,
                settled: raw >= 0.99,
                colors: colors,
                child: IgnorePointer(ignoring: raw < 0.99, child: layer),
              ),
          ],
        );
      },
    );
  }

  Widget _expanding({
    required double t,
    required bool settled,
    required AppColors colors,
    required Widget child,
  }) {
    final surfaceColor =
        WallpaperScope.of(context) ? colors.elevated : colors.background;
    return LayoutBuilder(
      builder: (context, box) {
        final dest = Offset.zero & Size(box.maxWidth, box.maxHeight);
        final origin = _localOrigin(dest);
        if (origin == null) {
          // Full-page cohesive sheet slide when opened without a card trigger.
          final alpha = (t / 0.38).clamp(0.0, 1.0);
          return Opacity(
            opacity: alpha,
            child: Transform.translate(
              offset: Offset(Motion.sharedAxisSlide * (1 - t), 0),
              child: ClipRect(
                child: Material(color: surfaceColor, child: child),
              ),
            ),
          );
        }
        final rect = Rect.lerp(origin, dest, t)!;
        final fade = t < 0.24 ? 0.0 : ((t - 0.24) / 0.76).clamp(0.0, 1.0);
        final radius = Metrics.of(context).cardRadius * (1 - t);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  boxShadow: settled ? null : floatingShadow(colors.isDark),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: Material(
                    color: surfaceColor,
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
              ),
            ),
          ],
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
    return local;
  }
}
