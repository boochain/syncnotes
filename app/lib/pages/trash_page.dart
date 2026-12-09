import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../sync/backup.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/confirm_card.dart';
import '../widgets/overlay_card.dart';
import '../widgets/shell_shortcuts.dart';
import '../widgets/stage.dart';
import '../widgets/ui.dart';
import '../widgets/wallpaper.dart';

void showTrashUndoBar(BuildContext context, SyncController sync, Iterable<String> ids) {
  final list = ids.toList();
  if (list.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      key: const Key('trashUndoBar'),
      content: Text(list.length == 1 ? '已移入回收站' : '已将 ${list.length} 项移入回收站'),
      action: SnackBarAction(key: const Key('trashUndoAction'), label: '撤销', onPressed: () => sync.restoreItems(list)),
    ),
  );
}

class TrashPage extends StatefulWidget {
  const TrashPage({super.key});

  @override
  State<TrashPage> createState() => TrashPageState();
}

class TrashPageState extends State<TrashPage> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _selected = <String>{};
  bool _selecting = false;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool handleBack() {
    if (_selecting || _selected.isNotEmpty) {
      setState(() {
        _selecting = false;
        _selected.clear();
      });
      return true;
    }
    if (_search.text.isNotEmpty) {
      setState(() => _search.clear());
      return true;
    }
    if (_searchFocus.hasFocus) {
      _searchFocus.unfocus();
      return true;
    }
    return false;
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
        if (_selected.isEmpty) _selecting = false;
      } else {
        _selected.add(id);
        _selecting = true;
      }
    });
  }

  Future<void> _restore(SyncController sync, Iterable<String> ids, {Rect? anchor}) async {
    await sync.restoreItems(ids);
    if (!mounted) return;
    setState(() {
      _selected.removeAll(ids);
      if (_selected.isEmpty) _selecting = false;
    });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('已恢复')));
  }

  Future<void> _purge(SyncController sync, Iterable<String> ids, {Rect? anchor}) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    final ok = await showConfirmCard(
      context: context,
      anchor: anchor,
      title: '永久删除',
      body: list.length == 1 ? '将永久删除这项，并留下墓碑，之后不能再恢复。' : '将永久删除这 ${list.length} 项，并留下墓碑，之后不能再恢复。',
      confirmLabel: '永久删除',
      danger: true,
      confirmKey: 'trashPurgeConfirm',
    );
    if (!ok || !mounted) return;
    await sync.purgeItems(list);
    if (!mounted) return;
    setState(() {
      _selected.removeAll(list);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  Future<void> _empty(SyncController sync, {Rect? anchor}) async {
    final count = sync.trashItems().length;
    if (count == 0) return;
    final ok = await showConfirmCard(
      context: context,
      anchor: anchor,
      title: '清空回收站',
      body: '将永久删除回收站中的 $count 项，并留下墓碑，之后不能再恢复。',
      confirmLabel: '清空',
      danger: true,
      confirmKey: 'trashEmptyConfirm',
    );
    if (!ok || !mounted) return;
    await sync.emptyTrash();
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selecting = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sync = AppScope.maybeOf(context);
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final items = selectTrashItems(items: sync?.items.values ?? const [], query: _search.text);
    final days = sync?.trashRetentionDays ?? 30;
    final gutter = wide ? PageInsets.desktop : PageInsets.mobile;
    final retention = days == 0 ? '服务端已关闭自动清理。条目会一直留在回收站，直到你永久删除。' : '服务端会保留 $days 天。到期后会写成墓碑并级联仍在回收站的子项，旧编号不能再恢复。';

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): handleBack,
      if (sync != null && _selected.isNotEmpty)
        const SingleActivator(LogicalKeyboardKey.enter): () => _restore(sync, _selected),
      if (sync != null && _selected.isNotEmpty)
        const SingleActivator(LogicalKeyboardKey.delete): () => _purge(sync, List.of(_selected), anchor: null),
      ...offWebKeyBindings(LogicalKeyboardKey.keyF, () => _searchFocus.requestFocus()),
      if (items.isNotEmpty)
        ...offWebKeyBindings(LogicalKeyboardKey.keyA, () {
          setState(() {
            _selecting = true;
            _selected
              ..clear()
              ..addAll(items.map((i) => i.id));
          });
        }),
    };

    return CallbackShortcuts(
      bindings: {for (final e in shortcuts.entries) e.key: e.value},
      child: Focus(
        autofocus: true,
        child: PageFrame(
          pageKey: const Key('pageTrash'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: wide ? '回收站' : '',
                compact: !wide,
                subtitle: Text(retention, key: const Key('trashRetention')),
                actions: [if (wide) SizedBox(width: 280, child: _searchField())],
                bottom: wide ? null : _searchField(),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.m),
                child: _toolbar(context, sync, items, wide),
              ),
              Expanded(
                child: items.isEmpty
                    ? EmptyState(
                        key: const Key('trashEmpty'),
                        icon: _search.text.trim().isEmpty ? Icons.delete_outline_rounded : Icons.search_off_rounded,
                        title: _search.text.trim().isEmpty ? '回收站是空的' : '没有匹配的条目',
                        message: _search.text.trim().isEmpty ? '删除的内容会先放在这里，可以随时恢复。' : '换个关键词再试试。',
                        tint: 'folder',
                      )
                    : ListView.builder(
                        key: const Key('trashList'),
                        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.xl),
                        itemCount: items.length,
                        itemBuilder: (context, i) => _row(context, sync, items[i], wide),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      key: const Key('trashSearch'),
      controller: _search,
      focusNode: _searchFocus,
      decoration: InputDecoration(
        hintText: '搜索已删除的条目…',
        prefixIcon: const Icon(Icons.search, size: 18),
        isDense: true,
        fillColor: cardFill(AppColors.ofContext(context), wallpaper: WallpaperScope.of(context)),
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _toolbar(BuildContext context, SyncController? sync, List<Item> items, bool wide) {
    if (sync == null) return const SizedBox.shrink();
    final colors = AppColors.ofContext(context);
    final selected = _selected.isNotEmpty;
    return Wrap(
      spacing: Space.s,
      runSpacing: Space.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (selected)
          Text('已选 ${_selected.length} 项', style: AppText.bodyStrong.style.copyWith(color: colors.accent))
        else
          Text('${items.length} 项', style: AppText.caption.style.copyWith(color: colors.text2)),
        if (selected) ...[
          FilledButton(
            key: const Key('trashRestoreSelected'),
            onPressed: () => _restore(sync, List.of(_selected), anchor: globalRectOf(context)),
            child: const Text('恢复'),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: colors.danger),
            key: const Key('trashPurgeSelected'),
            onPressed: () => _purge(sync, List.of(_selected), anchor: globalRectOf(context)),
            child: const Text('永久删除'),
          ),
          TextButton(
            key: const Key('trashClearSelection'),
            onPressed: () => setState(() {
              _selected.clear();
              _selecting = false;
            }),
            child: const Text('取消选择'),
          ),
        ] else ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_sweep_outlined, size: 16),
            style: OutlinedButton.styleFrom(foregroundColor: colors.danger),
            key: const Key('trashEmptyButton'),
            onPressed: items.isEmpty ? null : () => _empty(sync, anchor: globalRectOf(context)),
            label: const Text('清空回收站'),
          ),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, SyncController? sync, Item item, bool wide) {
    final colors = AppColors.ofContext(context);
    final checked = _selected.contains(item.id);
    final when = _formatTime(item.updatedAt != 0 ? item.updatedAt : item.createdAt);
    final subtitle = [typeLabel(item.type), if (when.isNotEmpty) '删除于 $when', if (item.pending) '待同步'].join(' · ');
    final kind = switch (item.type) {
      'note' => 'note',
      'page' => 'page',
      'file' => 'file',
      'folder' => 'folder',
      'task' => 'task',
      'event' || 'calendar' => 'calendar',
      _ => 'message',
    };
    // Each deleted item is its own content-layer card (inbox pattern).
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: SurfaceCard(
        child: ListTile(
          key: Key('trashItem-${item.id}'),
          mouseCursor: SystemMouseCursors.click,
          selected: checked,
          selectedTileColor: colors.accentContainer.withValues(alpha: 0.7),
          contentPadding: const EdgeInsets.only(left: Space.xs, right: Space.m),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(key: Key('trashCheck-${item.id}'), value: checked, onChanged: (_) => _toggle(item.id)),
              TintedIconTile(icon: typeIcon(item.type), tint: CategoryTint.of(kind, colors), size: 32),
            ],
          ),
          title: Text(
            item.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.style.copyWith(color: colors.text),
          ),
          subtitle: Text(subtitle, style: AppText.caption.style.copyWith(color: colors.text3)),
          trailing: wide
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      key: Key('trashRestore-${item.id}'),
                      onPressed: sync == null ? null : () => _restore(sync, [item.id], anchor: globalRectOf(context)),
                      child: const Text('恢复'),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: colors.danger),
                      key: Key('trashPurge-${item.id}'),
                      onPressed: sync == null ? null : () => _purge(sync, [item.id], anchor: globalRectOf(context)),
                      child: const Text('永久删除'),
                    ),
                  ],
                )
              : IconButton(
                  key: Key('trashRestore-${item.id}'),
                  tooltip: '恢复',
                  icon: const Icon(Icons.restore),
                  onPressed: sync == null ? null : () => _restore(sync, [item.id], anchor: globalRectOf(context)),
                ),
          onTap: () {
            if (_selecting || wide) {
              _toggle(item.id);
            } else {
              setState(() {
                _selecting = true;
                _selected.add(item.id);
              });
            }
          },
          onLongPress: () => _toggle(item.id),
        ),
      ),
    );
  }

  String _formatTime(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
