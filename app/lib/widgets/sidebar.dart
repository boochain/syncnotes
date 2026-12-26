import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../editor/page_tree.dart';
import '../l10n/strings.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'destination.dart';
import 'focus_visible.dart';
import 'frost.dart';
import 'ui.dart';
import 'user_avatar.dart';

/// v0.8.5 / Linear style navigation pane: account header with live sync ring,
/// quick-switch search pill with Ctrl+K hint, primary destinations with capsule
/// count badges, collapsible page tree with indent guides, and bottom utilities.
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
    this.onCreatePage,
    this.overdueCount = 0,
    this.inboxUnread = 0,
    this.windowExpanded,
    this.onToggleWindow,
    this.username,
    this.avatarBytes,
    this.avatarColorHex,
    this.onAvatarTap,
    this.statusLabel,
    this.statusColor,
    this.isOffline = false,
    this.isSyncing = false,
    this.onReconnect,
    this.onToggleTheme,
    this.overWallpaper = false,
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
  final VoidCallback? onCreatePage;
  final int overdueCount;
  final int inboxUnread;
  final bool? windowExpanded;
  final VoidCallback? onToggleWindow;
  final String? username;
  final Uint8List? avatarBytes;
  final String? avatarColorHex;
  final VoidCallback? onAvatarTap;
  final String? statusLabel;
  final Color? statusColor;
  final bool isOffline;
  final bool isSyncing;
  final VoidCallback? onReconnect;
  final VoidCallback? onToggleTheme;
  final bool overWallpaper;

  static const _primary = [
    ShellDestination.overview,
    ShellDestination.inbox,
    ShellDestination.tasks,
    ShellDestination.calendar,
  ];
  static const _secondary = [ShellDestination.transfers, ShellDestination.trash, ShellDestination.settings];

  static IconData iconFor(ShellDestination dest, {bool filled = false}) => switch (dest) {
    ShellDestination.overview => AppIcons.overview,
    ShellDestination.inbox => AppIcons.inbox(filled: filled),
    ShellDestination.tasks => AppIcons.tasks(filled: filled),
    ShellDestination.calendar => AppIcons.calendar(filled: filled),
    ShellDestination.settings => AppIcons.settings(filled: filled),
    ShellDestination.trash => AppIcons.trash(filled: filled),
    ShellDestination.transfers => AppIcons.transfers(filled: filled),
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final width = wide ? (collapsed ? Sizes.sidebarCollapsedWidth : Sizes.sidebarWidth) : double.infinity;
    final hPad = collapsed ? Space.s : (wide ? Space.m - 2 : Space.m);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        border: wide && !overWallpaper
            ? Border(right: BorderSide(color: colors.separator, width: 1))
            : null,
      ),
      child: SizedBox(
        width: width,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _account(context, colors),
              if (!collapsed && onQuickSwitch != null)
                Padding(padding: EdgeInsets.fromLTRB(hPad, Space.xs, hPad, Space.s + 2), child: _search(context, colors))
              else if (onQuickSwitch != null)
                _railButton(
                  colors,
                  key: const Key('sidebarQuickSwitch'),
                  icon: AppIcons.search,
                  tooltip: context.t('搜索 (Ctrl+K)', 'Search (Ctrl+K)'),
                  onTap: onQuickSwitch!,
                ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, Space.s),
                  children: [
                    for (final dest in _primary) _row(context, colors, dest),
                    if (!collapsed) ...[
                      const SizedBox(height: Space.l),
                      _sectionHeader(context, colors),
                      if (pages.isEmpty) _emptyPages(context, colors),
                      for (final entry in pages) _pageRow(context, colors, entry),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, Space.xs, hPad, 0),
                child: Column(children: [for (final dest in _secondary) _row(context, colors, dest)]),
              ),
              _utilities(context, colors),
            ],
          ),
        ),
      ),
    );
    final wrapped = overWallpaper
        ? FrostSurface(
            sigma: frostSigma,
            enableBlur: enableBlur,
            tint: paneFill(context, colors, base: colors.sidebar, text: colors.text2),
            child: body,
          )
        : FrostSurface(enableBlur: false, tint: colors.sidebar, child: body);
    return RepaintBoundary(child: wrapped);
  }

  Widget _account(BuildContext context, AppColors colors) {
    final name = (username == null || username!.isEmpty) ? 'SyncNotes' : username!;
    final dot = statusColor ?? colors.text3;
    final avatar = UserAvatar(
      key: const Key('sidebarAvatar'),
      username: name,
      avatarBytes: avatarBytes,
      avatarColorHex: avatarColorHex,
      size: 32,
      statusColor: dot,
      statusRingColor: colors.sidebar,
      showTooltip: wide,
      onTap: onAvatarTap,
    );
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(0, Space.m, 0, Space.s),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(message: '$name · ${statusLabel ?? ''}', child: avatar),
            if (isOffline && onReconnect != null) ...[
              const SizedBox(height: Space.xs),
              _iconButton(
                key: const Key('sidebarReconnect'),
                tooltip: context.t('重新连接服务器', 'Reconnect to server'),
                icon: AppIcons.sync,
                color: colors.danger,
                onPressed: onReconnect!,
              ),
            ],
          ],
        ),
      );
    }
    return Padding(
      // Strict desktop sidebar 3-line grid: surfaces x=10..249, labels x=50
      // (avatar 10..42 + 8px gap = 50, matching Search & nav items' 10+10+20+10=50).
      padding: EdgeInsets.fromLTRB(
        wide ? Space.m - 2 : Space.m + Space.l,
        Space.m + 2,
        wide ? Space.m - 2 : Space.m,
        Space.s,
      ),
      child: Row(
        children: [
          avatar,
          SizedBox(width: wide ? Space.s : Space.m - 2),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onReconnect,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    key: const Key('sidebarAccount'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.style.copyWith(color: colors.text),
                  ),
                  if (statusLabel != null)
                    Text(
                      statusLabel!,
                      key: const Key('sidebarSyncStatus'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(
                        color: isOffline ? colors.danger : colors.text2,
                        fontSize: 11.5,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (onReconnect != null)
            IconButton(
              key: const Key('sidebarReconnect'),
              tooltip: isOffline
                  ? context.t('重新连接服务器', 'Reconnect to server')
                  : context.t('立即同步 / 重连', 'Sync / reconnect'),
              onPressed: isSyncing ? null : onReconnect,
              icon: isSyncing
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: colors.accentFill,
                      ),
                    )
                  : Icon(
                      AppIcons.sync,
                      size: 17,
                      color: isOffline ? colors.danger : colors.text2,
                    ),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(28, 28),
                fixedSize: const Size(28, 28),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                backgroundColor: isOffline ? colors.danger.withValues(alpha: 0.12) : null,
              ),
            ),
          if (onToggleTheme != null)
            _iconButton(
              key: const Key('sidebarThemeToggle'),
              tooltip: colors.isDark
                  ? context.t('切换到浅色', 'Switch to light mode')
                  : context.t('切换到深色', 'Switch to dark mode'),
              icon: colors.isDark ? AppIcons.lightMode : AppIcons.darkMode,
              onPressed: onToggleTheme!,
            ),
          if (wide)
            Transform.translate(
              offset: const Offset(4, 0),
              child: _iconButton(
                key: const Key('sidebarToggle'),
                tooltip: context.t('收起侧边栏 (Ctrl+\\)', 'Collapse sidebar (Ctrl+\\)'),
                icon: AppIcons.sidebarCollapse,
                onPressed: onToggleCollapsed,
              ),
            ),
        ],
      ),
    );
  }

  Widget _search(BuildContext context, AppColors colors) {
    final radius = wide ? Radii.medium : Radii.pill;
    return Material(
      color: colors.isDark ? colors.elevated : colors.background,
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: colors.separator.withValues(alpha: colors.isDark ? 0.8 : 0.9)),
        ),
        child: Tooltip(
          message: context.t('快速跳转（Ctrl K）', 'Quick switch (Ctrl+K)'),
          child: InkWell(
            key: const Key('sidebarQuickSwitch'),
            onTap: onQuickSwitch,
            borderRadius: BorderRadius.circular(radius),
            child: Container(
              height: wide ? Sizes.control + 2 : 38,
              padding: EdgeInsets.symmetric(horizontal: wide ? Space.s + 2 : Space.l),
              child: Row(
                children: [
                  SizedBox(
                    width: wide ? 20 : 24,
                    child: Icon(AppIcons.search, size: wide ? 16 : 20, color: colors.text3),
                  ),
                  SizedBox(width: wide ? Space.s + 2 : Space.m),
                  Expanded(
                    child: OpticalText(
                      context.t('搜索…', 'Search…'),
                      style: AppText.body.buttonStyle.copyWith(color: colors.text3, fontSize: 13),
                    ),
                  ),
                  if (wide) const KeyCap('Ctrl K'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, AppColors colors) {
    return Padding(
      padding: EdgeInsets.only(left: wide ? Space.s + 2 : Space.l, bottom: Space.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.t('页面', 'Pages'),
              style: AppText.label.style.copyWith(color: colors.text3),
            ),
          ),
          if (onCreatePage != null)
            Transform.translate(
              offset: Offset(wide ? 4 : 0, 0),
              child: _iconButton(
                key: const Key('sidebarNewPage'),
                tooltip: context.t('新建页面', 'New page'),
                icon: AppIcons.add,
                onPressed: onCreatePage!,
                size: 26,
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyPages(BuildContext context, AppColors colors) {
    if (onCreatePage == null) return const SizedBox.shrink();
    return _NavSurface(
      selected: false,
      onTap: onCreatePage!,
      height: Sizes.control,
      child: Row(
        children: [
          const SizedBox(width: Space.s + 2),
          SizedBox(width: 20, child: Icon(AppIcons.pageAdd, size: 18, color: colors.text3)),
          const SizedBox(width: Space.s + 2),
          Expanded(
            child: OpticalText(
              context.t('新建第一个页面', 'Create first page'),
              style: AppText.body.buttonStyle.copyWith(color: colors.text3, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _utilities(BuildContext context, AppColors colors) {
    final window = onToggleWindow == null
        ? null
        : _iconButton(
            key: const Key('windowSizeToggle'),
            tooltip: (windowExpanded ?? true)
                ? context.t('收起为小窗', 'Compact window')
                : context.t('展开窗口', 'Expand window'),
            icon: (windowExpanded ?? true) ? AppIcons.windowCompact : AppIcons.windowExpand,
            onPressed: onToggleWindow!,
          );
    final expand = (wide && collapsed)
        ? _iconButton(
            key: const Key('sidebarToggle'),
            tooltip: context.t('展开侧边栏 (Ctrl+\\)', 'Expand sidebar (Ctrl+\\)'),
            icon: AppIcons.sidebarExpand,
            onPressed: onToggleCollapsed,
          )
        : null;
    if (window == null && expand == null) return const SizedBox(height: Space.s);
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.s),
        child: Column(children: [?window, ?expand]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, Space.xs, Space.s, Space.s),
      child: Row(children: [?window, const Spacer()]),
    );
  }

  Widget _iconButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    Color? color,
    double size = 30,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18, color: color),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: Size(size, size),
        fixedSize: Size(size, size),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget _railButton(
    AppColors colors, {
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
      child: Tooltip(
        message: tooltip,
        child: _NavSurface(
          key: key,
          selected: false,
          onTap: onTap,
          height: Sizes.navItem,
          child: Center(child: Icon(icon, size: 20, color: colors.text2)),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, AppColors colors, ShellDestination dest) {
    final pageOpen = activePageId != null && pages.any((e) => e.item.id == activePageId);
    final on = dest == selected && !pageOpen;
    final m = wide ? Metrics.desktop : Metrics.mobile;
    final count = switch (dest) {
      ShellDestination.inbox => inboxUnread,
      ShellDestination.tasks => overdueCount,
      _ => 0,
    };
    final danger = dest == ShellDestination.tasks;
    final icon = SizedBox(
      width: wide ? 20 : 24,
      child: Icon(
        iconFor(dest, filled: on),
        size: m.navIcon,
        color: on ? colors.accentFill : colors.text2,
      ),
    );
    Widget? badge;
    if (count > 0) {
      badge = collapsed
          ? Container(
              key: danger ? const Key('tasksOverdueBadge') : null,
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: danger ? colors.danger : colors.accentFill, shape: BoxShape.circle),
            )
          : Container(
              key: danger ? const Key('tasksOverdueBadge') : const Key('inboxUnreadBadge'),
              height: 18,
              constraints: const BoxConstraints(minWidth: 20),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: danger ? colors.danger.withValues(alpha: 0.14) : colors.accentContainer,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: OpticalText(
                count > 99 ? '99+' : '$count',
                style: AppText.label.buttonStyle.copyWith(
                  color: danger ? colors.danger : colors.onAccentContainer,
                  fontSize: 10.5,
                ),
              ),
            );
    }
    final tile = _NavSurface(
      key: Key(dest.keyName),
      selected: on,
      onTap: () => onSelect(dest),
      height: m.navItem,
      radius: wide ? Radii.medium - 1 : m.navItem / 2,
      indicator: wide,
      pillSelected: !wide,
      child: collapsed
          ? Stack(
              alignment: Alignment.center,
              children: [
                icon,
                if (badge != null) Positioned(top: 6, right: 8, child: badge),
              ],
            )
          : Row(
              children: [
                SizedBox(width: wide ? Space.m - 2 : Space.l),
                icon,
                SizedBox(width: wide ? Space.m - 2 : Space.m),
                Expanded(
                  child: OpticalText(
                    dest.label,
                    style: (wide ? (on ? AppText.bodyStrong : AppText.body) : AppText.bodyStrong).buttonStyle.copyWith(
                      color: wide || on ? colors.text : colors.text2,
                      fontSize: wide ? 13.5 : 14,
                    ),
                  ),
                ),
                if (badge != null) ...[badge, SizedBox(width: wide ? Space.s : Space.l)],
              ],
            ),
    );
    final vPad = wide ? (Sizes.navPitch - Sizes.navItem) / 2 : m.navGap / 2;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: vPad),
      child: collapsed ? Tooltip(message: dest.label, child: tile) : tile,
    );
  }

  Widget _pageRow(BuildContext context, AppColors colors, PageTreeEntry entry) {
    final on = entry.item.id == activePageId;
    final expanded = expandedPageIds.contains(entry.item.id);
    final emoji = entry.item.payload['icon'] as String?;
    const step = 30.0;
    final rowH = wide ? 30.0 : 44.0;
    final chevronBox = wide ? 28.0 : 40.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0.5),
      child: _NavSurface(
        key: Key('pageTree-${entry.item.id}'),
        selected: on,
        onTap: onOpenPage == null ? () {} : () => onOpenPage!(entry.item),
        height: rowH,
        radius: wide ? Radii.small : rowH / 2,
        pillSelected: !wide,
        child: Row(
          children: [
            SizedBox(width: wide ? Space.s + 2 : Space.l),
            for (var d = 0; d < entry.depth; d++)
              SizedBox(
                width: step,
                height: rowH,
                child: Align(
                  alignment: const Alignment(-1 + 20 / step, 0),
                  child: Container(width: 1, color: colors.separator),
                ),
              ),
            SizedBox(
              width: wide ? 20 : 24,
              child: Center(
                child: Icon(
                  AppIcons.resolvePageIcon(emoji) ?? AppIcons.page,
                  size: wide ? 20 : 22,
                  color: on ? colors.accentFill : colors.text3,
                ),
              ),
            ),
            SizedBox(width: wide ? Space.s + 2 : Space.m),
            Expanded(
              child: OpticalText(
                entry.item.displayTitle,
                style: (on ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(
                  color: on ? colors.text : colors.text2,
                  fontSize: wide ? 13.5 : 14,
                ),
              ),
            ),
            if (entry.hasChildren)
              SizedBox(
                width: chevronBox,
                height: chevronBox,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Radii.extraSmall),
                  onTap: onTogglePageExpand == null ? null : () => onTogglePageExpand!(entry.item.id),
                  child: AnimatedRotation(
                    turns: expanded ? 0.25 : 0,
                    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Motion.micro,
                    child: Icon(AppIcons.chevronRight, size: wide ? 16 : 20, color: colors.text3),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavSurface extends StatefulWidget {
  const _NavSurface({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    required this.height,
    this.radius = Radii.small,
    this.indicator = false,
    this.pillSelected = false,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final double height;
  final double radius;
  final bool indicator;
  final bool pillSelected;

  @override
  State<_NavSurface> createState() => _NavSurfaceState();
}

class _NavSurfaceState extends State<_NavSurface> {
  bool _hover = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    FocusVisible.ensureInstalled();
    FocusVisible.keyboard.addListener(_onMode);
  }

  void _onMode() {
    if (mounted && _focused) setState(() {});
  }

  @override
  void dispose() {
    FocusVisible.keyboard.removeListener(_onMode);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final keyboardFocus = FocusVisible.keyboard.value;
    final bg = widget.selected
        ? (widget.pillSelected ? colors.accentContainer : (colors.isDark ? colors.elevated : colors.background))
        : (_hover ? colors.hover : Colors.transparent);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : Motion.microShort,
        curve: MotionCurves.standard,
        height: widget.height,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(widget.radius),
          boxShadow: widget.selected && !colors.isDark && !widget.pillSelected
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3, offset: const Offset(0, 1))]
              : null,
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: _focused && keyboardFocus ? colors.text : Colors.transparent,
            width: 2,
            strokeAlign: BorderSide.strokeAlignInside,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(widget.radius),
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            onFocusChange: (f) => setState(() => _focused = f),
            child: Stack(
              children: [
                Positioned.fill(child: widget.child),
                if (widget.indicator)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: AnimatedContainer(
                        duration: reduce ? Duration.zero : Motion.micro,
                        curve: MotionCurves.emphasizedDecelerate,
                        width: 3,
                        height: widget.selected ? 16 : 0,
                        decoration: BoxDecoration(
                          color: colors.accentFill,
                          borderRadius: BorderRadius.circular(Radii.pill),
                        ),
                      ),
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
