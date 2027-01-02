import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';
import 'wallpaper.dart';

/// Pixel offset for a subtle shared-axis slide (used for directional time
/// navigation like Calendar previous/next month).
Offset sharedAxisSlideOffset({
  required Axis axis,
  required bool incoming,
  required double t,
  bool backward = false,
}) {
  final signed = (incoming ? 1 : -1) * (backward ? -1 : 1) * Motion.sharedAxisSlide * (1 - t);
  return axis == Axis.horizontal ? Offset(signed, 0) : Offset(0, signed);
}

/// Calm, GPU-composited surface switcher.
///
/// - Top-level destination switches pass `slide: false` for a crisp, instant-
///   feeling cross-fade (Linear / Notion / Apple Notes feel — zero dizzying
///   horizontal swoop).
/// - Directional date navigation (Calendar `< / >`) keeps `slide: true` with a
///   restrained 16px horizontal glide.
class SharedAxisSwitcher extends StatelessWidget {
  const SharedAxisSwitcher({
    super.key,
    required this.child,
    this.axis = Axis.horizontal,
    this.backward = false,
    this.slide = true,
  });

  final Widget child;
  final Axis axis;
  final bool backward;
  final bool slide;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final enterDur = slide ? Motion.monthChange : const Duration(milliseconds: 140);
    final exitDur = slide ? const Duration(milliseconds: 160) : const Duration(milliseconds: 90);
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : enterDur,
      reverseDuration: reduce ? Duration.zero : exitDur,
      switchInCurve: MotionCurves.emphasizedDecelerate,
      switchOutCurve: MotionCurves.emphasizedAccelerate,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final isolated = RepaintBoundary(child: child);
        if (!slide) {
          return FadeTransition(opacity: animation, child: isolated);
        }
        final outFade = animation.drive(CurveTween(curve: const Interval(0.65, 1.0)));
        final inFade = animation.drive(CurveTween(curve: const Interval(0.0, 0.55)));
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

/// Platform-native standalone editor transition:
/// - **Desktop / Web (`>= 720px`)**: Clean, restrained fade + subtle 10px
///   vertical settle (Linear / Notion / Apple Notes polish — never awkwardly
///   cropping or zooming an entire 1200px page from a small clicked rect).
/// - **Mobile (`< 720px`)**: Authentic horizontal right-to-left push slide
///   with subtle underlying parallax and soft edge shadow, reversing smoothly
///   on back/close.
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
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 180),
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _c,
    curve: MotionCurves.emphasizedDecelerate,
    reverseCurve: MotionCurves.emphasizedAccelerate,
  );
  Widget? _held;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener(_onStatus);
    if (widget.open) {
      _held = widget.foreground;
      _c.value = 1;
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.open && _held != null && mounted) {
      setState(() => _held = null);
    }
  }

  @override
  void didUpdateWidget(covariant OpenFromOrigin oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final wide = MediaQuery.sizeOf(context).width >= 720;
    if (reduce) {
      _c.duration = Duration.zero;
      _c.reverseDuration = Duration.zero;
    } else if (wide) {
      _c.duration = const Duration(milliseconds: 170);
      _c.reverseDuration = const Duration(milliseconds: 130);
    } else {
      _c.duration = const Duration(milliseconds: 240);
      _c.reverseDuration = const Duration(milliseconds: 200);
    }
    if (widget.open && !oldWidget.open) {
      _held = widget.foreground;
      _c.forward(from: 0);
    } else if (!widget.open && oldWidget.open) {
      _held = oldWidget.foreground ?? _held;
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
        final wide = box.maxWidth >= 720;
        return AnimatedBuilder(
          animation: _c,
          child: cachedBackground,
          builder: (context, bg) {
            final raw = _c.value;
            final t = _curved.value;
            final fullyOpen = cachedForeground != null && raw >= 1;

            Widget bgLayer = Offstage(
              offstage: fullyOpen,
              child: TickerMode(
                enabled: !fullyOpen,
                child: IgnorePointer(
                  ignoring: raw > 0.05,
                  child: bg!,
                ),
              ),
            );
            if (!wide && !fullyOpen && raw > 0) {
              bgLayer = Transform.translate(
                offset: Offset(-box.maxWidth * 0.18 * t, 0),
                child: bgLayer,
              );
            }

            Widget? fgLayer;
            if (cachedForeground != null && raw > 0) {
              if (fullyOpen) {
                fgLayer = cachedForeground;
              } else if (wide) {
                fgLayer = IgnorePointer(
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 10.0 * (1 - t)),
                      child: cachedForeground,
                    ),
                  ),
                );
              } else {
                fgLayer = IgnorePointer(
                  child: Transform.translate(
                    offset: Offset(box.maxWidth * (1 - t), 0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.16 * t),
                            blurRadius: 20,
                            offset: const Offset(-4, 0),
                          ),
                        ],
                      ),
                      child: cachedForeground,
                    ),
                  ),
                );
              }
            }

            final scrimAlpha = !wide
                ? (colors.isDark ? 0.28 : 0.10) * t
                : 0.0;

            return Stack(
              fit: StackFit.expand,
              children: [
                bgLayer,
                if (scrimAlpha > 0 && cachedForeground != null && !fullyOpen)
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
}
