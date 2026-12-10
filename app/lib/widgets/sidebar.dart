import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../editor/page_tree.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import 'destination.dart';
import 'frost.dart';
import 'focus_visible.dart';
import 'ui.dart';

/// Fluent / Notion style navigation pane: account header with sync state,
/// search, primary destinations with count badges, a collapsible page tree
/// with indent guides, and utility destinations at the bottom.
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
    this.statusLabel,
    this.statusColor,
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
  final String? statusLabel;
  final Color? statusColor;
  final VoidCallback? onToggleTheme;

  /// A wallpaper sits behind the pane: use a translucent frosted tint.
  final bool overWallpaper;

  static const _primary = [ShellDestination.inbox, ShellDestination.tasks, ShellDestination.calendar];
  static const _secondary = [ShellDestination.transfers, ShellDestination.trash, ShellDestination.settings];

  static IconData iconFor(ShellDestination dest, {bool filled = false}) => switch (dest) {
    ShellDestination.inbox => filled ? Icons.inbox_rounded : Icons.inbox_outlined,
    ShellDestination.tasks => filled ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
    ShellDestination.calendar => filled ? Icons.calendar_month_rounded : Icons.calendar_month_outlined,
    ShellDestination.settings => filled ? Icons.settings_rounded : Icons.settings_outlined,
    ShellDestination.trash => filled ? Icons.delete_rounded : Icons.delete_outline_rounded,
    ShellDestination.transfers => filled ? Icons.swap_vert_circle_rounded : Icons.swap_vert_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final width = wide ? (collapsed ? Sizes.sidebarCollapsedWidth : Sizes.sidebarWidth) : double.infinity;
    final hPad = collapsed ? Space.s : (wide ? Space.m - 2 : Space.m);
    final body = SizedBox(
      width: width,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _account(context, colors),
            if (!collapsed && onQuickSwitch != null)
              Padding(padding: EdgeInsets.fromLTRB(hPad, Space.xs, hPad, Space.s), child: _search(colors))
            else if (onQuickSwitch != null)
              _railButton(
                colors,
                key: const Key('sidebarQuickSwitch'),
                icon: Icons.search_rounded,
                tooltip: '搜索 (Ctrl+K)',
                onTap: onQuickSwitch!,
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, Space.s),
                children: [
                  for (final dest in _primary) _row(context, colors, dest),
                  if (!collapsed) ...[
                    const SizedBox(height: Space.l),
                    _sectionHeader(colors),
                    if (pages.isEmpty) _emptyPages(colors),
                    for (final entry in pages) _pageRow(context, colors, entry),
                  ],
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, Space.xs, hPad, 0),
              child: Column(children: [for (final dest in _secondary) _row(context, colors, dest)]),
            ),
            _utilities(colors),
          ],
        ),
      ),
    );
    // Over a wallpaper the sidebar is one frosted pane (blur + tint sized for
    // AA); the pages beside it are separate cards, never a second pane on top.
    if (overWallpaper) {
      return FrostSurface(
        sigma: frostSigma,
        // Nav labels are full-strength text; text2 (section labels) is the
        // weakest text on this pane, so it sets the frost alpha.
        tint: paneFill(context, colors, base: colors.sidebar, text: colors.text2),
        child: body,
      );
    }
    return FrostSurface(enableBlur: false, child: body);
  }

  Widget _account(BuildContext context, AppColors colors) {
    final name = (username == null || username!.isEmpty) ? 'SyncNotes' : username!;
    final initial = name.characters.first.toUpperCase();
    final dot = statusColor ?? colors.text3;
    final avatar = Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: colors.accentFill, shape: BoxShape.circle),
          child: Text(initial, style: AppText.title.style.copyWith(color: colors.onAccent, height: 1)),
        ),
        Positioned(
          right: -2,
          bottom: -2,
          child: StatusDot(color: dot, size: 11, ring: colors.sidebar),
        ),
      ],
    );
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(0, Space.m, 0, Space.s),
        child: Center(
          child: Tooltip(message: '$name · ${statusLabel ?? ''}', child: avatar),
        ),
      );
    }
    return Padding(
      // Sidebar grid: surfaces start at x=10, leading glyphs at x=20, labels
      // at x=50 (nav) / x=62 (account, larger avatar).
      padding: const EdgeInsets.fromLTRB(20, Space.m, Space.s, Space.s),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: Space.m - 2),
          Expanded(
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
                    style: AppText.caption.style.copyWith(color: colors.text2),
                  ),
              ],
            ),
          ),
          if (onToggleTheme != null)
            _iconButton(
              key: const Key('sidebarThemeToggle'),
              tooltip: colors.isDark ? '切换到浅色' : '切换到深色',
              icon: colors.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              onPressed: onToggleTheme!,
            ),
          if (wide)
            _iconButton(
              key: const Key('sidebarToggle'),
              tooltip: '收起侧边栏 (Ctrl+\\)',
              icon: Icons.keyboard_double_arrow_left_rounded,
              onPressed: onToggleCollapsed,
            ),
        ],
      ),
    );
  }

  Widget _search(AppColors colors) {
    final radius = wide ? Radii.small : Radii.pill;
    return Material(
      color: colors.isDark ? colors.fill : colors.background,
      borderRadius: BorderRadius.circular(radius),
      child: Tooltip(
        message: '搜索（Ctrl K）',
        child: InkWell(
          key: const Key('sidebarQuickSwitch'),
          onTap: onQuickSwitch,
          borderRadius: BorderRadius.circular(radius),
          child: Container(
            height: wide ? Sizes.control : 44,
            padding: EdgeInsets.symmetric(horizontal: wide ? Space.s + 2 : Space.l),
            child: Row(
              children: [
                SizedBox(
                  width: wide ? 20 : 24,
                  child: Icon(Icons.search_rounded, size: wide ? 20 : 22, color: colors.text3),
                ),
                SizedBox(width: wide ? Space.s + 2 : Space.m),
                Expanded(
                  child: Text('搜索', style: AppText.body.style.copyWith(color: colors.text3)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.only(left: Space.s + 2, bottom: Space.xs),
      child: Row(
        children: [
          Expanded(
            child: Text('页面', style: AppText.label.style.copyWith(color: colors.text3)),
          ),
          if (onCreatePage != null)
            _iconButton(
              key: const Key('sidebarNewPage'),
              tooltip: '新建页面',
              icon: Icons.add_rounded,
              onPressed: onCreatePage!,
              size: 26,
            ),
        ],
      ),
    );
  }

  Widget _emptyPages(AppColors colors) {
    if (onCreatePage == null) return const SizedBox.shrink();
    return _NavSurface(
      selected: false,
      onTap: onCreatePage!,
      height: Sizes.control,
      child: Row(
        children: [
          const SizedBox(width: Space.s + 2),
          SizedBox(width: 20, child: Icon(Icons.note_add_outlined, size: 18, color: colors.text3)),
          const SizedBox(width: Space.s + 2),
          Text('新建第一个页面', style: AppText.body.style.copyWith(color: colors.text3)),
        ],
      ),
    );
  }

  Widget _utilities(AppColors colors) {
    final window = onToggleWindow == null
        ? null
        : _iconButton(
            key: const Key('windowSizeToggle'),
            tooltip: (windowExpanded ?? true) ? '收起为小窗' : '展开窗口',
            icon: (windowExpanded ?? true) ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
            onPressed: onToggleWindow!,
          );
    final expand = (wide && collapsed)
        ? _iconButton(
            key: const Key('sidebarToggle'),
            tooltip: '展开侧边栏 (Ctrl+\\)',
            icon: Icons.keyboard_double_arrow_right_rounded,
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
    double size = 30,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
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
    // One selection at a time: an open page owns the highlight.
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
        color: on ? colors.accent : colors.text2,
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
          // A plain count, no pill: color only says what it is (overdue = red,
          // unread = accent).
          : Container(
              key: danger ? const Key('tasksOverdueBadge') : const Key('inboxUnreadBadge'),
              constraints: const BoxConstraints(minWidth: 20),
              alignment: Alignment.centerRight,
              child: Text(
                count > 99 ? '99+' : '$count',
                style: AppText.label.style.copyWith(color: danger ? colors.danger : colors.accent, fontSize: 12),
              ),
            );
    }
    final tile = _NavSurface(
      key: Key(dest.keyName),
      selected: on,
      onTap: () => onSelect(dest),
      height: m.navItem,
      radius: wide ? Radii.small : m.navItem / 2,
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
                  child: Text(
                    dest.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (wide ? (on ? AppText.bodyStrong : AppText.body) : AppText.bodyStrong).style.copyWith(
                      color: wide || on ? colors.text : colors.text2,
                    ),
                  ),
                ),
                if (badge != null) ...[badge, SizedBox(width: wide ? Space.s : Space.l)],
              ],
            ),
    );
    // Desktop WinUI NavigationViewItem: 36 high + 2px top/bottom (40 pitch).
    // Phone M3 Navigation Drawer: 56dp stadium rows with 0dp vertical gap.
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
    // Same columns as the nav rows: glyph slot at x=20 (20 wide), label at
    // x=50. Each level indents by one glyph slot + gap (30) and draws its
    // guide under the parent's glyph centre. The disclosure chevron sits at
    // the trailing edge so it never shifts the label column.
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
                child: emoji != null && emoji.isNotEmpty
                    ? Text(emoji, style: TextStyle(fontSize: wide ? 14 : 18, height: 1))
                    : Icon(Icons.description_outlined, size: wide ? 20 : 22, color: on ? colors.accent : colors.text3),
              ),
            ),
            SizedBox(width: wide ? Space.s + 2 : Space.m),
            Expanded(
              child: Text(
                entry.item.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (on ? AppText.bodyStrong : AppText.body).style.copyWith(color: on ? colors.text : colors.text2),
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
                    child: Icon(Icons.chevron_right_rounded, size: wide ? 16 : 20, color: colors.text3),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Rounded nav surface with hover / pressed / selected state layers and an
/// optional Fluent selection indicator (a short accent pill on the left).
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
        ? (widget.pillSelected || colors.isDark ? colors.selected : colors.elevated)
        : (_hover ? colors.hover : Colors.transparent);
    final surface = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : Motion.microShort,
        height: widget.height,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(widget.radius),
          boxShadow: widget.selected && !colors.isDark && !widget.pillSelected
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 2, offset: const Offset(0, 1))]
              : null,
        ),
        // The ring is drawn on top so it never shifts the content columns.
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
            // Focus is a ring (keyboard only), never a fill that reads as a
            // second selection.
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
                          color: colors.accent,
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
    return surface;
  }
}
