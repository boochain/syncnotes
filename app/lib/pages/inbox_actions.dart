import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/share_out.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/item_card.dart';
import '../widgets/overlay_card.dart';
import '../widgets/ui.dart';
import 'trash_page.dart';

/// Every action for an inbox item. One list feeds the right-click menu, the
/// long-press sheet, the "…" button and the screen-reader actions.
List<ItemMenuEntry> itemMenuEntries({
  required BuildContext context,
  required SyncController sync,
  required Item item,
  required void Function(Item item) onOpen,
}) {
  final unread = sync.itemAppearsUnread(item);
  return [
    if (item.payload['conflict'] == true && item.payload['conflict_of'] is String) ...[
      ItemMenuEntry(
        key: 'actionKeepCopy',
        label: '用这份冲突副本替换原条目',
        icon: Icons.call_merge_rounded,
        group: 0,
        onSelected: () => sync.resolveConflict(item.id, keepCopy: true),
      ),
      ItemMenuEntry(
        key: 'actionKeepOriginal',
        label: '保留原条目，丢弃这份冲突副本',
        icon: Icons.restore_rounded,
        group: 0,
        onSelected: () => sync.resolveConflict(item.id, keepCopy: false),
      ),
    ],
    ItemMenuEntry(
      key: 'actionOpen',
      label: item.isFolder ? '打开文件夹' : '打开',
      icon: Icons.open_in_new_rounded,
      group: 1,
      onSelected: () => onOpen(item),
    ),
    if (!item.isFolder)
      ItemMenuEntry(
        key: 'actionDone',
        label: item.done ? '标为未完成' : '标为已完成',
        icon: item.done ? Icons.undo_rounded : Icons.check_rounded,
        group: 1,
        onSelected: () => toggleItemDone(context, sync, item),
      ),
    ItemMenuEntry(
      key: 'actionPin',
      label: isPinned(item) ? '取消置顶' : '置顶',
      icon: Icons.push_pin_outlined,
      group: 1,
      onSelected: () => sync.enqueueUpdate(item.id, payload: {'pinned': !isPinned(item)}),
    ),
    ItemMenuEntry(
      key: 'actionRead',
      label: unread ? '标为已读' : '标为未读',
      icon: unread ? Icons.drafts_outlined : Icons.mark_email_unread_outlined,
      group: 1,
      onSelected: () => sync.markItemRead(item, unread: !unread),
    ),
    ItemMenuEntry(
      key: 'actionPriority',
      label: '优先级：${priorityLabel(item.priority)}',
      icon: Icons.flag_outlined,
      group: 2,
      onSelected: () {
        if (context.mounted) showPriorityPicker(context: context, sync: sync, item: item);
      },
    ),
    ItemMenuEntry(
      key: 'actionTags',
      label: '标签',
      icon: Icons.sell_outlined,
      group: 2,
      onSelected: () async {
        if (!context.mounted) return;
        final tags = await showTagEditor(context: context, sync: sync, current: itemTags(item));
        if (tags != null) await sync.enqueueUpdate(item.id, payload: {'tags': tags});
      },
    ),
    ItemMenuEntry(
      key: 'actionMove',
      label: '移动到文件夹',
      icon: Icons.drive_file_move_outline,
      group: 2,
      onSelected: () {
        if (context.mounted) showMovePicker(context: context, sync: sync, item: item);
      },
    ),
    if (item.isMessage)
      ItemMenuEntry(
        key: 'actionCopy',
        label: '复制正文',
        icon: Icons.content_copy_rounded,
        group: 3,
        overflow: true,
        onSelected: () => Clipboard.setData(ClipboardData(text: item.bodyText)),
      ),
    if (item.isMessage || item.bodyText.trim().isNotEmpty)
      ItemMenuEntry(
        key: 'actionShare',
        label: '分享',
        icon: Icons.ios_share_rounded,
        group: 3,
        overflow: true,
        onSelected: () {
          if (context.mounted) ShareOut.text(context, item.bodyText.isNotEmpty ? item.bodyText : item.displayTitle);
        },
      ),
    if (item.type != 'folder')
      ItemMenuEntry(
        key: 'actionDuplicate',
        label: '创建副本',
        icon: Icons.copy_all_outlined,
        group: 3,
        overflow: true,
        onSelected: () async {
          final copy = await sync.duplicateItem(item.id);
          if (copy != null && context.mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已创建副本：${copy.displayTitle}')));
          }
        },
      ),
    if (isNoteType(item.type))
      ItemMenuEntry(
        key: 'actionSaveTemplate',
        label: '另存为模板',
        icon: Icons.bookmark_add_outlined,
        group: 3,
        overflow: true,
        onSelected: () async {
          final t = await sync.saveAsTemplate(item.id);
          if (t != null && context.mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('已另存为模板，可在「新建 → 从模板新建」使用')));
          }
        },
      ),
    ItemMenuEntry(
      key: 'actionTrash',
      label: '移入回收站',
      icon: Icons.delete_outline_rounded,
      danger: true,
      group: 4,
      onSelected: () async {
        await sync.trashItem(item.id);
        if (context.mounted) showTrashUndoBar(context, sync, [item.id]);
      },
    ),
  ];
}

/// Flips "done" and offers undo instead of asking first (Nielsen #3, M3
/// snackbar guidance).
Future<void> toggleItemDone(BuildContext context, SyncController sync, Item item) async {
  final was = item.done;
  await sync.enqueueUpdate(item.id, payload: {'done': !was});
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text(was ? '已标为未完成' : '已完成「${item.displayTitle}」', maxLines: 1, overflow: TextOverflow.ellipsis),
      action: SnackBarAction(
        key: const Key('undoDone'),
        label: '撤销',
        onPressed: () => sync.enqueueUpdate(item.id, payload: {'done': was}),
      ),
    ),
  );
}

/// Opens the item's menu at [position] (pointer / trigger), or as a sheet on
/// touch layouts.
Future<void> showItemActions({
  required BuildContext context,
  required SyncController sync,
  required Item item,
  required void Function(Item item) onOpen,
  Offset? position,
}) {
  return showItemMenu(
    context,
    entries: itemMenuEntries(context: context, sync: sync, item: item, onOpen: onOpen),
    position: position,
    title: item.displayTitle,
  );
}

Future<void> showPriorityPicker({
  required BuildContext context,
  required SyncController sync,
  required Item item,
}) async {
  final selected = await showOverlayCard<ItemPriority>(
    context: context,
    builder: (context) {
      final colors = AppColors.ofContext(context);
      final m = Metrics.of(context);
      return OverlayCard(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('优先级', style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.s),
            for (final p in ItemPriority.values)
              Material(
                color: item.priority == p ? colors.selected : Colors.transparent,
                borderRadius: BorderRadius.circular(Radii.small),
                child: InkWell(
                  key: Key('priority-${priorityWire(p)}'),
                  borderRadius: BorderRadius.circular(Radii.small),
                  onTap: () => Navigator.pop(context, p),
                  child: SizedBox(
                    height: m.rowOneLine,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: m.rowPadH),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 14,
                            child: p == ItemPriority.urgent
                                ? Center(child: StatusDot(color: colors.danger, size: 6))
                                : null,
                          ),
                          Expanded(
                            child: Text(
                              priorityLabel(p),
                              style: (item.priority == p ? AppText.bodyStrong : AppText.body).style.copyWith(
                                color: colors.text,
                              ),
                            ),
                          ),
                          if (item.priority == p) Icon(Icons.check_rounded, size: m.icon, color: colors.accent),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
  if (selected != null) {
    await sync.enqueueUpdate(item.id, payload: {'priority': priorityWire(selected)});
  }
}

Future<void> showMovePicker({required BuildContext context, required SyncController sync, required Item item}) async {
  final folders = sync.folders(excludeId: item.id);
  final target = await showOverlayCard<String?>(
    context: context,
    builder: (context) {
      final colors = AppColors.ofContext(context);
      return OverlayCard(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420, maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('移动到', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              ListTile(
                key: const Key('moveToRoot'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.inbox_outlined),
                title: const Text('收件箱根目录'),
                onTap: () => Navigator.pop(context, ''),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final folder in folders)
                      ListTile(
                        key: Key('moveTo-${folder.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(folder.displayTitle),
                        onTap: () => Navigator.pop(context, folder.id),
                      ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (target == null) return;
  await sync.moveTo(item.id, target.isEmpty ? null : target);
}

Future<String?> promptText({
  required BuildContext context,
  required String title,
  String label = '名称',
  String confirm = '创建',
  String initial = '',
  Key? fieldKey,
  Key? submitKey,
}) async {
  final controller = TextEditingController(text: initial);
  try {
    return await showOverlayCard<String>(
      context: context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.m),
              TextField(
                key: fieldKey,
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(labelText: label),
                onSubmitted: (v) => Navigator.pop(context, v.trim()),
              ),
              const SizedBox(height: Space.m),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
                  FilledButton(
                    key: submitKey,
                    onPressed: () => Navigator.pop(context, controller.text.trim()),
                    child: Text(confirm),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  } finally {
    controller.dispose();
  }
}

Future<({String name, int? size})?> promptFileMeta(BuildContext context) async {
  final name = TextEditingController();
  final size = TextEditingController();
  try {
    final ok = await showOverlayCard<bool>(
      context: context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('添加文件', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '只填写名称时不会上传文件内容。要从本机选择文件，请使用收件箱的「添加文件」。',
                style: AppText.caption.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
              TextField(
                key: const Key('fileNameField'),
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: '文件名'),
              ),
              const SizedBox(height: Space.s),
              TextField(
                key: const Key('fileSizeField'),
                controller: size,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '大小（字节，可选）'),
              ),
              const SizedBox(height: Space.m),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                  FilledButton(
                    key: const Key('fileCreateSubmit'),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('添加'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (ok != true) return null;
    final n = name.text.trim();
    if (n.isEmpty) return null;
    return (name: n, size: int.tryParse(size.text.trim()));
  } finally {
    name.dispose();
    size.dispose();
  }
}

/// Edit the tags of one item. Suggestions come from tags already in use.
Future<List<String>?> showTagEditor({
  required BuildContext context,
  required SyncController sync,
  required List<String> current,
}) {
  return showOverlayCard<List<String>>(
    context: context,
    builder: (context) => OverlayCard(
      child: _TagEditor(sync: sync, current: current),
    ),
  );
}

class _TagEditor extends StatefulWidget {
  const _TagEditor({required this.sync, required this.current});
  final SyncController sync;
  final List<String> current;

  @override
  State<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<_TagEditor> {
  late List<String> _tags = normalizeTags(widget.current);
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _add(String text) {
    setState(() {
      _tags = normalizeTags([..._tags, text]);
      _field.clear();
    });
  }

  bool _has(String tag) => _tags.any((t) => t.toLowerCase() == tag.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final suggestions = [
      for (final (tag, _) in allTags(widget.sync.items.values))
        if (!_has(tag)) tag,
    ].take(12).toList();
    return Padding(
      padding: const EdgeInsets.all(Space.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('标签', style: AppText.title.style.copyWith(color: colors.text)),
          const SizedBox(height: Space.m),
          if (_tags.isNotEmpty)
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [
                for (final tag in _tags)
                  InputChip(
                    key: Key('tagChip-$tag'),
                    label: Text('#$tag'),
                    onDeleted: () => setState(
                      () => _tags = [
                        for (final t in _tags)
                          if (t != tag) t,
                      ],
                    ),
                  ),
              ],
            ),
          const SizedBox(height: Space.s),
          TextField(
            key: const Key('tagField'),
            controller: _field,
            autofocus: true,
            decoration: InputDecoration(
              hintText: '输入标签，回车添加；逗号或空格可分隔',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
            ),
            onSubmitted: (v) => _add(v),
          ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: Space.s),
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [
                for (final tag in suggestions)
                  ActionChip(key: Key('tagSuggest-$tag'), label: Text('#$tag'), onPressed: () => _add(tag)),
              ],
            ),
          ],
          const SizedBox(height: Space.m),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              const SizedBox(width: Space.s),
              FilledButton(
                key: const Key('tagSave'),
                onPressed: () => Navigator.pop(context, normalizeTags([..._tags, _field.text])),
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
