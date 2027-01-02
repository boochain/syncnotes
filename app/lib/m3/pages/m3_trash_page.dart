import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../sync/backup.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../m3_components.dart';
import '../m3_theme.dart';

/// Material 3 Expressive Trash workspace with search, multi-select frosted bar,
/// restore, and permanent deletion confirmation.
class M3TrashPage extends StatefulWidget {
  const M3TrashPage({super.key});

  @override
  State<M3TrashPage> createState() => M3TrashPageState();
}

class M3TrashPageState extends State<M3TrashPage> {
  final _search = TextEditingController();
  final _selected = <String>{};
  bool _selecting = false;

  /// Exits multi-select mode when Back is pressed.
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
    _search.dispose();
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
    final ok = await showM3ConfirmDialog(
      context: context,
      icon: Icons.delete_forever_rounded,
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
    final ok = await showM3ConfirmDialog(
      context: context,
      icon: Icons.delete_sweep_rounded,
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = M3Tokens.isCompact(context);
    final items = selectTrashItems(items: sync?.items.values ?? const [], query: _search.text);
    final visibleIds = {for (final i in items) i.id};
    final visibleSelected = _selected.where(visibleIds.contains).toList();
    final days = sync?.trashRetentionDays ?? 30;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Stack(
      key: const Key('m3PageTrash'),
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 28,
            compact ? 12 : 20,
            compact ? 16 : 28,
            compact ? (168 + safeBottom) : 92,
          ),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.t('回收站', 'Trash'), style: tt.headlineMedium),
                            Text(
                              days == 0
                                  ? context.t('${items.length} 项 · 服务端不自动清理', '${items.length} items · Kept indefinitely')
                                  : context.t('${items.length} 项 · 服务端保留 $days 天', '${items.length} items · Kept $days days'),
                              style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: M3Tokens.tabular),
                            ),
                          ],
                        ),
                        if (sync != null && items.isNotEmpty)
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => setState(() {
                                  _selecting = !_selecting;
                                  if (!_selecting) _selected.clear();
                                }),
                                icon: Icon(_selecting ? Icons.close_rounded : Icons.checklist_rounded, size: 18),
                                label: Text(_selecting ? context.t('取消多选', 'Done') : context.t('多选', 'Select')),
                              ),
                              FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: scheme.errorContainer,
                                  foregroundColor: scheme.onErrorContainer,
                                ),
                                onPressed: () => _empty(sync, items.length),
                                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                                label: Text(context.t('清空', 'Empty')),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: context.t('搜索已删除的条目…', 'Search deleted items…'),
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _search.clear();
                                  setState(() {});
                                },
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (items.isEmpty)
                      M3EmptyState(
                        icon: Icons.delete_outline_rounded,
                        title: context.t('回收站是空的', 'Trash is empty'),
                        message: context.t('删除的笔记、任务、日程与文件会先保存在这里，随时可以恢复。', 'Deleted items appear here and can be restored anytime.'),
                      )
                    else
                      M3GroupedList(
                        children: [
                          for (final item in items)
                            ListTile(
                              leading: _selecting
                                  ? Checkbox(
                                      value: _selected.contains(item.id),
                                      onChanged: (v) => setState(() {
                                        if (v == true) {
                                          _selected.add(item.id);
                                        } else {
                                          _selected.remove(item.id);
                                        }
                                      }),
                                    )
                                  : Icon(Icons.restore_from_trash_rounded, color: scheme.onSurfaceVariant),
                              title: Text(item.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(typeLabel(item.type)),
                              trailing: _selecting || sync == null
                                  ? null
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: context.t('恢复', 'Restore'),
                                          icon: const Icon(Icons.restore_rounded, size: 20),
                                          onPressed: () => _restore(sync, [item.id]),
                                        ),
                                        IconButton(
                                          tooltip: context.t('永久删除', 'Delete permanently'),
                                          icon: Icon(Icons.delete_forever_outlined, size: 20, color: scheme.error),
                                          onPressed: () => _purge(sync, [item.id]),
                                        ),
                                      ],
                                    ),
                              onTap: _selecting
                                  ? () => setState(() {
                                      if (!_selected.remove(item.id)) _selected.add(item.id);
                                    })
                                  : null,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_selecting && visibleSelected.isNotEmpty && sync != null)
          Positioned(
            left: 20,
            right: 20,
            bottom: compact ? (94 + safeBottom) : 24,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: M3FrostedSurface(
                borderRadius: BorderRadius.circular(M3Tokens.rPill),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      context.t('已选 ${visibleSelected.length} 项', '${visibleSelected.length} selected'),
                      style: tt.labelLarge?.copyWith(color: scheme.primary),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.tonal(
                      onPressed: () => _restore(sync, visibleSelected),
                      child: Text(context.t('恢复', 'Restore')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                      onPressed: () => _purge(sync, visibleSelected),
                      child: Text(context.t('永久删除', 'Delete')),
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
