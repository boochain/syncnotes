import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'destination.dart';
import 'frost.dart';

class AppSidebar extends StatelessWidget {
  const AppSidebar({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.collapsed,
    required this.onToggleCollapsed,
    this.enableBlur = true,
    this.wide = true,
  });

  final ShellDestination selected;
  final ValueChanged<ShellDestination> onSelect;
  final bool collapsed;
  final VoidCallback onToggleCollapsed;
  final bool enableBlur;
  final bool wide;

  static const _primary = [
    ShellDestination.inbox,
    ShellDestination.tasks,
    ShellDestination.calendar,
  ];
  static const _secondary = [
    ShellDestination.settings,
    ShellDestination.trash,
    ShellDestination.transfers,
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final width = collapsed ? Sizes.sidebarCollapsedWidth : Sizes.sidebarWidth;
    final body = SizedBox(
      width: width,
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: Sizes.bar,
              child: Row(
                children: [
                  const SizedBox(width: Space.s),
                  Icon(CupertinoIcons.doc_text, color: colors.accent, size: 20),
                  if (!collapsed) ...[
                    const SizedBox(width: Space.s),
                    Expanded(
                      child: Text(
                        'SyncNotes',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.title.style.copyWith(color: colors.text),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (wide)
                    IconButton(
                      key: const Key('sidebarToggle'),
                      tooltip: collapsed ? '展开侧边栏' : '收起侧边栏',
                      icon: Icon(
                        collapsed ? CupertinoIcons.sidebar_left : CupertinoIcons.chevron_left_2,
                        size: 16,
                      ),
                      onPressed: onToggleCollapsed,
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: Space.xs, horizontal: Space.xs),
                children: [
                  for (final dest in _primary) _row(context, dest),
                  if (!collapsed)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.s, Space.m, Space.s, Space.xs),
                      child: Text('页面', style: AppText.caption.style.copyWith(color: colors.text2)),
                    ),
                  if (!collapsed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
                      child: Text(
                        '页面树将在编辑器里程碑接入',
                        style: AppText.caption.style.copyWith(color: colors.text3),
                      ),
                    ),
                ],
              ),
            ),
            for (final dest in _secondary) _row(context, dest),
            const SizedBox(height: Space.s),
          ],
        ),
      ),
    );
    return FrostSurface(enableBlur: enableBlur && !collapsed, child: body);
  }

  Widget _row(BuildContext context, ShellDestination dest) {
    final colors = AppColors.ofContext(context);
    final selected = dest == this.selected;
    final icon = switch (dest) {
      ShellDestination.inbox => CupertinoIcons.tray,
      ShellDestination.tasks => CupertinoIcons.checkmark_square,
      ShellDestination.calendar => CupertinoIcons.calendar,
      ShellDestination.settings => CupertinoIcons.settings,
      ShellDestination.trash => CupertinoIcons.trash,
      ShellDestination.transfers => CupertinoIcons.arrow_up_arrow_down,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? colors.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.small),
        child: InkWell(
          key: Key(dest.keyName),
          borderRadius: BorderRadius.circular(Radii.small),
          hoverColor: colors.hover,
          onTap: () => onSelect(dest),
          child: SizedBox(
            height: Sizes.control,
            child: Row(
              children: [
                const SizedBox(width: Space.s),
                Icon(icon, size: 16, color: selected ? colors.text : colors.text2),
                if (!collapsed) ...[
                  const SizedBox(width: Space.s),
                  Expanded(
                    child: Text(
                      dest.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (selected ? AppText.bodyStrong : AppText.body)
                          .style
                          .copyWith(color: colors.text),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
