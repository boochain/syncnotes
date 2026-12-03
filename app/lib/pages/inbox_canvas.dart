import 'package:flutter/material.dart';

import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

const _cardW = 200.0;
const _cardH = 128.0;

/// Free-position canvas on a wide window; a compact grid on a narrow one.
class InboxCanvas extends StatelessWidget {
  const InboxCanvas({
    super.key,
    required this.items,
    required this.sync,
    required this.wide,
    required this.onOpen,
    required this.onMore,
  });

  final List<Item> items;
  final SyncController? sync;
  final bool wide;
  final void Function(Item item) onOpen;
  final void Function(Item item) onMore;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    if (!wide) {
      return GridView.builder(
        key: const Key('inboxCanvasGrid'),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: Space.s,
          crossAxisSpacing: Space.s,
          childAspectRatio: 1.2,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) => InboxCanvasCard(
          item: items[i],
          onOpen: () => onOpen(items[i]),
          onMore: () => onMore(items[i]),
        ),
      );
    }
    return _FreeCanvas(items: items, sync: sync, onOpen: onOpen, onMore: onMore);
  }
}

class _FreeCanvas extends StatefulWidget {
  const _FreeCanvas({required this.items, required this.sync, required this.onOpen, required this.onMore});
  final List<Item> items;
  final SyncController? sync;
  final void Function(Item item) onOpen;
  final void Function(Item item) onMore;

  @override
  State<_FreeCanvas> createState() => _FreeCanvasState();
}

class _FreeCanvasState extends State<_FreeCanvas> {
  final _positions = <String, Offset>{};

  Offset _place(Item item, int index) {
    final stored = _positions[item.id];
    if (stored != null) return stored;
    final x = item.canvasX ?? ((index % 3) * (_cardW + Space.m));
    final y = item.canvasY ?? ((index ~/ 3) * (_cardH + Space.m));
    return Offset(x, y);
  }

  @override
  Widget build(BuildContext context) {
    var maxX = 600.0;
    var maxY = 400.0;
    final placed = <(Item, Offset)>[];
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      final pos = _place(item, i);
      placed.add((item, pos));
      if (pos.dx + _cardW > maxX) maxX = pos.dx + _cardW + Space.l;
      if (pos.dy + _cardH > maxY) maxY = pos.dy + _cardH + Space.l;
    }
    return SingleChildScrollView(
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
                  left: pos.dx,
                  top: pos.dy,
                  width: _cardW,
                  height: _cardH,
                  child: _DraggableCard(
                    item: item,
                    onOpen: () => widget.onOpen(item),
                    onMore: () => widget.onMore(item),
                    onMoved: (delta) {
                      final next = (_positions[item.id] ?? pos) + delta;
                      final clamped = Offset(next.dx < 0 ? 0 : next.dx, next.dy < 0 ? 0 : next.dy);
                      setState(() => _positions[item.id] = clamped);
                    },
                    onMoveEnd: () {
                      final p = _positions[item.id] ?? pos;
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
    );
  }
}

class _DraggableCard extends StatelessWidget {
  const _DraggableCard({
    required this.item,
    required this.onOpen,
    required this.onMore,
    required this.onMoved,
    required this.onMoveEnd,
  });

  final Item item;
  final VoidCallback onOpen;
  final VoidCallback onMore;
  final void Function(Offset delta) onMoved;
  final VoidCallback onMoveEnd;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanUpdate: (d) => onMoved(d.delta),
      onPanEnd: (_) => onMoveEnd(),
      child: InboxCanvasCard(item: item, onOpen: onOpen, onMore: onMore),
    );
  }
}

class InboxCanvasCard extends StatelessWidget {
  const InboxCanvasCard({super.key, required this.item, required this.onOpen, required this.onMore});

  final Item item;
  final VoidCallback onOpen;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final tint = priorityColor(item.priority, colors);
    return Material(
      key: Key('inboxCanvasCard-${item.id}'),
      color: colors.elevated,
      elevation: Elevation.level1,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.small),
        side: BorderSide(color: tint.withValues(alpha: 0.7), width: 2),
      ),
      child: InkWell(
        onTap: onOpen,
        onLongPress: onMore,
        onSecondaryTap: onMore,
        borderRadius: BorderRadius.circular(Radii.small),
        child: Padding(
          padding: const EdgeInsets.all(Space.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(typeIcon(item.type), size: 16, color: colors.text2),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      typeLabel(item.type),
                      style: AppText.caption.style.copyWith(color: colors.text3),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    key: Key('inboxCanvasMore-${item.id}'),
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: onMore,
                    icon: const Icon(Icons.more_horiz),
                  ),
                ],
              ),
              Expanded(
                child: Text(
                  item.displayTitle,
                  style: AppText.body.style.copyWith(
                    color: colors.text,
                    decoration: item.done ? TextDecoration.lineThrough : null,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (item.pending || item.conflict)
                Text(
                  [if (item.pending) '待同步', if (item.conflict) '冲突副本'].join(' · '),
                  style: AppText.caption.style.copyWith(color: colors.text3),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
