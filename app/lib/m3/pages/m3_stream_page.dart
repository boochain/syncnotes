import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../pages/inbox_actions.dart';
import '../../platform/save_file.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../sync/transfers.dart';
import '../../tasks/model.dart';
import '../m3_components.dart';
import '../m3_theme.dart';

enum _StreamFilter { all, messages, notes, files, folders, done }

/// Material 3 Expressive Stream / Capture workspace (Google Keep + Quick Chat +
/// Folders + Files), built completely from scratch with a frosted bottom
/// quick-capture pill and list / 2-column Keep-style card grid toggle.
class M3StreamPage extends StatefulWidget {
  const M3StreamPage({
    super.key,
    required this.onOpenNote,
    required this.onOpenTask,
  });

  final void Function(Item page) onOpenNote;
  final void Function(Item task) onOpenTask;

  @override
  State<M3StreamPage> createState() => _M3StreamPageState();
}

class _M3StreamPageState extends State<M3StreamPage> {
  _StreamFilter _filter = _StreamFilter.all;
  String? _folderId;
  bool _gridView = false;
  bool _sending = false;
  String _query = '';
  final _searchCtl = TextEditingController();
  final _captureCtl = TextEditingController();
  final _captureFocus = FocusNode();

  @override
  void dispose() {
    _searchCtl.dispose();
    _captureCtl.dispose();
    _captureFocus.dispose();
    super.dispose();
  }

  Future<void> _sendQuickMessage(SyncController sync) async {
    final text = _captureCtl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await sync.enqueueRecord(
        text: text,
        parentId: _folderId,
        payload: const {'unread': false, 'done': false, 'priority': 'default'},
      );
      _captureCtl.clear();
      if (mounted) _captureFocus.requestFocus();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _uploadFiles(SyncController sync) async {
    final msg = await sync.pickAndUploadFiles(parentId: _folderId);
    if (msg != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _createNote(SyncController sync) async {
    final title = await showM3TextPrompt(
      context: context,
      icon: Icons.article_outlined,
      title: context.t('新建笔记页面', 'New note page'),
      hint: context.t('输入标题…', 'Page title…'),
      confirmLabel: context.t('创建', 'Create'),
    );
    if (title == null || !mounted) return;
    final item = await sync.createNote(title: title, parentId: _folderId);
    if (mounted) widget.onOpenNote(item);
  }

  Future<void> _createFolder(SyncController sync) async {
    final name = await showM3TextPrompt(
      context: context,
      icon: Icons.create_new_folder_outlined,
      title: context.t('新建文件夹', 'New folder'),
      hint: context.t('输入文件夹名称…', 'Folder name…'),
      confirmLabel: context.t('创建', 'Create'),
    );
    if (name == null || !mounted) return;
    await sync.createFolder(name: name, parentId: _folderId);
  }

  Future<void> _openItem(SyncController sync, Item item) async {
    await sync.markItemRead(item, unread: false);
    if (!mounted) return;
    if (item.isFolder) {
      setState(() => _folderId = item.id);
    } else if (item.isNoteLike) {
      widget.onOpenNote(item);
    } else if (TaskRecord.isTaskItem(item)) {
      widget.onOpenTask(item);
    } else if (item.isFile) {
      await _showFileSheet(sync, item);
    } else {
      await _showMessageSheet(sync, item);
    }
  }

  Future<void> _showMessageSheet(SyncController sync, Item item) {
    final ctl = TextEditingController(text: item.bodyText);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(ctx).bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(ctx.t('速记内容', 'Quick Note'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: ctl,
              maxLines: 6,
              minLines: 3,
              decoration: InputDecoration(hintText: ctx.t('输入内容…', 'Write content…')),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await sync.trashItem(item.id);
                  },
                  icon: Icon(Icons.delete_outline_rounded, color: Theme.of(ctx).colorScheme.error),
                  label: Text(
                    ctx.t('移入回收站', 'Trash'),
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(ctx.t('取消', 'Cancel')),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    final next = ctl.text.trim();
                    Navigator.pop(ctx);
                    if (next.isNotEmpty && next != item.bodyText) {
                      await sync.enqueueUpdate(item.id, payload: {'text': next});
                    }
                  },
                  child: Text(ctx.t('保存', 'Save')),
                ),
              ],
            ),
          ],
        ),
      ),
    ).whenComplete(ctl.dispose);
  }

  Future<void> _showFileSheet(SyncController sync, Item item) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _M3FilePreviewSheet(sync: sync, item: item),
    );
  }

  Future<void> _showItemActions(SyncController sync, Item item) async {
    final pinned = isPinned(item);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  item.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
              M3GroupedList(
                children: [
                  if (!item.isFolder)
                    ListTile(
                      leading: Icon(item.done ? Icons.undo_rounded : Icons.check_circle_outline_rounded),
                      title: Text(item.done ? ctx.t('标为未完成', 'Mark incomplete') : ctx.t('标为已完成', 'Mark complete')),
                      onTap: () async {
                        Navigator.pop(ctx);
                        await toggleItemDone(context, sync, item);
                      },
                    ),
                  ListTile(
                    leading: Icon(pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined),
                    title: Text(pinned ? ctx.t('取消置顶', 'Unpin') : ctx.t('置顶', 'Pin')),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await sync.enqueueUpdate(item.id, payload: {'pinned': !pinned});
                    },
                  ),
                  if (item.isFile)
                    ListTile(
                      leading: const Icon(Icons.download_rounded),
                      title: Text(ctx.t('下载到设备', 'Download')),
                      onTap: () async {
                        Navigator.pop(ctx);
                        final res = await sync.saveFileToDevice(item, directToDownloads: true);
                        if (mounted) showFileSaveSnackBar(context, sync, item, res);
                      },
                    ),
                  ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: Theme.of(ctx).colorScheme.error),
                    title: Text(
                      ctx.t('移入回收站', 'Move to Trash'),
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await sync.trashItem(item.id);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Item> _filteredItems(SyncController? sync) {
    if (sync == null) return const [];
    final q = _query.trim().toLowerCase();
    final searching = q.isNotEmpty;
    final list = <Item>[];
    for (final item in sync.items.values) {
      if (item.lifecycle != Lifecycle.active) continue;
      if (item.type == 'profile' || item.type == 'block' || isCalendarType(item.type) || TaskRecord.isTaskItem(item)) {
        continue;
      }
      if (isTemplate(item)) continue;
      if (!searching) {
        if (_folderId == null) {
          if (!isInboxRoot(item, sync.items)) continue;
        } else {
          if (item.parentId != _folderId) continue;
        }
      } else {
        final match = item.displayTitle.toLowerCase().contains(q) ||
            item.bodyText.toLowerCase().contains(q) ||
            (item.fileName?.toLowerCase().contains(q) ?? false);
        if (!match) continue;
      }
      final ok = switch (_filter) {
        _StreamFilter.all => !item.done,
        _StreamFilter.messages => item.isMessage && !item.done,
        _StreamFilter.notes => item.isNoteLike && !item.done,
        _StreamFilter.files => item.isFile && !item.done,
        _StreamFilter.folders => item.isFolder,
        _StreamFilter.done => item.done,
      };
      if (ok) list.add(item);
    }
    list.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      final pinCmp = (isPinned(b) ? 1 : 0).compareTo(isPinned(a) ? 1 : 0);
      if (pinCmp != 0) return pinCmp;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = M3Tokens.isCompact(context);
    final items = _filteredItems(sync);
    final uploading = (sync?.transfers.jobs ?? const <TransferJob>[])
        .where((j) => j.direction == TransferDirection.upload && j.phase != TransferPhase.done)
        .toList();
    final crumbs = sync == null ? const <Item>[] : folderAncestors(_folderId, sync.items);

    return Stack(
      key: const Key('m3PageStream'),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header + Filter Bar
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 16 : 28, compact ? 12 : 22, compact ? 16 : 28, 8),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(context.t('信息流', 'Stream'), style: tt.headlineMedium),
                                Text(
                                  context.t(
                                    '${items.length} 条内容 · 速记、笔记、文件与文件夹',
                                    '${items.length} items · notes, messages & files',
                                  ),
                                  style: tt.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: M3Tokens.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!compact)
                            SizedBox(
                              width: 240,
                              child: TextField(
                                controller: _searchCtl,
                                onChanged: (v) => setState(() => _query = v),
                                decoration: InputDecoration(
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  hintText: context.t('筛选当前流…', 'Filter stream…'),
                                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                                  suffixIcon: _query.isEmpty
                                      ? null
                                      : IconButton(
                                          icon: const Icon(Icons.close_rounded, size: 16),
                                          onPressed: () {
                                            _searchCtl.clear();
                                            setState(() => _query = '');
                                          },
                                        ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: _gridView
                                ? context.t('切换列表视图', 'Switch to list')
                                : context.t('切换网格卡片', 'Switch to grid'),
                            onPressed: () => setState(() => _gridView = !_gridView),
                            icon: Icon(_gridView ? Icons.view_agenda_outlined : Icons.grid_view_rounded, size: 19),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final f in _StreamFilter.values) ...[
                              FilterChip(
                                key: Key('m3StreamFilter-${f.name}'),
                                selected: _filter == f,
                                label: Text(switch (f) {
                                  _StreamFilter.all => context.t('全部', 'All'),
                                  _StreamFilter.messages => context.t('速记', 'Notes & Chat'),
                                  _StreamFilter.notes => context.t('文档', 'Pages'),
                                  _StreamFilter.files => context.t('文件', 'Files'),
                                  _StreamFilter.folders => context.t('文件夹', 'Folders'),
                                  _StreamFilter.done => context.t('已完成', 'Done'),
                                }),
                                onSelected: (_) => setState(() => _filter = f),
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                      if (_folderId != null) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 4,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.home_outlined, size: 16),
                              label: Text(context.t('根目录', 'Root')),
                              onPressed: () => setState(() => _folderId = null),
                            ),
                            for (final c in crumbs) ...[
                              Icon(Icons.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant),
                              ActionChip(
                                label: Text(c.displayTitle),
                                onPressed: c.id == _folderId ? null : () => setState(() => _folderId = c.id),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            // Main Content
            Expanded(
              child: items.isEmpty && uploading.isEmpty
                  ? M3EmptyState(
                      icon: Icons.inbox_rounded,
                      title: context.t('这里空空如也', 'Nothing here yet'),
                      message: context.t(
                        '在下方输入框随时记一句灵感，或点击加号新建文档、上传文件。',
                        'Jot a quick thought below, create a page, or upload files.',
                      ),
                      action: sync == null
                          ? null
                          : FilledButton.tonalIcon(
                              onPressed: () => unawaited(_createNote(sync)),
                              icon: const Icon(Icons.article_outlined, size: 18),
                              label: Text(context.t('新建笔记页面', 'New note page')),
                            ),
                    )
                  : LayoutBuilder(
                      builder: (ctx, box) {
                        final cols = _gridView ? (box.maxWidth >= 820 ? 3 : 2) : 1;
                        return ListView(
                          padding: EdgeInsets.fromLTRB(
                            compact ? 16 : 28,
                            8,
                            compact ? 16 : 28,
                            184,
                          ),
                          children: [
                            Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 1040),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (uploading.isNotEmpty) ...[
                                      M3GroupedList(
                                        title: context.t('上传中 · ${uploading.length}', 'Uploading · ${uploading.length}'),
                                        children: [
                                          for (final job in uploading) _buildUploadTile(context, sync, job),
                                        ],
                                      ),
                                      const SizedBox(height: 16),
                                    ],
                                    if (cols == 1)
                                      M3GroupedList(
                                        children: [
                                          for (final item in items) _buildListRow(context, sync, item),
                                        ],
                                      )
                                    else
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        children: [
                                          for (final item in items)
                                            SizedBox(
                                              width: (box.maxWidth.clamp(0, 1040) - (compact ? 32 : 56) - (cols - 1) * 12) / cols,
                                              child: _buildGridCard(context, sync, item),
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
        // Frosted Floating Quick-Capture Pill Bar
        if (sync != null)
          Positioned(
            left: compact ? 16 : 28,
            right: compact ? 16 : 28,
            bottom: 94,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: M3FrostedSurface(
                  borderRadius: BorderRadius.circular(M3Tokens.rPill),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      PopupMenuButton<String>(
                        key: const Key('m3StreamAttachBtn'),
                        tooltip: context.t('新建或上传', 'Create or upload'),
                        onSelected: (v) {
                          if (v == 'file') unawaited(_uploadFiles(sync));
                          if (v == 'note') unawaited(_createNote(sync));
                          if (v == 'folder') unawaited(_createFolder(sync));
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'file',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.cloud_upload_outlined),
                              title: Text(ctx.t('上传文件', 'Upload files')),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'note',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.article_outlined),
                              title: Text(ctx.t('新建笔记页面', 'New note page')),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'folder',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.create_new_folder_outlined),
                              title: Text(ctx.t('新建文件夹', 'New folder')),
                            ),
                          ),
                        ],
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: scheme.secondaryContainer.withValues(alpha: 0.75),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.add_rounded, color: scheme.onSecondaryContainer),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const Key('m3StreamCaptureField'),
                          controller: _captureCtl,
                          focusNode: _captureFocus,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => unawaited(_sendQuickMessage(sync)),
                          decoration: InputDecoration(
                            hintText: context.t('随时记录灵感或发送消息…', 'Capture a thought or message…'),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        key: const Key('m3StreamSendBtn'),
                        tooltip: context.t('发送', 'Send'),
                        style: IconButton.styleFrom(
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                        ),
                        onPressed: _sending ? null : () => unawaited(_sendQuickMessage(sync)),
                        icon: _sending
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onPrimary),
                              )
                            : Icon(Icons.arrow_upward_rounded, size: 20, color: scheme.onPrimary),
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

  Widget _buildUploadTile(BuildContext context, SyncController? sync, TransferJob job) {
    final scheme = Theme.of(context).colorScheme;
    final isErr = job.phase == TransferPhase.error;
    final rate = formatRate(job.bytesPerSecond);
    final eta = formatEta(job.etaSeconds);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_upload_outlined, size: 20, color: isErr ? scheme.error : scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(job.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
              ),
              if (isErr && sync != null)
                TextButton(
                  onPressed: () => sync.retryTransfer(job.id),
                  child: Text(context.t('重试', 'Retry')),
                ),
              if (sync != null)
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => sync.cancelTransfer(job.id),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(M3Tokens.rPill),
            child: LinearProgressIndicator(
              minHeight: 4,
              value: job.total == 0 && job.phase == TransferPhase.active ? null : job.fraction,
              color: isErr ? scheme.error : scheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              isErr ? diagnoseTransferError(job.error) : context.t('上传中 ${(job.fraction * 100).round()}%', 'Uploading ${(job.fraction * 100).round()}%'),
              if (job.total > 0) '${formatFileSize(job.done)} / ${formatFileSize(job.total)}',
              if (rate.isNotEmpty) rate,
              if (eta.isNotEmpty) eta,
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: isErr ? scheme.error : scheme.onSurfaceVariant,
              fontFeatures: M3Tokens.tabular,
            ),
          ),
        ],
      ),
    );
  }

  IconData _iconFor(Item item) {
    if (item.isFolder) return Icons.folder_rounded;
    if (item.isNoteLike) return Icons.article_outlined;
    if (item.isFile) {
      final mime = (item.payload['mime'] ?? '').toString();
      if (mime.startsWith('image/')) return Icons.image_outlined;
      return Icons.insert_drive_file_outlined;
    }
    return Icons.chat_bubble_outline_rounded;
  }

  String _subtitleFor(BuildContext context, SyncController? sync, Item item) {
    final parts = <String>[];
    if (item.isFile && item.fileSize != null) parts.add(formatFileSize(item.fileSize));
    if (item.isFolder && sync != null) {
      final cnt = sync.items.values.where((i) => i.parentId == item.id && i.lifecycle == Lifecycle.active).length;
      parts.add(context.t('$cnt 项', '$cnt items'));
    }
    if (item.isNoteLike) {
      final lines = item.bodyText.trim().split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty && e != item.displayTitle.trim());
      if (lines.isNotEmpty) parts.add(lines.first);
    }
    for (final tag in itemTags(item).take(2)) {
      parts.add('#$tag');
    }
    return parts.join(' · ');
  }

  Widget _buildListRow(BuildContext context, SyncController? sync, Item item) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final unread = sync?.itemAppearsUnread(item) ?? item.markedUnread;
    final pinned = isPinned(item);
    final sub = _subtitleFor(context, sync, item);
    final ts = item.updatedAt > item.createdAt ? item.updatedAt : item.createdAt;
    final time = ts > 0 ? m3RelativeTime(DateTime.fromMillisecondsSinceEpoch(ts)) : '';

    return GestureDetector(
      onSecondaryTap: sync == null ? null : () => unawaited(_showItemActions(sync, item)),
      child: ListTile(
        key: Key('m3StreamItem-${item.id}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: item.done
                ? scheme.surfaceContainerHighest
                : (unread ? scheme.primaryContainer : scheme.secondaryContainer.withValues(alpha: 0.65)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            item.done ? Icons.check_rounded : _iconFor(item),
            size: 20,
            color: item.done
                ? scheme.onSurfaceVariant
                : (unread ? scheme.onPrimaryContainer : scheme.onSecondaryContainer),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                item.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.titleSmall?.copyWith(
                  fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                  decoration: item.done ? TextDecoration.lineThrough : null,
                  color: item.done ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
            ),
            if (pinned) ...[
              const SizedBox(width: 6),
              Icon(Icons.push_pin_rounded, size: 14, color: scheme.primary),
            ],
          ],
        ),
        subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (time.isNotEmpty)
              Text(
                time,
                style: tt.labelSmall?.copyWith(
                  color: unread ? scheme.primary : scheme.onSurfaceVariant,
                  fontFeatures: M3Tokens.tabular,
                ),
              ),
            if (sync != null)
              IconButton(
                icon: const Icon(Icons.more_vert_rounded, size: 18),
                onPressed: () => unawaited(_showItemActions(sync, item)),
              ),
          ],
        ),
        onTap: sync == null ? null : () => unawaited(_openItem(sync, item)),
        onLongPress: sync == null ? null : () => unawaited(_showItemActions(sync, item)),
      ),
    );
  }

  Widget _buildGridCard(BuildContext context, SyncController? sync, Item item) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sub = _subtitleFor(context, sync, item);
    return M3ExpressiveCard(
      padding: const EdgeInsets.all(16),
      onTap: sync == null ? null : () => unawaited(_openItem(sync, item)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_iconFor(item), size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  typeLabel(item.type),
                  style: tt.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              if (isPinned(item)) Icon(Icons.push_pin_rounded, size: 14, color: scheme.primary),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            item.displayTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: tt.titleSmall,
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              sub,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _M3FilePreviewSheet extends StatefulWidget {
  const _M3FilePreviewSheet({required this.sync, required this.item});
  final SyncController sync;
  final Item item;

  @override
  State<_M3FilePreviewSheet> createState() => _M3FilePreviewSheetState();
}

class _M3FilePreviewSheetState extends State<_M3FilePreviewSheet> {
  Uint8List? _imgBytes;
  bool _imgLoading = false;

  bool get _isImg {
    final mime = (widget.item.payload['mime'] ?? '').toString();
    if (mime.startsWith('image/') && !mime.contains('svg')) return true;
    final name = (widget.item.fileName ?? widget.item.displayTitle).toLowerCase();
    return RegExp(r'\.(png|jpe?g|gif|webp|bmp)$').hasMatch(name);
  }

  @override
  void initState() {
    super.initState();
    final blob = widget.item.payload['blob_id'];
    if (_isImg && blob is String && blob.isNotEmpty) {
      _imgLoading = true;
      unawaited(
        widget.sync
            .blobBytes(
              blob,
              expectedSize: widget.item.fileSize,
              name: widget.item.fileName ?? widget.item.displayTitle,
              itemId: widget.item.id,
            )
            .then((b) {
          if (!mounted) return;
          setState(() {
            _imgBytes = b;
            _imgLoading = false;
          });
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final blob = widget.item.payload['blob_id'] is String ? widget.item.payload['blob_id'] as String : '';
    final ready = blob.isNotEmpty;
    final cached = ready && widget.sync.isBlobCached(blob, expectedSize: widget.item.fileSize);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.item.displayTitle, style: tt.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                if (widget.item.fileSize != null) formatFileSize(widget.item.fileSize),
                if (ready) (cached ? context.t('已缓存到本地', 'Cached locally') : context.t('云端按需下载', 'Cloud on-demand')),
              ].join(' · '),
              style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: M3Tokens.tabular),
            ),
            if (_imgLoading) ...[
              const SizedBox(height: 16),
              const SizedBox(height: 140, child: Center(child: CircularProgressIndicator())),
            ] else if (_imgBytes != null && _imgBytes!.isNotEmpty) ...[
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.memory(_imgBytes!, fit: BoxFit.contain),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (ready)
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);
                      final res = await widget.sync.saveFileToDevice(widget.item, directToDownloads: true);
                      if (context.mounted) showFileSaveSnackBar(context, widget.sync, widget.item, res);
                    },
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(context.t('下载', 'Download')),
                  ),
                if (ready && !kIsWeb && supportsDesktopSaveDialog)
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      Navigator.pop(context);
                      final res = await widget.sync.saveFileToDevice(widget.item, directToDownloads: false);
                      if (context.mounted) showFileSaveSnackBar(context, widget.sync, widget.item, res);
                    },
                    icon: const Icon(Icons.save_as_outlined, size: 18),
                    label: Text(context.t('另存为', 'Save as')),
                  ),
                if (ready && !kIsWeb)
                  OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);
                      final msg = await widget.sync.openSavedFile(widget.item);
                      if (msg != null && context.mounted) {
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                      }
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(context.t('系统打开', 'Open')),
                  ),
                if (!ready)
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);
                      final msg = await widget.sync.reattachFileBytes(widget.item);
                      if (msg != null && context.mounted) {
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                      }
                    },
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(context.t('重新上传', 'Re-upload')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
