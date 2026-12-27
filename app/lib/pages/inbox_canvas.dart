import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/ui.dart';

const _cardW = 244.0;
const _cardH = 176.0;

/// v0.8.5 Sticky-Note Board view upgraded for 120Hz: freeform draggable cards
/// over a quiet static dot-matrix board on wide screens, and a balanced 2-column
/// masonry-like card grid on mobile.
class InboxCanvas extends StatelessWidget {
  const InboxCanvas({
    super.key,
    required this.items,
    required this.sync,
    required this.wide,
    required this.onOpen,
    required this.onMore,
    this.bottomInset = Space.xl,
  });

  final List<Item> items;
  final SyncController? sync;
  final bool wide;
  final void Function(Item item) onOpen;
  final void Function(Item item, [Offset? at]) onMore;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    if (!wide) {
      return GridView.builder(
        key: const Key('inboxCanvasGrid'),
        padding: EdgeInsets.fromLTRB(PageInsets.mobile, Space.m, PageInsets.mobile, bottomInset),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: Space.m,
          crossAxisSpacing: Space.m,
          childAspectRatio: 1.05,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) => InboxCanvasCard(
          item: items[i],
          sync: sync,
          onOpen: () => onOpen(items[i]),
          onMore: ([at]) => onMore(items[i], at),
        ),
      );
    }
    return _FreeCanvas(
      items: items,
      sync: sync,
      bottomInset: bottomInset,
      onOpen: onOpen,
      onMore: onMore,
    );
  }
}

class _FreeCanvas extends StatefulWidget {
  const _FreeCanvas({
    required this.items,
    required this.sync,
    required this.bottomInset,
    required this.onOpen,
    required this.onMore,
  });

  final List<Item> items;
  final SyncController? sync;
  final double bottomInset;
  final void Function(Item item) onOpen;
  final void Function(Item item, [Offset? at]) onMore;

  @override
  State<_FreeCanvas> createState() => _FreeCanvasState();
}

class _FreeCanvasState extends State<_FreeCanvas> {
  final _positions = <String, Offset>{};
  String? _draggingId;

  Offset _place(Item item, int index, int columns) {
    final stored = _positions[item.id];
    if (stored != null) return stored;
    final col = index % columns;
    final row = index ~/ columns;
    final x = item.canvasX ?? (PageInsets.desktop + col * (_cardW + Space.l));
    final y = item.canvasY ?? (Space.l + row * (_cardH + Space.l));
    return Offset(x, y);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite ? constraints.maxWidth : 960.0;
        final availH = constraints.maxHeight.isFinite ? constraints.maxHeight : 640.0;
        final cols = math.max(2, ((availW - PageInsets.desktop * 2 + Space.l) / (_cardW + Space.l)).floor());
        var maxX = availW;
        var maxY = availH;
        final placed = <(Item, Offset)>[];
        for (var i = 0; i < widget.items.length; i++) {
          final item = widget.items[i];
          final pos = _place(item, i, cols);
          placed.add((item, pos));
          if (pos.dx + _cardW + PageInsets.desktop > maxX) maxX = pos.dx + _cardW + PageInsets.desktop;
          if (pos.dy + _cardH + widget.bottomInset > maxY) maxY = pos.dy + _cardH + widget.bottomInset;
        }
        // Render the actively dragged card on top of siblings.
        placed.sort((a, b) {
          final ad = a.$1.id == _draggingId ? 1 : 0;
          final bd = b.$1.id == _draggingId ? 1 : 0;
          return ad.compareTo(bd);
        });

        return CustomPaint(
          painter: _CanvasDotGridPainter(
            dotColor: colors.isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.06),
          ),
          child: SingleChildScrollView(
            key: const Key('inboxCanvasFree'),
            scrollDirection: Axis.vertical,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: maxX,
                height: maxY,
                child: Stack(
                  children: [
                    for (final (item, pos) in placed)
                      Positioned(
                        key: ValueKey('pos-${item.id}'),
                        left: pos.dx,
                        top: pos.dy,
                        width: _cardW,
                        height: _cardH,
                        child: _DraggableCard(
                          item: item,
                          sync: widget.sync,
                          dragging: _draggingId == item.id,
                          onOpen: () => widget.onOpen(item),
                          onMore: ([at]) => widget.onMore(item, at),
                          onMoveStart: () => setState(() => _draggingId = item.id),
                          onMoved: (delta) {
                            final next = (_positions[item.id] ?? pos) + delta;
                            final clamped = Offset(next.dx < Space.m ? Space.m : next.dx, next.dy < Space.s ? Space.s : next.dy);
                            setState(() => _positions[item.id] = clamped);
                          },
                          onMoveEnd: () {
                            final p = _positions[item.id] ?? pos;
                            setState(() => _draggingId = null);
                            widget.sync?.enqueueUpdate(item.id, payload: {
                              'canvas_x': p.dx,
                              'canvas_y': p.dy,
                            });
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Static Freeform/Craft-style dot matrix backdrop (no animation).
class _CanvasDotGridPainter extends CustomPainter {
  const _CanvasDotGridPainter({required this.dotColor});
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 24.0;
    final paint = Paint()..color = dotColor;
    for (double y = 12; y < size.height; y += step) {
      for (double x = 12; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CanvasDotGridPainter old) => old.dotColor != dotColor;
}

class _DraggableCard extends StatelessWidget {
  const _DraggableCard({
    required this.item,
    required this.sync,
    required this.dragging,
    required this.onOpen,
    required this.onMore,
    required this.onMoveStart,
    required this.onMoved,
    required this.onMoveEnd,
  });

  final Item item;
  final SyncController? sync;
  final bool dragging;
  final VoidCallback onOpen;
  final void Function([Offset? at]) onMore;
  final VoidCallback onMoveStart;
  final void Function(Offset delta) onMoved;
  final VoidCallback onMoveEnd;

  @override
  Widget build(BuildContext context) {
    final reduce = Motion.reduced(context);
    return MouseRegion(
      cursor: dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
      child: GestureDetector(
        onPanStart: (_) => onMoveStart(),
        onPanUpdate: (d) => onMoved(d.delta),
        onPanEnd: (_) => onMoveEnd(),
        onPanCancel: onMoveEnd,
        child: AnimatedScale(
          scale: dragging && !reduce ? 1.028 : 1.0,
          duration: reduce ? Duration.zero : Motion.hover,
          curve: MotionCurves.easyEase,
          child: InboxCanvasCard(
            item: item,
            sync: sync,
            elevatedDrag: dragging,
            onOpen: onOpen,
            onMore: onMore,
          ),
        ),
      ),
    );
  }
}

/// Tactile v0.8.5 StickyNoteCard without garish full-card color washes:
/// crisp paper card surface, monochrome type badge, 2-line title, 3-line body
/// preview, relative timestamp, and subtle status dot.
class InboxCanvasCard extends StatefulWidget {
  const InboxCanvasCard({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onMore,
    this.sync,
    this.elevatedDrag = false,
  });

  final Item item;
  final SyncController? sync;
  final bool elevatedDrag;
  final VoidCallback onOpen;
  final void Function([Offset? at]) onMore;

  @override
  State<InboxCanvasCard> createState() => _InboxCanvasCardState();
}

class _InboxCanvasCardState extends State<InboxCanvasCard> {
  bool _hover = false;

  String? _previewBody(Item item) {
    if (item.isFolder) return null;
    if (item.isFile) {
      final size = formatFileSize(item.fileSize);
      final ext = (item.fileName ?? '').split('.').last.toUpperCase();
      final parts = [if (ext.isNotEmpty && ext.length <= 5) ext, if (size.isNotEmpty) size];
      return parts.isEmpty ? null : parts.join(' · ');
    }
    final lines = item.bodyText
        .trim()
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && l != item.displayTitle.trim())
        .toList();
    if (lines.isEmpty) return null;
    return lines.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final colors = AppColors.ofContext(context);
    final unread = widget.sync?.itemAppearsUnread(item) ?? item.markedUnread;
    final pinned = isPinned(item);
    final urgent = item.priority == ItemPriority.urgent;
    final preview = _previewBody(item);
    final ts = item.updatedAt > item.createdAt ? item.updatedAt : item.createdAt;
    final when = ts > 0 ? relativeTime(DateTime.fromMillisecondsSinceEpoch(ts)) : '';
    final tags = itemTags(item);
    final br = BorderRadius.circular(14);
    final borderColor = widget.elevatedDrag
        ? colors.accent
        : (_hover ? colors.accent.withValues(alpha: colors.isDark ? 0.38 : 0.26) : cardStroke(colors.isDark));

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: DecoratedBox(
          key: Key('inboxCanvasCard-${item.id}'),
          decoration: BoxDecoration(
            color: cardFill(colors),
            borderRadius: br,
            border: Border.all(color: borderColor, width: widget.elevatedDrag ? 1.5 : 1),
            boxShadow: widget.elevatedDrag
                ? floatingShadow(colors.isDark)
                : (_hover ? hoverShadow(colors.isDark) : cardShadow(colors.isDark)),
          ),
          child: ClipRRect(
            borderRadius: br,
            child: Stack(
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: widget.onOpen,
                    onLongPress: () => widget.onMore(),
                    onSecondaryTapUp: (d) => widget.onMore(d.globalPosition),
                    hoverColor: Colors.transparent,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.m + 2, Space.s + 2, Space.s + 2, Space.s + 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                item.done
                                    ? AppIcons.check
                                    : (item.isNoteLike
                                          ? (AppIcons.resolvePageIcon(item.payload['icon'] as String?) ??
                                                typeIcon(item.type))
                                          : typeIcon(item.type)),
                                size: 15,
                                color: item.done
                                    ? colors.success
                                    : (unread || pinned ? colors.accentFill : colors.text3),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  typeLabel(item.type),
                                  style: AppText.caption.style.copyWith(color: colors.text3, fontSize: 11.5),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (pinned && !item.done) ...[
                                Icon(AppIcons.pin, size: 12, color: colors.accentFill),
                                const SizedBox(width: 4),
                              ],
                              if (urgent && !item.done) ...[
                                StatusDot(color: colors.danger, size: 6),
                                const SizedBox(width: 4),
                              ] else if (unread && !item.done) ...[
                                StatusDot(color: colors.accentFill, size: 6),
                                const SizedBox(width: 4),
                              ],
                              SizedBox(
                                width: 26,
                                height: 26,
                                child: IconButton(
                                  key: Key('inboxCanvasMore-${item.id}'),
                                  padding: EdgeInsets.zero,
                                  iconSize: 16,
                                  tooltip: '更多操作',
                                  onPressed: () => widget.onMore(),
                                  icon: Icon(AppIcons.more, color: colors.text3),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: Space.xs),
                          Text(
                            item.displayTitle,
                            maxLines: preview == null ? 3 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong.style.copyWith(
                              color: item.done ? colors.text3 : colors.text,
                              fontSize: 14,
                              height: 1.32,
                              decoration: item.done ? TextDecoration.lineThrough : null,
                              decorationColor: colors.text3,
                            ),
                          ),
                          if (preview != null) ...[
                            const SizedBox(height: 4),
                            Expanded(
                              child: Text(
                                preview,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.style.copyWith(
                                  color: colors.text2,
                                  fontSize: 12.5,
                                  height: 1.38,
                                ),
                              ),
                            ),
                          ] else
                            const Spacer(),
                          Row(
                            children: [
                              if (when.isNotEmpty)
                                Text(
                                  when,
                                  style: AppText.caption.style.copyWith(color: colors.text3, fontSize: 11),
                                ),
                              const Spacer(),
                              if (item.pending || item.conflict)
                                Text(
                                  [if (item.conflict) '冲突', if (item.pending) '待同步'].join(' · '),
                                  style: AppText.caption.style.copyWith(
                                    color: item.conflict ? colors.danger : colors.text3,
                                    fontSize: 11,
                                  ),
                                )
                              else if (tags.isNotEmpty)
                                Text(
                                  '#${tags.first}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.caption.style.copyWith(color: colors.text3, fontSize: 11),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (item.done)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(child: Container(width: 3, color: colors.success)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
