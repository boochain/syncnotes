import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'ui.dart';

/// One action in an item's menu. Feeds right-click context menus, long-press
/// sheets, and overflow menus across mouse, touch, keyboard and screen readers.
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
  final int group;
  final bool overflow;
  final VoidCallback onSelected;
}

/// Desktop / web: compact floating context menu at [position].
/// Touch: M3 modal bottom sheet.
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
      label: tr('更多…', 'More…'),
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
        title: tr('更多操作', 'More actions'),
      );
      return;
    }
    chosen.onSelected();
    return;
  }

  final chosen = await showModalBottomSheet<ItemMenuEntry>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    sheetAnimationStyle: AnimationStyle(
      duration: Motion.of(context, Motion.dialogEnter),
      reverseDuration: Motion.of(context, Motion.dialogExit),
    ),
    builder: (sheetCtx) {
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
            onTap: () => Navigator.pop(sheetCtx, e),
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
      final screenH = MediaQuery.sizeOf(sheetCtx).height;
      final bottomInset = MediaQuery.paddingOf(sheetCtx).bottom;
      final estH = (title != null ? 44.0 : 12.0) + rows.length * Metrics.mobile.rowOneLine + bottomInset + 64.0;
      final initialFraction = screenH > 0 ? (estH / screenH).clamp(0.32, 0.72) : 0.55;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: initialFraction,
        minChildSize: 0.25,
        maxChildSize: 0.92,
        builder: (ctx, scrollController) => ListView(
          controller: scrollController,
          padding: EdgeInsets.only(bottom: bottomInset + Space.m),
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
      );
    },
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
      title: tr('更多操作', 'More actions'),
    );
    return;
  }
  chosen.onSelected();
}

/// Global rect of the card a page was last opened from, consumed by [OpenFromOrigin].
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
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: iconSize,
          child: entry.icon == null
              ? null
              : Icon(entry.icon, size: iconSize, color: entry.danger ? colors.danger : colors.text2),
        ),
        SizedBox(width: iconSize > 20 ? Space.l : Space.m),
        Expanded(
          child: OpticalText(
            entry.label,
            style: AppText.body.buttonStyle.copyWith(
              color: fg,
              fontSize: iconSize > 20 ? 15 : 13.5,
            ),
          ),
        ),
        if (submenu) Icon(AppIcons.chevronRight, size: iconSize, color: colors.text3),
      ],
    );
  }
}

/// Content-layer item card with 120Hz velocity-preserving spring swipe snapback,
/// GPU-only press/hover feedback, and isolated repaint boundary.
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
    this.pinnedAccent = false,
    this.onToggleDone,
    this.completeLabel = '标为已完成',
    this.reopenLabel = '标为未完成',
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback onTap;
  final List<ItemMenuEntry> Function() menuEntries;
  final VoidCallback? onLongPress;
  final String? menuTitle;
  final bool done;
  final bool selected;
  final bool pinnedAccent;
  final VoidCallback? onToggleDone;
  final String completeLabel;
  final String reopenLabel;
  final String? semanticLabel;

  @override
  State<ItemCard> createState() => ItemCardState();
}

class ItemCardState extends State<ItemCard> with SingleTickerProviderStateMixin {
  static const commitFraction = 0.35;

  late final AnimationController _settle = AnimationController.unbounded(vsync: this);
  double _dx = 0;
  double _width = 1;
  bool _hover = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      final next = _settle.value.clamp(0.0, _width);
      if ((next - _dx).abs() > 0.05 || next == 0) {
        setState(() => _dx = next < 0.15 ? 0 : next);
      }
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
    final velocity = d.primaryVelocity ?? 0.0;
    final commit = _dx >= _width * commitFraction || (velocity > 900 && _dx > 24);
    if (commit) {
      HapticFeedback.mediumImpact();
      widget.onToggleDone!();
    }
    if (Motion.reduced(context) || _dx <= 0.5) {
      setState(() => _dx = 0);
      return;
    }
    _settle.animateWith(SpringSimulation(Springs.snappy, _dx, 0.0, velocity.clamp(-2400.0, 1200.0)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final r = BorderRadius.circular(m.cardRadius);
    final progress = (_dx / (_width * commitFraction)).clamp(0.0, 1.0);
    final reduce = Motion.reduced(context);

    final card = SurfaceCard(
      hovered: _hover,
      child: Stack(
        children: [
          InkWell(
            onTapDown: (_) {
              if (!_pressed) setState(() => _pressed = true);
            },
            onTapCancel: () {
              if (_pressed) setState(() => _pressed = false);
            },
            onTap: () {
              if (_pressed) setState(() => _pressed = false);
              OpenOrigin.last = globalRectOfContext(context);
              widget.onTap();
            },
            onLongPress: () {
              if (_pressed) setState(() => _pressed = false);
              (widget.onLongPress ?? () => openMenu())();
            },
            onSecondaryTapUp: (d) {
              if (_pressed) setState(() => _pressed = false);
              openMenu(d.globalPosition);
            },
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
            )
          else if (widget.pinnedAccent)
            Positioned(
              left: 0,
              top: 10,
              bottom: 10,
              child: IgnorePointer(
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: colors.accentFill.withValues(alpha: 0.75),
                    borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final actions = <CustomSemanticsAction, VoidCallback>{
      if (widget.onToggleDone != null)
        CustomSemanticsAction(
          label: widget.done
              ? (widget.reopenLabel == '标为未完成' ? tr('标为未完成', 'Mark incomplete') : widget.reopenLabel)
              : (widget.completeLabel == '标为已完成' ? tr('标为已完成', 'Mark complete') : widget.completeLabel),
        ): widget.onToggleDone!,
      CustomSemanticsAction(label: tr('更多操作', 'More actions')): () => openMenu(),
    };

    return RepaintBoundary(
      child: Semantics(
        label: widget.semanticLabel,
        customSemanticsActions: actions,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() {
            _hover = false;
            _pressed = false;
          }),
          child: LayoutBuilder(
            builder: (context, c) {
              _width = c.maxWidth.isFinite && c.maxWidth > 0 ? c.maxWidth : 1;
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: widget.onToggleDone == null ? null : _dragUpdate,
                onHorizontalDragEnd: widget.onToggleDone == null ? null : _dragEnd,
                child: Stack(
                  children: [
                    if (_dx > 0)
                      Positioned.fill(
                        child: DecoratedBox(
                          key: const Key('swipeTrack'),
                          decoration: BoxDecoration(
                            borderRadius: r,
                            color: Color.lerp(colors.success.withValues(alpha: 0.22), colors.success, progress),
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
                    Transform.translate(
                      offset: Offset(_dx, 0),
                      child: AnimatedScale(
                        scale: _pressed && !reduce ? 0.993 : 1.0,
                        duration: reduce ? Duration.zero : Motion.press,
                        curve: MotionCurves.easyEase,
                        child: card,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Shared row layout grid: [padH][leadTile][leadGap][text…][trailing].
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

abstract final class RowText {
  static TextStyle title(BuildContext context) =>
      (Metrics.of(context) == Metrics.desktop
              ? const TypeStyle(14.5, 20, FontWeight.w500)
              : const TypeStyle(16, 23, FontWeight.w500))
          .style;

  static TextStyle secondary(BuildContext context) =>
      (Metrics.of(context) == Metrics.desktop
              ? const TypeStyle(12.5, 18, FontWeight.w400)
              : const TypeStyle(14, 20, FontWeight.w400))
          .style;
}

/// Monochrome leading glyph with unread dot and completed check swap.
class LeadIcon extends StatelessWidget {
  const LeadIcon({super.key, required this.icon, this.emoji, this.badge = false, this.done = false, this.active = false});

  final IconData icon;
  final String? emoji;
  final bool badge;
  final bool done;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final resolvedIcon = AppIcons.resolvePageIcon(emoji) ?? icon;
    final glyph = done
        ? Icon(AppIcons.check, size: m == Metrics.desktop ? 18 : 22, color: colors.success)
        : Icon(resolvedIcon, size: m.leadGlyph, color: badge || active ? colors.accentFill : colors.text2);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        glyph,
        if (badge && !done)
          Positioned(
            top: -3,
            right: -4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: cardFill(colors), width: 2),
              ),
              child: StatusDot(color: colors.accentFill, size: 8),
            ),
          ),
      ],
    );
  }
}
