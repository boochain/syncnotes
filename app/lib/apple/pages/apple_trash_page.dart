import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../sync/backup.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../apple_components.dart';
import '../apple_theme.dart';

/// Authentic Apple "Recently Deleted" workspace with search, multi-select,
/// restore, and permanent deletion confirmation.
class AppleTrashPage extends StatefulWidget {
  const AppleTrashPage({super.key});

  @override
  State<AppleTrashPage> createState() => AppleTrashPageState();
}

class AppleTrashPageState extends State<AppleTrashPage> {
  final _search = TextEditingController();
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
    final ok = await showAppleConfirmDialog(
      context: context,
      destructive: true,
      title: context.t('永久删除', 'Delete Permanently'),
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
    final ok = await showAppleConfirmDialog(
      context: context,
      destructive: true,
      title: context.t('清空最近删除', 'Empty Recently Deleted'),
      message: context.t(
        '将永久删除全部 $count 项内容，之后无法恢复。',
        'Permanently delete all $count items? This cannot be undone.',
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
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = AppleTokens.isCompact(context);
    final items = selectTrashItems(items: sync?.items.values ?? const [], query: _search.text);
    final visibleIds = {for (final i in items) i.id};
    final visibleSelected = _selected.where(visibleIds.contains).toList();
    final days = sync?.trashRetentionDays ?? 30;

    return Stack(
      key: const Key('applePageTrash'),
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 28,
            compact ? 12 : 18,
            compact ? 16 : 28,
            AppleTokens.pageBottomPadding(context) + 72,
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
                            Text(context.t('最近删除', 'Recently Deleted'), style: tt.headlineMedium),
                            Text(
                              days == 0
                                  ? context.t('${items.length} 项 · 服务端不自动清理', '${items.length} items · Kept indefinitely')
                                  : context.t('${items.length} 项 · 服务端保留 $days 天', '${items.length} items · Kept $days days'),
                              style: tt.bodySmall?.copyWith(color: pal.secondaryLabel, fontFeatures: AppleTokens.tabular),
                            ),
                          ],
                        ),
                        if (sync != null && items.isNotEmpty)
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              AppleButton(
                                tone: AppleButtonTone.gray,
                                label: _selecting ? context.t('完成', 'Done') : context.t('选择', 'Select'),
                                onPressed: () => setState(() {
                                  _selecting = !_selecting;
                                  if (!_selecting) _selected.clear();
                                }),
                              ),
                              AppleButton(
                                tone: AppleButtonTone.destructive,
                                icon: CupertinoIcons.trash,
                                label: context.t('清空', 'Empty'),
                                onPressed: () => _empty(sync, items.length),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    AppleSearchField(
                      controller: _search,
                      hintText: context.t('搜索已删除的条目…', 'Search deleted items…'),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 14),
                    if (items.isEmpty)
                      AppleEmptyState(
                        icon: CupertinoIcons.trash,
                        title: context.t('最近删除为空', 'No Deleted Items'),
                        message: context.t('删除的笔记、任务、日程与文件会暂存于此，随时可恢复。', 'Deleted items stay here so you can recover them.'),
                      )
                    else
                      AppleGroupedSection(
                        dividerIndent: 52,
                        children: [
                          for (final item in items)
                            AppleListRow(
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
                                  : Icon(CupertinoIcons.trash, size: 18, color: pal.secondaryLabel),
                              title: item.displayTitle,
                              subtitle: typeLabel(item.type),
                              trailing: _selecting || sync == null
                                  ? null
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AppleButton(
                                          tone: AppleButtonTone.plain,
                                          height: 30,
                                          label: context.t('恢复', 'Restore'),
                                          onPressed: () => _restore(sync, [item.id]),
                                        ),
                                        IconButton(
                                          tooltip: context.t('永久删除', 'Delete permanently'),
                                          icon: Icon(CupertinoIcons.trash, size: 17, color: pal.red),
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
            left: 16,
            right: 16,
            bottom: AppleTokens.pageBottomPadding(context) - 10,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: AppleFrostSurface(
                  borderRadius: BorderRadius.circular(AppleTokens.rPill),
                  tintColor: pal.card,
                  border: Border.all(color: pal.stroke, width: 0.75),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Text(
                        context.t('已选 ${visibleSelected.length} 项', '${visibleSelected.length} selected'),
                        style: tt.titleSmall?.copyWith(fontFeatures: AppleTokens.tabular),
                      ),
                      const Spacer(),
                      AppleButton(
                        tone: AppleButtonTone.tinted,
                        height: 32,
                        label: context.t('恢复', 'Restore'),
                        onPressed: () => _restore(sync, visibleSelected),
                      ),
                      const SizedBox(width: 8),
                      AppleButton(
                        tone: AppleButtonTone.destructive,
                        height: 32,
                        label: context.t('永久删除', 'Delete'),
                        onPressed: () => _purge(sync, visibleSelected),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
