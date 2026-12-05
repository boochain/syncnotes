import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

/// The white content stage. The shell behind it is the sidebar gray, so the
/// margin reads as a gutter instead of a second empty page. The card itself
/// stays off the screen edge.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.pageKey, required this.child});

  final Key pageKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Padding(
      padding: PageInsets.of(context),
      child: Material(
        key: pageKey,
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: const Color(0x24000000),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(color: colors.separator),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? colors.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.small),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.small),
          hoverColor: colors.hover,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.control),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s),
              child: Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: selected ? colors.text : colors.text2),
                    const SizedBox(width: Space.xs),
                  ],
                  if (expand)
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (selected ? AppText.bodyStrong : AppText.body).style.copyWith(color: colors.text),
                      ),
                    )
                  else
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (selected ? AppText.bodyStrong : AppText.body).style.copyWith(color: colors.text),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
