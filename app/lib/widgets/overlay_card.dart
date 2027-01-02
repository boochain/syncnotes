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
    this.scrollable = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double maxWidth;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final br = BorderRadius.circular(Radii.dialog);
    final padded = Padding(
      padding: padding ?? const EdgeInsets.all(Space.l),
      child: child,
    );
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
          child: LayoutBuilder(
            builder: (context, outer) {
              final targetMax = width != null && width! > maxWidth ? width! : maxWidth;
              final boundedMax = outer.maxWidth.isFinite
                  ? targetMax.clamp(0.0, outer.maxWidth)
                  : targetMax;
              final boundedMin = width == null ? 0.0 : width!.clamp(0.0, boundedMax);
              return ConstrainedBox(
                constraints: BoxConstraints(minWidth: boundedMin, maxWidth: boundedMax),
                child: scrollable ? SingleChildScrollView(child: padded) : padded,
              );
            },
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
  Duration get transitionDuration =>
      kind == OverlayKind.menu ? const Duration(milliseconds: 130) : const Duration(milliseconds: 170);

  @override
  Duration get reverseTransitionDuration =>
      kind == OverlayKind.menu ? const Duration(milliseconds: 100) : const Duration(milliseconds: 130);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    // Use CurveTween (no undisposed CurvedAnimation allocation in buildPage).
    // Reversing the route traces the curve backwards for an exact spatial reverse.
    final curved = animation.drive(CurveTween(curve: MotionCurves.emphasizedDecelerate));
    final card = capturedThemes?.wrap(builder(context)) ?? builder(context);
    return PopScope(
      canPop: barrierDismissible,
      child: _OverlayScaffold(
        animation: curved,
        anchor: anchor,
        onDismiss: barrierDismissible ? () => navigator?.maybePop() : () {},
        child: card,
      ),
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
    final size = MediaQuery.sizeOf(context);
    final effectiveAnchor = _effectiveAnchor(size);
    final opensAbove = effectiveAnchor != null && effectiveAnchor.center.dy > size.height * 0.55;
    final pivot = effectiveAnchor == null
        ? Alignment.center
        : Alignment(0.0, opensAbove ? 1.0 : -1.0);
    final slideDelta = effectiveAnchor == null
        ? 6.0
        : (opensAbove ? 6.0 : -4.0);
    final isolatedCard = RepaintBoundary(
      child: GestureDetector(
        onTap: () {},
        child: child,
      ),
    );
    return Stack(
      children: [
        // Scrim only fades — GPU-composited without rebuilding the subtree.
        Positioned.fill(
          child: FadeTransition(
            opacity: animation,
            child: LightScrim(onDismiss: onDismiss),
          ),
        ),
        CustomSingleChildLayout(
          delegate: _AnchorDelegate(
            anchor: effectiveAnchor,
            margin: _margin(context),
          ),
          child: FadeTransition(
            opacity: animation,
            child: AnimatedBuilder(
              animation: animation,
              child: isolatedCard,
              builder: (context, card) {
                final t = animation.value;
                final startScale = effectiveAnchor == null ? 0.97 : 0.985;
                return Transform.translate(
                  offset: Offset(0, slideDelta * (1 - t)),
                  child: Transform.scale(
                    alignment: pivot,
                    scale: startScale + (1.0 - startScale) * t,
                    child: card,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Rect? _effectiveAnchor(Size size) {
    final a = anchor;
    if (a == null || size.width <= 0 || size.height <= 0) return null;
    // Ignore bogus fullscreen ancestor anchors so popups never clamp to top.
    if (a.width > size.width * 0.85 && a.height > size.height * 0.85) return null;
    return a;
  }

  EdgeInsets _margin(BuildContext context) {
    final mq = MediaQuery.of(context);
    final margin = PageInsets.marginFor(mq.size);
    return EdgeInsets.fromLTRB(
      mq.padding.left + margin,
      mq.padding.top + margin,
      mq.padding.right + margin,
      mq.padding.bottom + mq.viewInsets.bottom + margin,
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
