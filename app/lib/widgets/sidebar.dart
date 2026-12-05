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
            _brand(colors),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Space.xs, Space.xs, Space.xs, Space.s),
                children: [
                  for (final dest in _primary) _row(context, dest),
                  if (!collapsed) ...[
                    const SizedBox(height: Space.s),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.s, Space.xs, Space.s, Space.xs),
                      child: Text('页面', style: AppText.caption.style.copyWith(color: colors.text2)),
                    ),
                    if (onQuickSwitch != null) _quickSwitch(colors),
                    if (pages.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
                        child: Text(
                          '还没有页面',
                          style: AppText.caption.style.copyWith(color: colors.text3),
                        ),
                      ),
                    for (final entry in pages) _pageRow(context, entry),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: colors.separator),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xs, Space.xs, Space.xs, 0),
              child: Column(
                children: [
                  for (final dest in _secondary) _row(context, dest),
                ],
              ),
            ),
            _utilities(colors),
            const SizedBox(height: Space.xs),
          ],
        ),
      ),
    );
    return FrostSurface(enableBlur: enableBlur && !collapsed, child: body);
  }

  /// Wordmark only. Window and collapse controls live in [_utilities] so a
  /// 56px collapsed rail never tries to fit two buttons beside the logo.
  Widget _brand(AppColors colors) {
    return SizedBox(
      height: Sizes.bar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.s),
        child: Row(
          children: [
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
            ],
          ],
        ),
      ),
    );
  }

  Widget _quickSwitch(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xs),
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
    );
  }

  Widget _utilities(AppColors colors) {
    final window = onToggleWindow == null
        ? null
        : _toolButton(
            key: const Key('windowSizeToggle'),
            tooltip: (windowExpanded ?? true) ? '收起为小窗' : '展开窗口',
            icon: (windowExpanded ?? true)
                ? CupertinoIcons.rectangle_compress_vertical
                : CupertinoIcons.rectangle_expand_vertical,
            onPressed: onToggleWindow!,
          );
    final collapse = !wide
        ? null
        : _toolButton(
            key: const Key('sidebarToggle'),
            tooltip: collapsed ? '展开侧边栏' : '收起侧边栏',
            icon: collapsed ? CupertinoIcons.sidebar_left : CupertinoIcons.chevron_left_2,
            onPressed: onToggleCollapsed,
          );
    if (window == null && collapse == null) return const SizedBox(height: Space.s);
    if (collapsed) {
      return Column(
        children: [
          ?window,
          ?collapse,
        ],
      );
    }
    return SizedBox(
      height: Sizes.bar,
      child: Row(
        children: [
          ?window,
          const Spacer(),
          ?collapse,
        ],
      ),
    );
  }

  Widget _toolButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(Sizes.bar, Sizes.bar),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      ),
    );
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.control),
            child: Row(
              children: [
                Container(
                  width: 2,
                  height: 16,
                  margin: const EdgeInsets.only(left: Space.xs),
                  color: selected ? colors.accent : Colors.transparent,
                ),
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
                    _badge(colors, overdueCount, compact: false),
                ] else if (dest == ShellDestination.tasks && overdueCount > 0)
                  _badge(colors, overdueCount, compact: true),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(AppColors colors, int count, {required bool compact}) {
    if (compact) {
      return Container(
        key: const Key('tasksOverdueBadge'),
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(left: 2),
        decoration: BoxDecoration(color: colors.danger, shape: BoxShape.circle),
      );
    }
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
