import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../sync/backup.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/confirm_card.dart';
import '../widgets/item_card.dart';
import '../widgets/overlay_card.dart';
import '../widgets/shell_shortcuts.dart';
import '../widgets/stage.dart';
import '../widgets/ui.dart';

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
  bool _searchOpen = false;

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }

  void _closeSearch() {
    _search.clear();
    setState(() => _searchOpen = false);
  }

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
    if (_searchOpen || _search.text.isNotEmpty) {
      _closeSearch();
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
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final items = selectTrashItems(items: sync?.items.values ?? const [], query: _search.text);
    final days = sync?.trashRetentionDays ?? 30;
    final gutter = wide ? PageInsets.desktop : PageInsets.mobile;
    final statusLine = '${items.length} 项 · ${days == 0 ? '不自动清理' : '保留 $days 天'}';
    final retention = days == 0 ? '服务端已关闭自动清理。条目会一直留在回收站，直到你永久删除。' : '服务端会保留 $days 天。到期后会写成墓碑并级联仍在回收站的子项，旧编号不能再恢复。';
    final searchOpen = _searchOpen || _search.text.isNotEmpty;

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): handleBack,
      if (sync != null && _selected.isNotEmpty)
        const SingleActivator(LogicalKeyboardKey.enter): () => _restore(sync, _selected),
      if (sync != null && _selected.isNotEmpty)
        const SingleActivator(LogicalKeyboardKey.delete): () => _purge(sync, List.of(_selected), anchor: null),
      ...offWebKeyBindings(LogicalKeyboardKey.keyF, _openSearch),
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

    final footer = Padding(
      padding: const EdgeInsets.only(top: Space.m, bottom: Space.s),
      child: Text(
        retention,
        key: const Key('trashRetention'),
        textAlign: TextAlign.center,
        style: AppText.caption.style.copyWith(color: colors.text3),
      ),
    );

    return CallbackShortcuts(
      bindings: {for (final e in shortcuts.entries) e.key: e.value},
      child: Focus(
        autofocus: true,
        child: PageFrame(
          pageKey: const Key('pageTrash'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, wide ? Space.l + 2 : Space.xs + 2, gutter, Space.m),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: LayoutMax.systemPage),
                    child: CenteredHeader(
                      title: '回收站',
                      showTitle: wide,
                      status: Text(statusLine, maxLines: 1, overflow: TextOverflow.ellipsis),
                      controls: _headerControls(context, sync, items, searchOpen),
                      below: [
                        if (searchOpen) ...[
                          const SizedBox(height: Space.s + 2),
                          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: _searchField()),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Column(
                        children: [
                          Expanded(
                            child: EmptyState(
                              key: const Key('trashEmpty'),
                              icon: _search.text.trim().isEmpty
                                  ? AppIcons.trash()
                                  : AppIcons.search,
                              title: _search.text.trim().isEmpty ? '回收站是空的' : '没有匹配的条目',
                              message: _search.text.trim().isEmpty ? '删除的内容会先放在这里，可以随时恢复。' : '换个关键词再试试。',
                              tint: 'folder',
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.l),
                            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: footer),
                          ),
                        ],
                      )
                    : ListView(
                        key: const Key('trashList'),
                        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Space.xl),
                        children: [
                          Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 760),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final item in items) _row(context, sync, item, wide),
                                  footer,
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchField() {
    final m = Metrics.of(context);
    return TextField(
      key: const Key('trashSearch'),
      controller: _search,
      focusNode: _searchFocus,
      decoration: InputDecoration(
        hintText: '搜索已删除的条目…',
        prefixIcon: Icon(AppIcons.search, size: m.icon),
        prefixIconConstraints: BoxConstraints(minWidth: m.control, minHeight: m.control),
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
        isDense: true,
        fillColor: paneFill(context, AppColors.ofContext(context)),
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  List<Widget> _headerControls(BuildContext context, SyncController? sync, List<Item> items, bool searchOpen) {
    if (sync == null) return const [];
    final colors = AppColors.ofContext(context);
    if (_selecting || _selected.isNotEmpty) {
      return [
        Text('已选 ${_selected.length} 项', style: AppText.bodyStrong.style.copyWith(color: colors.accent)),
        FilledButton(
          key: const Key('trashRestoreSelected'),
          onPressed: _selected.isEmpty ? null : () => _restore(sync, List.of(_selected), anchor: globalRectOf(context)),
          child: const Text('恢复'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: colors.danger),
          key: const Key('trashPurgeSelected'),
          onPressed: _selected.isEmpty ? null : () => _purge(sync, List.of(_selected), anchor: globalRectOf(context)),
          child: const Text('永久删除'),
        ),
        TextButton(
          key: const Key('trashClearSelection'),
          onPressed: () => setState(() {
            _selected.clear();
            _selecting = false;
          }),
          child: const Text('取消'),
        ),
      ];
    }
    return [
      RoundIconButton(
        buttonKey: const Key('trashSearchToggle'),
        icon: AppIcons.search,
        tooltip: '搜索（Ctrl F）',
        active: searchOpen,
        onTap: searchOpen ? _closeSearch : _openSearch,
      ),
      RoundIconButton(
        buttonKey: const Key('trashSelectToggle'),
        icon: AppIcons.selectMode,
        tooltip: '选择',
        onTap: items.isEmpty ? null : () => setState(() => _selecting = true),
      ),
      Builder(
        builder: (btnContext) => RoundIconButton(
          buttonKey: const Key('trashEmptyButton'),
          icon: AppIcons.emptyTrash,
          tooltip: '清空回收站',
          onTap: items.isEmpty ? null : () => _empty(sync, anchor: globalRectOf(btnContext)),
        ),
      ),
    ];
  }

  List<ItemMenuEntry> _itemMenu(BuildContext context, SyncController? sync, Item item) {
    if (sync == null) return const [];
    return [
      ItemMenuEntry(
        key: 'trashRestore-${item.id}',
        label: '恢复',
        icon: AppIcons.restore,
        onSelected: () => _restore(sync, [item.id], anchor: globalRectOf(context)),
      ),
      ItemMenuEntry(
        key: 'trashPurge-${item.id}',
        label: '永久删除',
        icon: AppIcons.deleteForever,
        danger: true,
        group: 1,
        onSelected: () => _purge(sync, [item.id], anchor: globalRectOf(context)),
      ),
    ];
  }

  Widget _row(BuildContext context, SyncController? sync, Item item, bool wide) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final checked = _selected.contains(item.id);
    final ts = item.updatedAt != 0 ? item.updatedAt : item.createdAt;
    final when = ts > 0 ? relativeTime(DateTime.fromMillisecondsSinceEpoch(ts)) : '';
    final secondaryText = [typeLabel(item.type), if (item.pending) '待同步'].join(' · ');

    Widget buildContent(BuildContext rowCtx, bool hovered) {
      final Widget? trailingMeta = when.isEmpty && !hoverCapable
          ? null
          : !hoverCapable || _selecting
          ? (when.isEmpty
                ? null
                : Text(when, style: AppText.caption.style.copyWith(color: colors.text3)))
          : Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerRight,
              children: [
                AnimatedOpacity(
                  opacity: hovered ? 0 : 1,
                  duration: Motion.of(rowCtx, Motion.hover),
                  child: when.isEmpty
                      ? const SizedBox(width: 20, height: 20)
                      : Text(when, style: AppText.caption.style.copyWith(color: colors.text3)),
                ),
                  Positioned.fill(
                    child: OverflowBox(
                      alignment: Alignment.centerRight,
                      minWidth: 0,
                      maxWidth: (m.trailing - 4) * 2 + 4,
                      maxHeight: m.trailing - 4,
                      child: IgnorePointer(
                        ignoring: !hovered,
                        child: AnimatedOpacity(
                          opacity: hovered ? 1 : 0,
                          duration: Motion.of(rowCtx, Motion.hover),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (sync != null)
                                IconButton(
                                  tooltip: '恢复',
                                  icon: Icon(AppIcons.restore, size: m.icon + 2, color: colors.accentFill),
                                  style: IconButton.styleFrom(
                                    minimumSize: Size.square(m.trailing - 4),
                                    fixedSize: Size.square(m.trailing - 4),
                                    padding: EdgeInsets.zero,
                                    backgroundColor: cardFill(colors),
                                  ),
                                  onPressed: () => _restore(sync, [item.id], anchor: globalRectOf(rowCtx)),
                                ),
                              Builder(
                                builder: (btnCtx) => IconButton(
                                  key: Key('trashMore-${item.id}'),
                                  tooltip: '更多操作',
                                  icon: Icon(AppIcons.more, size: m.icon + 3),
                                  style: IconButton.styleFrom(
                                    minimumSize: Size.square(m.trailing - 4),
                                    fixedSize: Size.square(m.trailing - 4),
                                    padding: EdgeInsets.zero,
                                    backgroundColor: cardFill(colors),
                                  ),
                                  onPressed: () {
                                    final r = globalRectOfContext(btnCtx);
                                    showItemMenu(
                                      rowCtx,
                                      entries: _itemMenu(rowCtx, sync, item),
                                      position: r?.bottomLeft,
                                      title: item.displayTitle,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );

      return ItemRowContent(
        lead: _selecting
            ? Center(
                child: Icon(
                  checked ? AppIcons.checkCircle : AppIcons.circle,
                  key: Key('trashCheck-${item.id}'),
                  size: m.leadGlyph,
                  color: checked ? colors.accent : colors.text3,
                ),
              )
            : LeadIcon(icon: typeIcon(item.type)),
        title: Text(
          item.displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: RowText.title(context).copyWith(color: colors.text),
        ),
        titleTrailing: [
          if (trailingMeta != null) ...[const SizedBox(width: Space.s), trailingMeta],
        ],
        secondary: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            secondaryText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RowText.secondary(context).copyWith(color: colors.text2),
          ),
        ),
      );
    }

    // Each deleted item is its own content-layer card on the shared Metrics grid.
    return Padding(
      padding: EdgeInsets.only(bottom: m.cardGap),
      child: Builder(
        builder: (rowCtx) => ItemCard(
          key: Key('trashItem-${item.id}'),
          selected: checked,
          menuTitle: item.displayTitle,
          semanticLabel: item.displayTitle,
          menuEntries: () => _itemMenu(rowCtx, sync, item),
          onTap: () {
            if (_selecting) {
              _toggle(item.id);
            } else {
              showItemMenu(
                rowCtx,
                entries: _itemMenu(rowCtx, sync, item),
                position: globalRectOfContext(rowCtx)?.center,
                title: item.displayTitle,
              );
            }
          },
          onLongPress: () => _toggle(item.id),
          child: HoverReveal(builder: (c, hovered) => buildContent(c, hovered)),
        ),
      ),
    );
  }
}
