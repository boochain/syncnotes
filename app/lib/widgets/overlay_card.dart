import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';

/// A light Notion-like scrim. Background content stays recognizable;
/// this is not a heavy backdrop blur.
class LightScrim extends StatelessWidget {
  const LightScrim({super.key, required this.onDismiss, this.child});

  final VoidCallback onDismiss;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onDismiss,
      behavior: HitTestBehavior.opaque,
      child: ColoredBox(
        color: AppColors.ofContext(context).scrim,
        child: child,
      ),
    );
  }
}

/// Solid (or near-solid) elevated card for menus, dialogs and sheets.
/// Full-screen routes must not use this — they should be opaque pages.
class OverlayCard extends StatelessWidget {
  const OverlayCard({
    super.key,
    required this.child,
    this.padding,
    this.width,
    this.maxWidth = 480,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final br = BorderRadius.circular(Radii.dialog);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.elevated,
        borderRadius: br,
        border: Border.all(color: cardStroke(colors.isDark), width: 1),
        boxShadow: elevationShadow(colors.isDark),
      ),
      child: ClipRRect(
        borderRadius: br,
        child: Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth, minWidth: width ?? 0),
            child: Padding(
              padding: padding ?? const EdgeInsets.all(Space.l),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

enum OverlayKind { dialog, menu }

/// Shows [builder] on a light scrim. The card itself is solid.
/// When [anchor] is set (usually the trigger's global rect), the card grows
/// from that point and is placed next to it. Closing is the exact reverse.
Future<T?> showOverlayCard<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Rect? anchor,
  OverlayKind kind = OverlayKind.dialog,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    OverlayCardRoute<T>(
      builder: builder,
      barrierDismissible: barrierDismissible,
      anchor: anchor,
      kind: kind,
      capturedThemes: InheritedTheme.capture(from: context, to: Navigator.of(context, rootNavigator: true).context),
    ),
  );
}

/// Menu / picker attached to a trigger. Same card and scrim rules as
/// [showOverlayCard], but with menu timings and a required anchor.
Future<T?> showAnchoredOverlayCard<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Rect? anchor,
  bool barrierDismissible = true,
}) {
  return showOverlayCard<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    anchor: anchor ?? globalRectOf(context),
    kind: OverlayKind.menu,
  );
}

Rect? globalRectOf(BuildContext? context) {
  if (context == null) return null;
  RenderObject? ro = context.findRenderObject();
  while (ro != null) {
    if (ro is RenderBox && ro.hasSize) {
      return ro.localToGlobal(Offset.zero) & ro.size;
    }
    ro = ro.parent;
  }
  return null;
}

class OverlayCardRoute<T> extends PopupRoute<T> {
  OverlayCardRoute({
    required this.builder,
    required this.kind,
    this.anchor,
    this.capturedThemes,
    this.barrierDismissible = true,
  });

  final WidgetBuilder builder;
  final OverlayKind kind;
  final Rect? anchor;
  final CapturedThemes? capturedThemes;

  @override
  final bool barrierDismissible;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => '关闭';

  @override
  Duration get transitionDuration => kind == OverlayKind.menu ? Motion.menuEnter : Motion.dialogEnter;

  @override
  Duration get reverseTransitionDuration => kind == OverlayKind.menu ? Motion.menuExit : Motion.dialogExit;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    // The curve is applied to the "open amount". Reversing the route plays it
    // backwards, so the exit is the exact spatial reverse of the entrance.
    final curved = CurvedAnimation(parent: animation, curve: MotionCurves.emphasizedDecelerate);
    final card = capturedThemes?.wrap(builder(context)) ?? builder(context);
    return _OverlayScaffold(
      animation: curved,
      anchor: anchor,
      onDismiss: barrierDismissible ? () => navigator?.maybePop() : () {},
      child: card,
    );
  }
}

class _OverlayScaffold extends StatelessWidget {
  const _OverlayScaffold({
    required this.animation,
    required this.onDismiss,
    required this.child,
    this.anchor,
  });

  final Animation<double> animation;
  final VoidCallback onDismiss;
  final Widget child;
  final Rect? anchor;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        return Stack(
          children: [
            // Scrim only fades — it must not scale with the card.
            Positioned.fill(
              child: IgnorePointer(
                ignoring: t == 0,
                child: Opacity(
                  opacity: t,
                  child: LightScrim(onDismiss: onDismiss),
                ),
              ),
            ),
            CustomSingleChildLayout(
              delegate: _AnchorDelegate(
                anchor: anchor,
                margin: _margin(context),
              ),
              child: FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  alignment: _pivot(context),
                  scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
                  child: GestureDetector(
                    onTap: () {},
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

  EdgeInsets _margin(BuildContext context) {
    final mq = MediaQuery.of(context);
    final margin = PageInsets.marginFor(mq.size);
    return EdgeInsets.fromLTRB(
      mq.padding.left + margin,
      mq.padding.top + margin,
      mq.padding.right + margin,
      mq.padding.bottom + margin,
    );
  }

  Alignment _pivot(BuildContext context) {
    final a = anchor;
    if (a == null) return Alignment.center;
    final size = MediaQuery.sizeOf(context);
    if (size.width == 0 || size.height == 0) return Alignment.center;
    return Alignment(
      ((a.center.dx / size.width) * 2 - 1).clamp(-1.0, 1.0),
      ((a.center.dy / size.height) * 2 - 1).clamp(-1.0, 1.0),
    );
  }
}

class _AnchorDelegate extends SingleChildLayoutDelegate {
  _AnchorDelegate({required this.anchor, required this.margin});

  final Rect? anchor;
  final EdgeInsets margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxW = (constraints.maxWidth - margin.horizontal).clamp(0.0, constraints.maxWidth);
    final maxH = (constraints.maxHeight - margin.vertical).clamp(0.0, constraints.maxHeight);
    return BoxConstraints(maxWidth: maxW, maxHeight: maxH);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final a = anchor;
    if (a == null) {
      return Offset((size.width - childSize.width) / 2, (size.height - childSize.height) / 2);
    }
    const gap = Space.s;
    var x = a.left;
    var y = a.bottom + gap;
    if (y + childSize.height > size.height - margin.bottom) {
      y = a.top - gap - childSize.height;
    }
    if (y < margin.top) y = margin.top;
    if (y + childSize.height > size.height - margin.bottom) {
      y = (size.height - margin.bottom - childSize.height).clamp(margin.top, size.height);
    }
    if (x + childSize.width > size.width - margin.right) {
      x = size.width - margin.right - childSize.width;
    }
    if (x < margin.left) x = margin.left;
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(covariant _AnchorDelegate old) => old.anchor != anchor || old.margin != margin;
}
