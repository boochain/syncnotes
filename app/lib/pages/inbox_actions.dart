import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../platform/open_path.dart';
import '../platform/save_file.dart';
import '../platform/share_out.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/item_card.dart';
import '../widgets/overlay_card.dart';
import '../widgets/ui.dart';
import 'trash_page.dart';

/// Unified save completion toast with 1-click "Show in folder" on Desktop or
/// "Open" on mobile.
void showFileSaveSnackBar(
  BuildContext context,
  SyncController sync,
  Item item,
  ({bool ok, String message, String? savedPath, bool canReveal}) res,
) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  SnackBarAction? action;
  if (res.ok && res.canReveal && res.savedPath != null) {
    final target = res.savedPath!;
    action = SnackBarAction(
      key: const Key('fileSaveRevealAction'),
      label: tr('打开位置', 'Show in folder'),
      onPressed: () => revealLocalPath(target),
    );
  } else if (res.ok && !kIsWeb) {
    action = SnackBarAction(
      key: const Key('fileSaveOpenAction'),
      label: tr('打开', 'Open'),
      onPressed: () => sync.openSavedFile(item),
    );
  }
  messenger.showSnackBar(
    SnackBar(
      persist: false,
      duration: const Duration(seconds: 4),
      content: Text(res.message),
      action: action,
    ),
  );
}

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
        label: tr('用这份冲突副本替换原条目', 'Replace original with this conflict copy'),
        icon: Icons.call_merge_rounded,
        group: 0,
        onSelected: () => sync.resolveConflict(item.id, keepCopy: true),
      ),
      ItemMenuEntry(
        key: 'actionKeepOriginal',
        label: tr('保留原条目，丢弃这份冲突副本', 'Keep original, discard this copy'),
        icon: AppIcons.restore,
        group: 0,
        onSelected: () => sync.resolveConflict(item.id, keepCopy: false),
      ),
    ],
    ItemMenuEntry(
      key: 'actionOpen',
      label: item.isFolder ? tr('打开文件夹', 'Open folder') : tr('打开', 'Open'),
      icon: AppIcons.open,
      group: 1,
      onSelected: () => onOpen(item),
    ),
    if (item.isFile && item.payload['blob_id'] != null) ...[
      ItemMenuEntry(
        key: 'actionDownloadFile',
        label: tr('下载', 'Download'),
        icon: AppIcons.download,
        group: 1,
        onSelected: () async {
          final res = await sync.saveFileToDevice(item, directToDownloads: true);
          if (context.mounted) {
            showFileSaveSnackBar(context, sync, item, res);
          }
        },
      ),
      if (!kIsWeb)
        ItemMenuEntry(
          key: 'actionSaveFile',
          label: supportsDesktopSaveDialog ? tr('另存为…', 'Save as…') : tr('分享文件…', 'Share file…'),
          icon: supportsDesktopSaveDialog ? AppIcons.moveFolder : AppIcons.share,
          group: 1,
          onSelected: () async {
            final res = await sync.saveFileToDevice(item, directToDownloads: false);
            if (context.mounted) {
              showFileSaveSnackBar(context, sync, item, res);
            }
          },
        ),
    ],
    if (!item.isFolder)
      ItemMenuEntry(
        key: 'actionDone',
        label: item.done ? tr('标为未完成', 'Mark incomplete') : tr('标为已完成', 'Mark complete'),
        icon: item.done ? AppIcons.undo : AppIcons.check,
        group: 1,
        onSelected: () => toggleItemDone(context, sync, item),
      ),
    ItemMenuEntry(
      key: 'actionPin',
      label: isPinned(item) ? tr('取消置顶', 'Unpin') : tr('置顶', 'Pin'),
      icon: AppIcons.pin,
      group: 1,
      onSelected: () => sync.enqueueUpdate(item.id, payload: {'pinned': !isPinned(item)}),
    ),
    ItemMenuEntry(
      key: 'actionRead',
      label: unread ? tr('标为已读', 'Mark as read') : tr('标为未读', 'Mark as unread'),
      icon: unread ? AppIcons.markRead : AppIcons.markUnread,
      group: 1,
      onSelected: () => sync.markItemRead(item, unread: !unread),
    ),
    ItemMenuEntry(
      key: 'actionPriority',
      label: '${tr('优先级', 'Priority')}：${priorityLabel(item.priority)}',
      icon: AppIcons.flag,
      group: 2,
      onSelected: () {
        if (context.mounted) showPriorityPicker(context: context, sync: sync, item: item);
      },
    ),
    ItemMenuEntry(
      key: 'actionTags',
      label: tr('标签', 'Tags'),
      icon: AppIcons.tag,
      group: 2,
      onSelected: () async {
        if (!context.mounted) return;
        final tags = await showTagEditor(context: context, sync: sync, current: itemTags(item));
        if (tags != null) await sync.enqueueUpdate(item.id, payload: {'tags': tags});
      },
    ),
    ItemMenuEntry(
      key: 'actionMove',
      label: tr('移动到文件夹', 'Move to folder'),
      icon: AppIcons.moveFolder,
      group: 2,
      onSelected: () {
        if (context.mounted) showMovePicker(context: context, sync: sync, item: item);
      },
    ),
    if (item.isMessage)
      ItemMenuEntry(
        key: 'actionCopy',
        label: tr('复制正文', 'Copy text'),
        icon: AppIcons.copy,
        group: 3,
        overflow: true,
        onSelected: () => Clipboard.setData(ClipboardData(text: item.bodyText)),
      ),
    if (item.isMessage || item.bodyText.trim().isNotEmpty)
      ItemMenuEntry(
        key: 'actionShare',
        label: tr('分享', 'Share'),
        icon: AppIcons.share,
        group: 3,
        overflow: true,
        onSelected: () {
          if (context.mounted) ShareOut.text(context, item.bodyText.isNotEmpty ? item.bodyText : item.displayTitle);
        },
      ),
    if (item.type != 'folder')
      ItemMenuEntry(
        key: 'actionDuplicate',
        label: tr('创建副本', 'Duplicate'),
        icon: AppIcons.duplicate,
        group: 3,
        overflow: true,
        onSelected: () async {
          final copy = await sync.duplicateItem(item.id);
          if (copy != null && context.mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text('${tr('已创建副本', 'Duplicated')}：${copy.displayTitle}')),
            );
          }
        },
      ),
    if (isNoteType(item.type))
      ItemMenuEntry(
        key: 'actionSaveTemplate',
        label: tr('另存为模板', 'Save as template'),
        icon: AppIcons.bookmarkAdd,
        group: 3,
        overflow: true,
        onSelected: () async {
          final t = await sync.saveAsTemplate(item.id);
          if (t != null && context.mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text(tr('已另存为模板，可在「新建 → 从模板新建」使用', 'Saved as template'))),
            );
          }
        },
      ),
    ItemMenuEntry(
      key: 'actionTrash',
      label: tr('移入回收站', 'Move to Trash'),
      icon: AppIcons.trash(),
      danger: true,
      group: 4,
      onSelected: () async {
        final messenger = context.mounted ? ScaffoldMessenger.maybeOf(context) : null;
        await sync.trashItem(item.id);
        showTrashUndoBarWithMessenger(messenger, sync, [item.id]);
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
      persist: false,
      duration: const Duration(seconds: 4),
      content: Text(
        was
            ? context.t('已标为未完成', 'Marked incomplete')
            : context.t('已完成「${item.displayTitle}」', 'Completed "${item.displayTitle}"'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      action: SnackBarAction(
        key: const Key('undoDone'),
        label: context.t('撤销', 'Undo'),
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
            Text(context.t('优先级', 'Priority'), style: AppText.title.style.copyWith(color: colors.text)),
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
                          if (item.priority == p) Icon(AppIcons.check, size: m.icon, color: colors.accent),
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
      final m = Metrics.of(context);
      Widget row({
        required Key key,
        required IconData icon,
        required String label,
        required bool selected,
        required VoidCallback onTap,
      }) => Material(
        color: selected ? colors.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.small),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(Radii.small),
          onTap: onTap,
          child: SizedBox(
            height: m.rowOneLine,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: m.rowPadH),
              child: Row(
                children: [
                  Icon(icon, size: 17, color: selected ? colors.accent : colors.text2),
                  const SizedBox(width: Space.s + 2),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (selected ? AppText.bodyStrong : AppText.body).style.copyWith(color: colors.text),
                    ),
                  ),
                  if (selected) Icon(AppIcons.check, size: 15, color: colors.accent),
                ],
              ),
            ),
          ),
        ),
      );

      return OverlayCard(
        width: 400,
        scrollable: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(context.t('移动到', 'Move to'), style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.m),
              row(
                key: const Key('moveToRoot'),
                icon: AppIcons.inbox(),
                label: context.t('收件箱根目录', 'Inbox root'),
                selected: item.parentId == null || item.parentId!.isEmpty,
                onTap: () => Navigator.pop(context, ''),
              ),
              if (folders.isNotEmpty) ...[
                Divider(height: Space.m, color: colors.separator),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final folder in folders)
                        row(
                          key: Key('moveTo-${folder.id}'),
                          icon: AppIcons.folder,
                          label: folder.displayTitle,
                          selected: item.parentId == folder.id,
                          onTap: () => Navigator.pop(context, folder.id),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: Space.s),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(context), child: Text(context.t('取消', 'Cancel'))),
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
  String? label,
  String? hintText,
  String? confirm,
  String initial = '',
  Key? fieldKey,
  Key? submitKey,
}) {
  return showOverlayCard<String>(
    context: context,
    builder: (context) => _PromptTextCard(
      title: title,
      label: label ?? tr('名称', 'Name'),
      hintText: hintText,
      confirm: confirm ?? tr('创建', 'Create'),
      initial: initial,
      fieldKey: fieldKey,
      submitKey: submitKey,
    ),
  );
}

class _PromptTextCard extends StatefulWidget {
  const _PromptTextCard({
    required this.title,
    required this.label,
    required this.confirm,
    required this.initial,
    this.hintText,
    this.fieldKey,
    this.submitKey,
  });

  final String title;
  final String label;
  final String? hintText;
  final String confirm;
  final String initial;
  final Key? fieldKey;
  final Key? submitKey;

  @override
  State<_PromptTextCard> createState() => _PromptTextCardState();
}

class _PromptTextCardState extends State<_PromptTextCard> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return OverlayCard(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: AppText.title.style.copyWith(color: colors.text)),
          const SizedBox(height: Space.m),
          TextField(
            key: widget.fieldKey,
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: widget.hintText == null ? widget.label : null,
              hintText: widget.hintText,
            ),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
          const SizedBox(height: Space.m),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.t('取消', 'Cancel')),
              ),
              const SizedBox(width: Space.xs),
              FilledButton(
                key: widget.submitKey,
                onPressed: () => Navigator.pop(context, _controller.text.trim()),
                child: Text(widget.confirm),
              ),
            ],
          ),
        ],
      ),
    );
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
      width: 420,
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
  final _fieldFocus = FocusNode();

  @override
  void dispose() {
    _field.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  void _add(String text) {
    setState(() {
      _tags = normalizeTags([..._tags, text]);
      _field.clear();
    });
    _fieldFocus.requestFocus();
  }

  bool _has(String tag) => _tags.any((t) => t.toLowerCase() == tag.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final suggestions = [
      for (final (tag, _) in allTags(widget.sync.items.values))
        if (!_has(tag)) tag,
    ].take(12).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t('标签', 'Tags'), style: AppText.title.style.copyWith(color: colors.text)),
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
          focusNode: _fieldFocus,
          autofocus: true,
          decoration: InputDecoration(
            hintText: context.t('输入标签，回车或点 + 添加', 'Type tags separated by spaces or commas'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
            suffixIcon: IconButton(
              tooltip: context.t('添加标签', 'Add tag'),
              onPressed: () => _add(_field.text),
              icon: Icon(AppIcons.add, size: 16, color: colors.accent),
              style: IconButton.styleFrom(
                minimumSize: const Size.square(30),
                fixedSize: const Size.square(30),
                padding: EdgeInsets.zero,
              ),
            ),
          ),
          onSubmitted: (v) => _add(v),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: Space.m),
          Text(
            context.t('常用标签', 'Suggested tags'),
            style: AppText.caption.style.copyWith(color: colors.text3),
          ),
          const SizedBox(height: Space.xs + 2),
          Wrap(
            spacing: Space.xs + 2,
            runSpacing: Space.xs,
            children: [
              for (final tag in suggestions)
                ActionChip(
                  key: Key('tagSuggest-$tag'),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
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
            TextButton(onPressed: () => Navigator.pop(context), child: Text(context.t('取消', 'Cancel'))),
            const SizedBox(width: Space.s),
            FilledButton(
              key: const Key('tagSave'),
              onPressed: () => Navigator.pop(context, normalizeTags([..._tags, _field.text])),
              child: Text(context.t('保存', 'Save')),
            ),
          ],
        ),
      ],
    );
  }
}
