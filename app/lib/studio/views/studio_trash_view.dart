import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../sync/backup.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../widgets/ui.dart';
import '../studio_primitives.dart';
import '../studio_theme.dart';

/// Apple Notes / Linear-grade Recently Deleted workspace with search,
/// multi-select batch restore/purge, and frosted selection bar.
class StudioTrashView extends StatefulWidget {
  const StudioTrashView({super.key});

  @override
  State<StudioTrashView> createState() => StudioTrashViewState();
}

class StudioTrashViewState extends State<StudioTrashView> {
  final _searchCtl = TextEditingController();
  final _selected = <String>{};
  bool _selecting = false;

  bool handleBack() {
    if (!mounted || !_selecting) return false;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    return true;
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _restore(SyncController sync, Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    await sync.restoreItems(list);
    if (!mounted) return;
    setState(() {
      _selected.removeAll(list);
      if (_selected.isEmpty) _selecting = false;
    });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.t('已恢复 ${list.length} 项', 'Restored ${list.length} item(s)'))),
    );
  }

  Future<void> _purge(SyncController sync, Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    final ok = await showStudioConfirm(
      context: context,
      destructive: true,
      title: context.t('永久删除', 'Delete permanently'),
      message: context.t(
        '将永久删除选中的 ${list.length} 项内容，删除后无法恢复。',
        'Permanently delete ${list.length} item(s)? This cannot be undone.',
      ),
      confirmLabel: context.t('永久删除', 'Delete'),
    );
    if (!ok || !mounted) return;
    await sync.purgeItems(list);
    if (!mounted) return;
    setState(() {
      _selected.removeAll(list);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  Future<void> _empty(SyncController sync, int count) async {
    if (count == 0) return;
    final ok = await showStudioConfirm(
      context: context,
      destructive: true,
      title: context.t('清空回收站', 'Empty Trash'),
      message: context.t(
        '将永久删除回收站中的全部 $count 项内容，之后无法恢复。',
        'Permanently delete all $count items in Trash? This cannot be undone.',
      ),
      confirmLabel: context.t('清空', 'Empty'),
    );
    if (!ok || !mounted) return;
    await sync.emptyTrash();
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selecting = false;
    });
  }

  static IconData _iconFor(Item item) {
    if (item.isFolder) return CupertinoIcons.folder;
    if (item.isFile) return CupertinoIcons.doc;
    if (item.isNoteLike) return CupertinoIcons.doc_text;
    return CupertinoIcons.square_list;
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final sync = AppScope.maybeOf(context);
    final compact = StudioTokens.isCompact(context);
    final items = selectTrashItems(items: sync?.items.values ?? const [], query: _searchCtl.text);
    final visibleIds = {for (final i in items) i.id};
    final visibleSelected = _selected.where(visibleIds.contains).toList();
    final days = sync?.trashRetentionDays ?? 30;
    final retentionText = days == 0
        ? context.t('${items.length} 项 · 服务端不自动清理', '${items.length} items · Kept indefinitely')
        : context.t('${items.length} 项 · 保留 $days 天', '${items.length} items · Kept $days days');

    return Stack(
      key: const Key('studioPageTrash'),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact)
              StudioPaneHeader(
                title: context.t('回收站', 'Trash'),
                subtitle: retentionText,
                trailing: [
                  SizedBox(
                    width: 196,
                    child: StudioSearchInput(
                      controller: _searchCtl,
                      hint: context.t('搜索已删除内容…', 'Search Trash…'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (sync != null && items.isNotEmpty) ...[
                    StudioButton(
                      variant: StudioBtnVariant.outline,
                      height: 30,
                      label: _selecting ? context.t('完成', 'Done') : context.t('多选', 'Select'),
                      onPressed: () => setState(() {
                        _selecting = !_selecting;
                        if (!_selecting) _selected.clear();
                      }),
                    ),
                    StudioButton(
                      variant: StudioBtnVariant.danger,
                      height: 30,
                      label: context.t('清空', 'Empty'),
                      onPressed: () => unawaited(_empty(sync, items.length)),
                    ),
                  ],
                ],
              )
            else
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.divider))),
                child: Row(
                  children: [
                    Expanded(
                      child: StudioSearchInput(
                        controller: _searchCtl,
                        hint: context.t('搜索已删除内容…', 'Search Trash…'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    if (sync != null && items.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      StudioButton(
                        variant: StudioBtnVariant.outline,
                        height: 32,
                        label: _selecting ? context.t('完成', 'Done') : context.t('多选', 'Select'),
                        onPressed: () => setState(() {
                          _selecting = !_selecting;
                          if (!_selecting) _selected.clear();
                        }),
                      ),
                      const SizedBox(width: 6),
                      StudioButton(
                        variant: StudioBtnVariant.danger,
                        height: 32,
                        label: context.t('清空', 'Empty'),
                        onPressed: () => unawaited(_empty(sync, items.length)),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              child: items.isEmpty
                  ? StudioEmpty(
                      icon: CupertinoIcons.trash,
                      title: context.t('回收站是空的', 'Trash is empty'),
                      subtitle: context.t(
                        '删除的笔记、待办、日程和文件会先保存在这里，随时可以恢复。',
                        'Deleted notes, tasks, events, and files stay here until permanently removed.',
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 12 : 24,
                        12,
                        compact ? 12 : 24,
                        compact ? 110 : 88,
                      ),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: p.divider),
                      itemBuilder: (ctx, i) {
                        final item = items[i];
                        final checked = _selected.contains(item.id);
                        return InkWell(
                          onTap: _selecting
                              ? () => setState(() {
                                  if (!_selected.remove(item.id)) _selected.add(item.id);
                                })
                              : null,
                          hoverColor: p.hover,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                            child: Row(
                              children: [
                                if (_selecting) ...[
                                  StudioCheckbox(
                                    checked: checked,
                                    onTap: () => setState(() {
                                      if (!_selected.remove(item.id)) _selected.add(item.id);
                                    }),
                                  ),
                                  const SizedBox(width: 6),
                                ] else ...[
                                  Icon(_iconFor(item), size: 16, color: p.ink3),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.displayTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${typeLabel(item.type)} · ${studioRelativeTime(DateTime.fromMillisecondsSinceEpoch(item.updatedAt))}',
                                        style: TextStyle(fontSize: 12, color: p.ink3, fontFeatures: StudioTokens.tabular),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!_selecting && sync != null) ...[
                                  StudioButton(
                                    variant: StudioBtnVariant.ghost,
                                    height: 28,
                                    icon: CupertinoIcons.arrow_uturn_left,
                                    label: context.t('恢复', 'Restore'),
                                    onPressed: () => unawaited(_restore(sync, [item.id])),
                                  ),
                                  const SizedBox(width: 4),
                                  StudioIconButton(
                                    icon: CupertinoIcons.trash,
                                    danger: true,
                                    tooltip: context.t('永久删除', 'Delete permanently'),
                                    onPressed: () => unawaited(_purge(sync, [item.id])),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
        if (_selecting && visibleSelected.isNotEmpty && sync != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: compact ? 20 : 24,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: StudioFrost(
                color: p.elevated,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.border),
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: p.isDark ? 0.36 : 0.10),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OpticalText(
                      context.t('已选 ${visibleSelected.length} 项', '${visibleSelected.length} selected'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                        fontFeatures: StudioTokens.tabular,
                      ),
                    ),
                    const SizedBox(width: 12),
                    StudioButton(
                      height: 30,
                      variant: StudioBtnVariant.subtle,
                      icon: CupertinoIcons.arrow_uturn_left,
                      label: context.t('恢复', 'Restore'),
                      onPressed: () => unawaited(_restore(sync, visibleSelected)),
                    ),
                    const SizedBox(width: 6),
                    StudioButton(
                      height: 30,
                      variant: StudioBtnVariant.danger,
                      icon: CupertinoIcons.trash,
                      label: context.t('永久删除', 'Delete'),
                      onPressed: () => unawaited(_purge(sync, visibleSelected)),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
