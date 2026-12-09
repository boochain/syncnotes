import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/share_out.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import 'trash_page.dart';

Future<void> showItemActions({
  required BuildContext context,
  required SyncController sync,
  required Item item,
  required void Function(Item item) onOpen,
}) async {
  final colors = AppColors.ofContext(context);
  await showOverlayCard<void>(
    context: context,
    builder: (context) => OverlayCard(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(item.displayTitle, style: AppText.title.style.copyWith(color: colors.text), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: Space.s),
            Text(typeLabel(item.type), style: AppText.caption.style.copyWith(color: colors.text3)),
            const SizedBox(height: Space.m),
            if (item.payload['conflict'] == true && item.payload['conflict_of'] is String) ...[
              _action(context, key: 'actionKeepCopy', label: '用这份冲突副本替换原条目', onTap: () async {
                Navigator.pop(context);
                await sync.resolveConflict(item.id, keepCopy: true);
              }),
              _action(context, key: 'actionKeepOriginal', label: '保留原条目，丢弃这份冲突副本', onTap: () async {
                Navigator.pop(context);
                await sync.resolveConflict(item.id, keepCopy: false);
              }),
            ],
            _action(context, key: 'actionOpen', label: item.isFolder ? '打开文件夹' : '打开', onTap: () {
              Navigator.pop(context);
              onOpen(item);
            }),
            if (item.isMessage)
              _action(context, key: 'actionCopy', label: '复制正文', onTap: () async {
                await Clipboard.setData(ClipboardData(text: item.bodyText));
                if (context.mounted) Navigator.pop(context);
              }),
            if (item.isMessage || item.bodyText.trim().isNotEmpty)
              _action(context, key: 'actionShare', label: '分享', onTap: () async {
                Navigator.pop(context);
                if (context.mounted) await ShareOut.text(context, item.bodyText.isNotEmpty ? item.bodyText : item.displayTitle);
              }),
            _action(context, key: 'actionPriority', label: '改优先级（当前：${priorityLabel(item.priority)}）', onTap: () async {
              Navigator.pop(context);
              await showPriorityPicker(context: context, sync: sync, item: item);
            }),
            _action(
              context,
              key: 'actionDone',
              label: item.done ? '标为未完成' : '标为已完成',
              onTap: () async {
                Navigator.pop(context);
                await sync.enqueueUpdate(item.id, payload: {'done': !item.done});
              },
            ),
            _action(
              context,
              key: 'actionRead',
              label: sync.itemAppearsUnread(item) ? '标为已读' : '标为未读',
              onTap: () async {
                Navigator.pop(context);
                await sync.markItemRead(item, unread: !sync.itemAppearsUnread(item));
              },
            ),
            _action(
              context,
              key: 'actionPin',
              label: isPinned(item) ? '取消置顶' : '置顶',
              onTap: () async {
                Navigator.pop(context);
                await sync.enqueueUpdate(item.id, payload: {'pinned': !isPinned(item)});
              },
            ),
            _action(context, key: 'actionTags', label: '标签', onTap: () async {
              Navigator.pop(context);
              if (!context.mounted) return;
              final tags = await showTagEditor(context: context, sync: sync, current: itemTags(item));
              if (tags != null) await sync.enqueueUpdate(item.id, payload: {'tags': tags});
            }),
            _action(context, key: 'actionMove', label: '移动到文件夹', onTap: () async {
              Navigator.pop(context);
              await showMovePicker(context: context, sync: sync, item: item);
            }),
            if (item.type != 'folder')
              _action(context, key: 'actionDuplicate', label: '创建副本', onTap: () async {
                Navigator.pop(context);
                final copy = await sync.duplicateItem(item.id);
                if (copy != null && context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(content: Text('已创建副本：${copy.displayTitle}')),
                  );
                }
              }),
            if (isNoteType(item.type))
              _action(context, key: 'actionSaveTemplate', label: '另存为模板', onTap: () async {
                Navigator.pop(context);
                final t = await sync.saveAsTemplate(item.id);
                if (t != null && context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(content: Text('已另存为模板，可在「新建 → 从模板新建」使用')),
                  );
                }
              }),
            _action(context, key: 'actionTrash', label: '移入回收站', danger: true, onTap: () async {
              Navigator.pop(context);
              await sync.trashItem(item.id);
              if (context.mounted) showTrashUndoBar(context, sync, [item.id]);
            }),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _action(BuildContext context, {required String key, required String label, required VoidCallback onTap, bool danger = false}) {
  final colors = AppColors.ofContext(context);
  return ListTile(
    key: Key(key),
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(label, style: AppText.body.style.copyWith(color: danger ? colors.danger : colors.text)),
    onTap: onTap,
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
      return OverlayCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('优先级', style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.m),
            Wrap(
              spacing: Space.s,
              runSpacing: Space.s,
              children: [
                for (final p in ItemPriority.values)
                  ChoiceChip(
                    key: Key('priority-${priorityWire(p)}'),
                    selected: item.priority == p,
                    label: Text(priorityLabel(p)),
                    selectedColor: priorityColor(p, colors).withValues(alpha: 0.25),
                    onSelected: (_) => Navigator.pop(context, p),
                  ),
              ],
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

Future<void> showMovePicker({
  required BuildContext context,
  required SyncController sync,
  required Item item,
}) async {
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
    builder: (context) => OverlayCard(child: _TagEditor(sync: sync, current: current)),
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
                    onDeleted: () => setState(() => _tags = [for (final t in _tags) if (t != tag) t]),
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
                  ActionChip(
                    key: Key('tagSuggest-$tag'),
                    label: Text('#$tag'),
                    onPressed: () => _add(tag),
                  ),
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
