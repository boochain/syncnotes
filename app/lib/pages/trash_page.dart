import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../l10n/strings.dart';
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
      persist: false,
      duration: const Duration(seconds: 4),
      content: Text(
        list.length == 1
            ? context.t('已移入回收站', 'Moved to Trash')
            : context.t('已将 ${list.length} 项移入回收站', 'Moved ${list.length} items to Trash'),
      ),
      action: SnackBarAction(
        key: const Key('trashUndoAction'),
        label: context.t('撤销', 'Undo'),
        onPressed: () => sync.restoreItems(list),
      ),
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
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.t('已恢复', 'Restored'))),
    );
  }

  Future<void> _purge(SyncController sync, Iterable<String> ids, {Rect? anchor}) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    final ok = await showConfirmCard(
      context: context,
      anchor: anchor,
      title: context.t('永久删除', 'Delete permanently'),
      body: list.length == 1
          ? context.t('将永久删除这项，并留下墓碑，之后不能再恢复。', 'Permanently delete this item? This cannot be undone.')
          : context.t('将永久删除这 ${list.length} 项，并留下墓碑，之后不能再恢复。', 'Permanently delete these ${list.length} items? This cannot be undone.'),
      confirmLabel: context.t('永久删除', 'Delete'),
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
      title: context.t('清空回收站', 'Empty Trash'),
      body: context.t('将永久删除回收站中的 $count 项，并留下墓碑，之后不能再恢复。', 'Permanently delete all $count items in Trash? This cannot be undone.'),
      confirmLabel: context.t('清空', 'Empty Trash'),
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
    final statusLine = context.isEn
        ? '${items.length} items · ${days == 0 ? 'Never auto-purged' : 'Kept $days days'}'
        : '${items.length} 项 · ${days == 0 ? '不自动清理' : '保留 $days 天'}';
    final retention = days == 0
        ? context.t('服务端已关闭自动清理。条目会一直留在回收站，直到你永久删除。', 'Auto-purge is disabled on the server. Items stay in Trash until you delete them.')
        : context.t('服务端会保留 $days 天。到期后会写成墓碑并级联仍在回收站的子项，旧编号不能再恢复。', 'Items are kept for $days days on the server before permanent deletion.');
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
                      title: context.t('回收站', 'Trash'),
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
                              title: _search.text.trim().isEmpty
                                  ? context.t('回收站是空的', 'Trash is empty')
                                  : context.t('没有匹配的条目', 'No matching items'),
                              message: _search.text.trim().isEmpty
                                  ? context.t('删除的内容会先放在这里，可以随时恢复。', 'Deleted items stay here so you can restore them anytime.')
                                  : context.t('换个关键词再试试。', 'Try another keyword.'),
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
    return SizedBox(
      height: Sizes.input,
      child: TextField(
        key: const Key('trashSearch'),
        controller: _search,
        focusNode: _searchFocus,
        style: AppText.body.style.copyWith(color: AppColors.ofContext(context).text, fontSize: 13.5),
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: context.t('搜索已删除的条目…', 'Search deleted items…'),
          prefixIcon: Icon(AppIcons.search, size: 16),
          prefixIconConstraints: const BoxConstraints.tightFor(width: 34, height: Sizes.input),
          contentPadding: const EdgeInsets.only(right: Space.m),
          isDense: true,
          fillColor: paneFill(context, AppColors.ofContext(context)),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  List<Widget> _headerControls(BuildContext context, SyncController? sync, List<Item> items, bool searchOpen) {
    if (sync == null) return const [];
    final colors = AppColors.ofContext(context);
    if (_selecting || _selected.isNotEmpty) {
      return [
        Text(
          context.t('已选 ${_selected.length} 项', '${_selected.length} selected'),
          style: AppText.bodyStrong.style.copyWith(color: colors.accent),
        ),
        Builder(
          builder: (btnCtx) => FilledButton(
            key: const Key('trashRestoreSelected'),
            onPressed: _selected.isEmpty ? null : () => _restore(sync, List.of(_selected), anchor: globalRectOf(btnCtx)),
            child: Text(context.t('恢复', 'Restore')),
          ),
        ),
        Builder(
          builder: (btnCtx) => TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.danger),
            key: const Key('trashPurgeSelected'),
            onPressed: _selected.isEmpty ? null : () => _purge(sync, List.of(_selected), anchor: globalRectOf(btnCtx)),
            child: Text(context.t('永久删除', 'Delete')),
          ),
        ),
        TextButton(
          key: const Key('trashClearSelection'),
          onPressed: () => setState(() {
            _selected.clear();
            _selecting = false;
          }),
          child: Text(context.t('取消', 'Cancel')),
        ),
      ];
    }
    return [
      RoundIconButton(
        buttonKey: const Key('trashSearchToggle'),
        icon: AppIcons.search,
        tooltip: context.t('搜索（Ctrl F）', 'Search (Ctrl+F)'),
        active: searchOpen,
        onTap: searchOpen ? _closeSearch : _openSearch,
      ),
      RoundIconButton(
        buttonKey: const Key('trashSelectToggle'),
        icon: AppIcons.selectMode,
        tooltip: context.t('选择', 'Select'),
        onTap: items.isEmpty ? null : () => setState(() => _selecting = true),
      ),
      Builder(
        builder: (btnContext) => RoundIconButton(
          buttonKey: const Key('trashEmptyButton'),
          icon: AppIcons.emptyTrash,
          tooltip: context.t('清空回收站', 'Empty Trash'),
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
        label: context.t('恢复', 'Restore'),
        icon: AppIcons.restore,
        onSelected: () => _restore(sync, [item.id], anchor: globalRectOf(context)),
      ),
      ItemMenuEntry(
        key: 'trashPurge-${item.id}',
        label: context.t('永久删除', 'Delete permanently'),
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
    final secondaryText = [typeLabel(item.type), if (item.pending) context.t('待同步', 'Pending sync')].join(' · ');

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
                                  tooltip: tr('恢复', 'Restore'),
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
                                  tooltip: tr('更多操作', 'More actions'),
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
