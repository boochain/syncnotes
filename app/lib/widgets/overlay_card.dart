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
    return Material(
      color: colors.elevated.withValues(alpha: 0.98),
      elevation: 0,
      shadowColor: Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.dialog),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.dialog),
          boxShadow: elevationShadow(colors.isDark),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, minWidth: width ?? 0),
          child: Padding(
            padding: padding ?? const EdgeInsets.all(Space.l),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Shows [builder] on a light scrim. The card itself is solid.
Future<T?> showOverlayCard<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: reduce ? Duration.zero : Motion.dialogEnter,
    pageBuilder: (context, animation, secondary) {
      return LightScrim(
        onDismiss: barrierDismissible ? () => Navigator.of(context).maybePop() : () {},
        child: Center(
          child: GestureDetector(
            onTap: () {}, // keep taps on the card from dismissing
            child: builder(context),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(parent: animation, curve: MotionCurves.emphasizedDecelerate);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}
