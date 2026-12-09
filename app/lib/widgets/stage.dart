import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'frost.dart';
import 'wallpaper.dart';

/// The content stage: a rounded card that floats on the shell layer, never
/// touching the window edge. Over a wallpaper it becomes an ordinary frosted
/// pane (blur where allowed, a dense matte tint on Windows and web) whose tint
/// is dense enough to keep body and caption text at WCAG AA.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.pageKey, required this.child});

  final Key pageKey;
  final Widget child;

  /// Opacity of the content tint over a wallpaper. Matte panes (no blur) are
  /// denser because nothing softens the image behind them.
  static double wallpaperAlpha({required bool dark, required bool blurred}) =>
      blurred ? (dark ? 0.84 : 0.86) : (dark ? 0.92 : 0.93);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final wallpaper = WallpaperScope.of(context);
    final radius = BorderRadius.circular(Radii.card);
    Widget body = Material(key: pageKey, type: MaterialType.transparency, child: child);
    if (wallpaper) {
      final windows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
      final blurred = !kIsWeb && !windows && !FrostSurface.envDisabled && !MediaQuery.disableAnimationsOf(context);
      body = FrostSurface(
        borderRadius: radius,
        sigma: 24,
        tint: colors.background.withValues(
          alpha: wallpaperAlpha(dark: colors.isDark, blurred: blurred),
        ),
        child: body,
      );
    } else {
      body = ColoredBox(color: colors.background, child: body);
    }
    return Padding(
      padding: PageInsets.of(context),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: cardShadow(colors.isDark)),
        position: DecorationPosition.background,
        child: ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: colors.stroke.withValues(alpha: wallpaper ? 0.6 : 1)),
            ),
            child: body,
          ),
        ),
      ),
    );
  }
}

/// Compact choice used by filter rails and tool strips.
/// Height follows [Sizes.control] (32). Selected state is a neutral wash.
class SelectMark extends StatelessWidget {
  const SelectMark({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.expand = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  /// Stretch to the rail width. Horizontal strips leave this false.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (selected ? AppText.bodyStrong : AppText.body).style.copyWith(
        color: selected ? colors.onAccentContainer : colors.text,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? colors.accentContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.small),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.small),
          hoverColor: colors.hover,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.control),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.m - 2),
              child: Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: selected ? colors.accent : colors.text2),
                    const SizedBox(width: Space.s - 2),
                  ],
                  if (expand) Expanded(child: text) else text,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
