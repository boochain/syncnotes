import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../editor/page_tree.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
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
    this.pages = const [],
    this.activePageId,
    this.expandedPageIds = const {},
    this.onOpenPage,
    this.onTogglePageExpand,
    this.onQuickSwitch,
    this.overdueCount = 0,
    this.windowExpanded,
    this.onToggleWindow,
  });

  final ShellDestination selected;
  final ValueChanged<ShellDestination> onSelect;
  final bool collapsed;
  final VoidCallback onToggleCollapsed;
  final bool enableBlur;
  final bool wide;
  final List<PageTreeEntry> pages;
  final String? activePageId;
  final Set<String> expandedPageIds;
  final ValueChanged<Item>? onOpenPage;
  final ValueChanged<String>? onTogglePageExpand;
  final VoidCallback? onQuickSwitch;
  final int overdueCount;
  final bool? windowExpanded;
  final VoidCallback? onToggleWindow;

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
                  if (onToggleWindow != null)
                    IconButton(
                      key: const Key('windowSizeToggle'),
                      tooltip: (windowExpanded ?? true) ? '收起为小窗' : '展开窗口',
                      icon: Icon(
                        (windowExpanded ?? true) ? CupertinoIcons.rectangle_compress_vertical : CupertinoIcons.rectangle_expand_vertical,
                        size: 16,
                      ),
                      onPressed: onToggleWindow,
                    ),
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
                  if (!collapsed && onQuickSwitch != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.xs),
                      child: InkWell(
                        key: const Key('sidebarQuickSwitch'),
                        onTap: onQuickSwitch,
                        borderRadius: BorderRadius.circular(Radii.small),
                        child: SizedBox(
                          height: Sizes.compact,
                          child: Row(
                            children: [
                              const SizedBox(width: Space.s),
                              Icon(CupertinoIcons.search, size: 14, color: colors.text3),
                              const SizedBox(width: Space.s),
                              Text('快速切换', style: AppText.caption.style.copyWith(color: colors.text3)),
                              const Spacer(),
                              Text('Ctrl+K', style: AppText.caption.style.copyWith(color: colors.text3)),
                              const SizedBox(width: Space.s),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (!collapsed && pages.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
                      child: Text(
                        '还没有页面',
                        style: AppText.caption.style.copyWith(color: colors.text3),
                      ),
                    ),
                  if (!collapsed)
                    for (final entry in pages) _pageRow(context, entry),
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
                  if (dest == ShellDestination.tasks && overdueCount > 0)
                    _badge(colors, overdueCount),
                ] else if (dest == ShellDestination.tasks && overdueCount > 0)
                  _badge(colors, overdueCount),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(AppColors colors, int count) {
    final label = count > 99 ? '99+' : '$count';
    return Container(
      key: const Key('tasksOverdueBadge'),
      margin: const EdgeInsets.only(right: Space.s),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: colors.danger,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label, style: AppText.caption.style.copyWith(color: Colors.white, fontSize: 10)),
    );
  }

  Widget _pageRow(BuildContext context, PageTreeEntry entry) {
    final colors = AppColors.ofContext(context);
    final selected = entry.item.id == activePageId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? colors.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.small),
        child: InkWell(
          key: Key('pageTree-${entry.item.id}'),
          borderRadius: BorderRadius.circular(Radii.small),
          hoverColor: colors.hover,
          onTap: onOpenPage == null ? null : () => onOpenPage!(entry.item),
          child: SizedBox(
            height: Sizes.compact,
            child: Row(
              children: [
                SizedBox(width: Space.s + entry.depth * Space.m),
                if (entry.hasChildren)
                  GestureDetector(
                    onTap: onTogglePageExpand == null ? null : () => onTogglePageExpand!(entry.item.id),
                    child: Icon(
                      expandedPageIds.contains(entry.item.id)
                          ? CupertinoIcons.chevron_down
                          : CupertinoIcons.chevron_right,
                      size: 12,
                      color: colors.text3,
                    ),
                  )
                else
                  const SizedBox(width: 12),
                const SizedBox(width: Space.xs),
                Text(entry.item.payload['icon'] as String? ?? '📄', style: const TextStyle(fontSize: 12)),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    entry.item.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.style.copyWith(color: colors.text),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
