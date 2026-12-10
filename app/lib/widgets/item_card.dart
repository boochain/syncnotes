import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'ui.dart';

/// One action in an item's menu. The same list feeds the right-click
/// context menu, the long-press sheet and the "…" overflow menu, so every
/// action is reachable by mouse, touch, keyboard and screen reader.
class ItemMenuEntry {
  const ItemMenuEntry({
    required this.key,
    required this.label,
    required this.onSelected,
    this.icon,
    this.danger = false,
    this.group = 0,
    this.overflow = false,
  });

  final String key;
  final String label;
  final IconData? icon;
  final bool danger;

  /// Adjacent entries with different [group] values are separated by a divider.
  final int group;

  /// Secondary low-frequency actions tucked under a "更多…" submenu.
  final bool overflow;
  final VoidCallback onSelected;
}

/// Desktop / web: a Fluent-style context menu at [position] (pointer or the
/// trigger). Touch: an M3 modal bottom sheet. Menus are light-dismiss.
Future<void> showItemMenu(
  BuildContext context, {
  required List<ItemMenuEntry> entries,
  Offset? position,
  String? title,
}) async {
  final colors = AppColors.ofContext(context);
  final m = Metrics.of(context);
  final wide = m == Metrics.desktop;

  final primary = <ItemMenuEntry>[for (final e in entries) if (!e.overflow) e];
  final secondary = <ItemMenuEntry>[for (final e in entries) if (e.overflow) e];
  ItemMenuEntry? moreEntry;
  final visible = <ItemMenuEntry>[];
  if (secondary.isNotEmpty) {
    moreEntry = ItemMenuEntry(
      key: 'actionMoreSubmenu',
      label: '更多…',
      icon: AppIcons.more,
      group: 3,
      onSelected: () {},
    );
    var inserted = false;
    for (final e in primary) {
      if (!inserted && e.danger) {
        visible.add(moreEntry);
        inserted = true;
      }
      visible.add(e);
    }
    if (!inserted) visible.add(moreEntry);
  } else {
    visible.addAll(primary);
  }

  if (wide) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final at = position ?? (globalRectOfContext(context)?.bottomLeft ?? overlay.size.center(Offset.zero));
    final items = <PopupMenuEntry<ItemMenuEntry>>[];
    int? prevGroup;
    for (final e in visible) {
      if (prevGroup != null && e.group != prevGroup) {
        items.add(const PopupMenuDivider(height: 9));
      }
      prevGroup = e.group;
      items.add(
        PopupMenuItem<ItemMenuEntry>(
          key: Key(e.key),
          value: e,
          height: Sizes.navItem,
          child: _MenuRow(entry: e, colors: colors, iconSize: 16, submenu: identical(e, moreEntry)),
        ),
      );
    }
    final chosen = await showMenu<ItemMenuEntry>(
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      popUpAnimationStyle: AnimationStyle(
        duration: Motion.of(context, Motion.menuEnter),
        reverseDuration: Motion.of(context, Motion.menuExit),
      ),
      items: items,
    );
    if (chosen == null) return;
    if (identical(chosen, moreEntry)) {
      if (!context.mounted) return;
      await showItemMenu(
        context,
        entries: [
          for (final s in secondary)
            ItemMenuEntry(
              key: s.key,
              label: s.label,
              icon: s.icon,
              danger: s.danger,
              group: 0,
              onSelected: s.onSelected,
            ),
        ],
        position: at,
        title: '更多操作',
      );
      return;
    }
    chosen.onSelected();
    return;
  }

  final rows = <Widget>[];
  int? prevGroup;
  for (final e in visible) {
    if (prevGroup != null && e.group != prevGroup) {
      rows.add(Divider(height: 9, indent: Space.xxl, endIndent: Space.xxl, color: colors.separator));
    }
    prevGroup = e.group;
    rows.add(
      InkWell(
        key: Key(e.key),
        onTap: () => Navigator.pop(context, e),
        child: SizedBox(
          height: Metrics.mobile.rowOneLine,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
            child: _MenuRow(entry: e, colors: colors, iconSize: 24, submenu: identical(e, moreEntry)),
          ),
        ),
      ),
    );
  }
  final chosen = await showModalBottomSheet<ItemMenuEntry>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    sheetAnimationStyle: AnimationStyle(
      duration: Motion.of(context, Motion.dialogEnter),
      reverseDuration: Motion.of(context, Motion.dialogExit),
    ),
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xxl, 0, Space.xxl, Space.s),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong.style.copyWith(color: colors.text2),
                ),
              ),
            ...rows,
            const SizedBox(height: Space.s),
          ],
        ),
      ),
    ),
  );
  if (chosen == null) return;
  if (identical(chosen, moreEntry)) {
    if (!context.mounted) return;
    await showItemMenu(
      context,
      entries: [
        for (final s in secondary)
          ItemMenuEntry(
            key: s.key,
            label: s.label,
            icon: s.icon,
            danger: s.danger,
            group: 0,
            onSelected: s.onSelected,
          ),
      ],
      title: '更多操作',
    );
    return;
  }
  chosen.onSelected();
}

/// The card a page was last opened from (global rect), consumed by the page
/// host for its container transform.
abstract final class OpenOrigin {
  static Rect? last;

  static Rect? take() {
    final r = last;
    last = null;
    return r;
  }
}

Rect? globalRectOfContext(BuildContext context) {
  final ro = context.findRenderObject();
  if (ro is RenderBox && ro.hasSize) return ro.localToGlobal(Offset.zero) & ro.size;
  return null;
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.entry, required this.colors, required this.iconSize, this.submenu = false});
  final ItemMenuEntry entry;
  final AppColors colors;
  final double iconSize;
  final bool submenu;

  @override
  Widget build(BuildContext context) {
    final fg = entry.danger ? colors.danger : colors.text;
    return Row(
      children: [
        SizedBox(
          width: iconSize,
          child: entry.icon == null
              ? null
              : Icon(entry.icon, size: iconSize, color: entry.danger ? colors.danger : colors.text2),
        ),
        SizedBox(width: iconSize > 20 ? Space.l : Space.m),
        Expanded(
          child: Text(
            entry.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.style.copyWith(color: fg),
          ),
        ),
        if (submenu) Icon(AppIcons.chevronRight, size: iconSize, color: colors.text3),
      ],
    );
  }
}

/// A content-layer item card: one item, one card (no card-in-card).
///
/// - Completion is not a leading control. It is a swipe (start → end), the
///   long-press / right-click menu and the overflow menu. Screen readers get
///   a custom action with the same label.
/// - Completed items show a thin success bar with a check, inside the card's
///   left edge (it sits in the row's leading padding, so text never moves).
/// - Hover lifts the card with a soft shadow (Fluent shadow4 shape).
class ItemCard extends StatefulWidget {
  const ItemCard({
    super.key,
    required this.child,
    required this.onTap,
    required this.menuEntries,
    this.onLongPress,
    this.menuTitle,
    this.done = false,
    this.selected = false,
    this.onToggleDone,
    this.completeLabel = '标为已完成',
    this.reopenLabel = '标为未完成',
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback onTap;
  final List<ItemMenuEntry> Function() menuEntries;

  /// Optional override for long-press (e.g. entering selection mode in Trash).
  /// Defaults to opening the item menu when null.
  final VoidCallback? onLongPress;
  final String? menuTitle;
  final bool done;
  final bool selected;

  /// Null when the item cannot be completed (folders): no swipe either.
  final VoidCallback? onToggleDone;
  final String completeLabel;
  final String reopenLabel;
  final String? semanticLabel;

  @override
  State<ItemCard> createState() => ItemCardState();
}

class ItemCardState extends State<ItemCard> with SingleTickerProviderStateMixin {
  /// Fraction of the card width that commits a swipe.
  static const commitFraction = 0.35;

  late final AnimationController _settle = AnimationController(vsync: this, duration: Motion.swipeSettle);
  double _dx = 0;
  double _from = 0;
  double _width = 1;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      setState(() => _dx = _from * (1 - MotionCurves.standard.transform(_settle.value)));
    });
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  void openMenu([Offset? at]) {
    showItemMenu(context, entries: widget.menuEntries(), position: at, title: widget.menuTitle);
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (widget.onToggleDone == null) return;
    _settle.stop();
    setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, _width * 0.6));
  }

  void _dragEnd(DragEndDetails d) {
    if (widget.onToggleDone == null) return;
    final commit = _dx >= _width * commitFraction || (d.primaryVelocity ?? 0) > 900 && _dx > 24;
    if (commit) {
      HapticFeedback.mediumImpact();
      widget.onToggleDone!();
    }
    _from = _dx;
    _settle.duration = Motion.of(context, Motion.swipeSettle);
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final r = BorderRadius.circular(m.cardRadius);
    final progress = (_dx / (_width * commitFraction)).clamp(0.0, 1.0);
    final card = SurfaceCard(
      hovered: _hover,
      child: Stack(
        children: [
          InkWell(
            onTap: () {
              // Remember where the open came from so the page can grow out of
              // this card (container transform) and shrink back into it.
              OpenOrigin.last = globalRectOfContext(context);
              widget.onTap();
            },
            onLongPress: widget.onLongPress ?? () => openMenu(),
            onSecondaryTapUp: (d) => openMenu(d.globalPosition),
            hoverColor: Colors.transparent,
            child: widget.selected ? ColoredBox(color: colors.selected, child: widget.child) : widget.child,
          ),
          if (widget.done)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  key: const Key('doneBar'),
                  width: m.doneBar,
                  color: colors.success,
                ),
              ),
            ),
        ],
      ),
    );
    final actions = <CustomSemanticsAction, VoidCallback>{
      if (widget.onToggleDone != null)
        CustomSemanticsAction(label: widget.done ? widget.reopenLabel : widget.completeLabel): widget.onToggleDone!,
      const CustomSemanticsAction(label: '更多操作'): () => openMenu(),
    };
    return Semantics(
      label: widget.semanticLabel,
      customSemanticsActions: actions,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: LayoutBuilder(
          builder: (context, c) {
            _width = c.maxWidth.isFinite && c.maxWidth > 0 ? c.maxWidth : 1;
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: widget.onToggleDone == null ? null : _dragUpdate,
              onHorizontalDragEnd: widget.onToggleDone == null ? null : _dragEnd,
              child: Stack(
                children: [
                  // Swipe track: revealed behind the card as it slides.
                  if (_dx > 0)
                    Positioned.fill(
                      child: DecoratedBox(
                        key: const Key('swipeTrack'),
                        decoration: BoxDecoration(
                          borderRadius: r,
                          color: Color.lerp(colors.success.withValues(alpha: 0.25), colors.success, progress),
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.only(left: m.rowPadH + 4),
                            child: Opacity(
                              opacity: progress,
                              child: Icon(
                                widget.done ? AppIcons.undo : AppIcons.check,
                                color: Colors.white,
                                size: m.icon + 4,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Transform.translate(offset: Offset(_dx, 0), child: card),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Item row content on the shared grid: [padH][tile][gap][text…][trailing].
/// Text starts at padH + leadTile + leadGap on every row of every page.
class ItemRowContent extends StatelessWidget {
  const ItemRowContent({
    super.key,
    required this.lead,
    required this.title,
    this.secondary,
    this.titleTrailing = const [],
    this.trailing,
    this.twoLine = true,
  });

  final Widget lead;
  final Widget title;
  final Widget? secondary;
  final List<Widget> titleTrailing;
  final Widget? trailing;
  final bool twoLine;

  @override
  Widget build(BuildContext context) {
    final m = Metrics.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: secondary != null ? m.rowTwoLine : m.rowOneLine),
      child: Padding(
        padding: EdgeInsets.fromLTRB(m.rowPadH, m.rowPadV, trailing != null ? m.rowPadH / 3 : m.rowPadH, m.rowPadV),
        child: Row(
          children: [
            SizedBox(width: m.leadTile, height: m.leadTile, child: lead),
            SizedBox(width: m.leadGap),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: title),
                      ...titleTrailing,
                    ],
                  ),
                  ?secondary,
                ],
              ),
            ),
            if (trailing != null) ...[SizedBox(width: m.rowPadH / 3), SizedBox(width: m.trailing, child: trailing)],
          ],
        ),
      ),
    );
  }
}

/// Row type styles per platform: Fluent body / caption on desktop, M3 list
/// headline (bodyLarge) / supporting text (bodyMedium) on Android.
abstract final class RowText {
  static TextStyle title(BuildContext context) =>
      (Metrics.of(context) == Metrics.desktop
              ? const TypeStyle(14, 20, FontWeight.w500)
              : const TypeStyle(16, 24, FontWeight.w500))
          .style;

  static TextStyle secondary(BuildContext context) =>
      (Metrics.of(context) == Metrics.desktop ? AppText.caption : const TypeStyle(14, 20, FontWeight.w400)).style;
}


/// Row lead: a bare monochrome line glyph (M3 list leading icon 24dp, Fluent
/// list icon 20px), no container tile, like Microsoft To Do and Things.
/// Completed rows swap the type glyph for a success check in the same slot so
/// the text column never shifts.
class LeadIcon extends StatelessWidget {
  const LeadIcon({super.key, required this.icon, this.emoji, this.badge = false, this.done = false});

  final IconData icon;
  final String? emoji;

  /// Unread: a small accent dot on the glyph's top-right corner.
  final bool badge;

  /// Completed: swaps the type glyph for a clean success check mark.
  final bool done;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final glyph = done
        ? Icon(AppIcons.check, size: m == Metrics.desktop ? 18 : 22, color: colors.success)
        : emoji != null && emoji!.isNotEmpty
        ? Text(emoji!, style: TextStyle(fontSize: m.leadGlyph - 2, height: 1))
        : Icon(icon, size: m.leadGlyph, color: colors.text2);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        glyph,
        if (badge)
          Positioned(
            top: -3,
            right: -4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: cardFill(colors), width: 2),
              ),
              child: StatusDot(color: colors.accent, size: 8),
            ),
          ),
      ],
    );
  }
}
