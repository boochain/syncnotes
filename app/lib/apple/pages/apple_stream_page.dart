import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../m3/m3_components.dart';
import '../../pages/inbox_actions.dart';
import '../../pages/trash_page.dart';
import '../../platform/save_file.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../sync/transfers.dart';
import '../../tasks/model.dart';
import '../../widgets/ui.dart';
import '../apple_components.dart';
import '../apple_theme.dart';

enum _AppleStreamFilter { all, messages, notes, files, folders, done }

enum _AppleMsgAction { save, trash }

enum _AppleFileAction { download, saveAs, open, reupload }

/// Authentic Apple Notes / Messages Stream workspace with inset grouped list,
/// sliding segmented filters, folder breadcrumbs, and frosted iMessage composer.
class AppleStreamPage extends StatefulWidget {
  const AppleStreamPage({
    super.key,
    required this.onOpenNote,
    required this.onOpenTask,
  });

  final void Function(Item page) onOpenNote;
  final void Function(Item task) onOpenTask;

  @override
  State<AppleStreamPage> createState() => AppleStreamPageState();
}

class AppleStreamPageState extends State<AppleStreamPage> {
  _AppleStreamFilter _filter = _AppleStreamFilter.all;
  String? _folderId;
  bool _gridView = false;
  bool _sending = false;
  String _query = '';
  final _searchCtl = TextEditingController();
  final _captureCtl = TextEditingController();
  final _captureFocus = FocusNode();

  String? _effectiveFolderId(SyncController? sync) {
    final id = _folderId;
    if (id == null || sync == null) return null;
    final folder = sync.items[id];
    if (folder == null || folder.lifecycle != Lifecycle.active || !folder.isFolder) return null;
    return id;
  }

  bool handleBack() {
    if (!mounted) return false;
    final sync = AppScope.maybeOf(context);
    final curId = _effectiveFolderId(sync);
    if (curId != null) {
      final parentId = sync?.items[curId]?.parentId;
      final parentItem = parentId == null ? null : sync?.items[parentId];
      setState(() {
        _folderId = parentItem != null && parentItem.lifecycle == Lifecycle.active && parentItem.isFolder
            ? parentItem.id
            : null;
      });
      return true;
    }
    if (_query.isNotEmpty) {
      setState(() {
        _searchCtl.clear();
        _query = '';
      });
      return true;
    }
    return false;
  }

  void openSearchResult(Item item) {
    final sync = AppScope.maybeOf(context);
    if (sync == null || !mounted) return;
    if (item.isFolder) {
      setState(() => _folderId = item.id);
    } else if (item.isNoteLike) {
      widget.onOpenNote(item);
    } else if (TaskRecord.isTaskItem(item)) {
      widget.onOpenTask(item);
    } else if (item.isFile) {
      unawaited(_showFileSheet(sync, item));
    } else {
      unawaited(_showMessageSheet(sync, item));
    }
  }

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
    final parentId = _effectiveFolderId(sync);
    setState(() {
      _sending = true;
      if (_filter != _AppleStreamFilter.all && _filter != _AppleStreamFilter.messages) {
        _filter = _AppleStreamFilter.all;
      }
    });
    try {
      await sync.enqueueRecord(
        text: text,
        parentId: parentId,
        payload: const {'unread': false, 'done': false, 'priority': 'default'},
      );
      _captureCtl.clear();
      if (mounted) _captureFocus.requestFocus();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _uploadFiles(SyncController sync) async {
    final msg = await sync.pickAndUploadFiles(parentId: _effectiveFolderId(sync));
    if (msg != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _createNote(SyncController sync) async {
    final title = await showAppleTextPrompt(
      context: context,
      title: context.t('新建笔记页面', 'New Note'),
      hint: context.t('输入标题…', 'Note title…'),
      confirmLabel: context.t('创建', 'Create'),
    );
    if (title == null || !mounted) return;
    final item = await sync.createNote(title: title, parentId: _effectiveFolderId(sync));
    if (mounted) widget.onOpenNote(item);
  }

  Future<void> _createFolder(SyncController sync) async {
    final name = await showAppleTextPrompt(
      context: context,
      title: context.t('新建文件夹', 'New Folder'),
      hint: context.t('输入文件夹名称…', 'Folder name…'),
      confirmLabel: context.t('创建', 'Create'),
    );
    if (name == null || !mounted) return;
    await sync.createFolder(name: name, parentId: _effectiveFolderId(sync));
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

  Future<void> _showMessageSheet(SyncController sync, Item item) async {
    final ctl = TextEditingController(text: item.bodyText);
    final res = await showAppleAdaptiveSheet<(_AppleMsgAction, String?)>(
      context: context,
      maxDialogWidth: 480,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.viewInsetsOf(ctx).bottom + 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(ctx.t('编辑记录', 'Edit Entry'), style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              TextField(controller: ctl, minLines: 3, maxLines: 8, autofocus: true),
              const SizedBox(height: 14),
              Row(
                children: [
                  AppleButton(
                    tone: AppleButtonTone.destructive,
                    icon: CupertinoIcons.trash,
                    label: ctx.t('删除', 'Trash'),
                    onPressed: () => Navigator.pop(ctx, (_AppleMsgAction.trash, null)),
                  ),
                  const Spacer(),
                  AppleButton(
                    tone: AppleButtonTone.plain,
                    label: ctx.t('取消', 'Cancel'),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                  const SizedBox(width: 8),
                  AppleButton(
                    label: ctx.t('保存', 'Save'),
                    onPressed: () => Navigator.pop(ctx, (_AppleMsgAction.save, ctl.text)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    ctl.dispose();
    if (res == null || !mounted) return;
    if (res.$1 == _AppleMsgAction.trash) {
      await sync.trashItem(item.id);
      if (mounted) showTrashUndoBar(context, sync, [item.id]);
      return;
    }
    final next = res.$2?.trim() ?? '';
    if (next.isNotEmpty && next != item.bodyText) {
      await sync.enqueueUpdate(item.id, payload: {'text': next});
    }
  }

  Future<void> _showFileSheet(SyncController sync, Item item) async {
    final blobRaw = item.payload['blob_id'];
    final ready = blobRaw is String && blobRaw.isNotEmpty;
    final action = await showAppleAdaptiveSheet<_AppleFileAction>(
      context: context,
      maxDialogWidth: 460,
      builder: (ctx) {
        final pal = ApplePalette.of(ctx);
        final tt = Theme.of(ctx).textTheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AppleIconBadge(icon: CupertinoIcons.doc_fill, color: pal.teal, size: 36, iconSize: 18),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.displayTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.titleMedium),
                          Text(
                            formatFileSize(item.fileSize ?? 0),
                            style: tt.bodySmall?.copyWith(color: pal.secondaryLabel, fontFeatures: AppleTokens.tabular),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (ready)
                      AppleButton(
                        icon: CupertinoIcons.cloud_download,
                        label: ctx.t('下载', 'Download'),
                        onPressed: () => Navigator.pop(ctx, _AppleFileAction.download),
                      ),
                    if (ready && !kIsWeb && supportsDesktopSaveDialog)
                      AppleButton(
                        tone: AppleButtonTone.tinted,
                        icon: CupertinoIcons.folder,
                        label: ctx.t('另存为', 'Save As'),
                        onPressed: () => Navigator.pop(ctx, _AppleFileAction.saveAs),
                      ),
                    if (ready && !kIsWeb)
                      AppleButton(
                        tone: AppleButtonTone.gray,
                        icon: CupertinoIcons.arrow_up_right_square,
                        label: ctx.t('打开', 'Open'),
                        onPressed: () => Navigator.pop(ctx, _AppleFileAction.open),
                      ),
                    if (!ready)
                      AppleButton(
                        icon: CupertinoIcons.cloud_upload,
                        label: ctx.t('重新上传', 'Re-upload'),
                        onPressed: () => Navigator.pop(ctx, _AppleFileAction.reupload),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _AppleFileAction.download:
        final res = await sync.saveFileToDevice(item, directToDownloads: true);
        if (mounted) showFileSaveSnackBar(context, sync, item, res);
      case _AppleFileAction.saveAs:
        final res = await sync.saveFileToDevice(item, directToDownloads: false);
        if (mounted) showFileSaveSnackBar(context, sync, item, res);
      case _AppleFileAction.open:
        final msg = await sync.openSavedFile(item);
        if (msg != null && mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
        }
      case _AppleFileAction.reupload:
        final msg = await sync.reattachFileBytes(item);
        if (msg != null && mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
        }
    }
  }

  Future<void> _showItemMenu(SyncController sync, Item item, Offset? anchor) async {
    final pal = ApplePalette.of(context);
    final entries = <PopupMenuEntry<String>>[
      PopupMenuItem(
        value: 'done',
        child: OpticalText(item.done ? context.t('标为未完成', 'Mark incomplete') : context.t('标为已完成', 'Mark done')),
      ),
      PopupMenuItem(
        value: 'pin',
        child: OpticalText(isPinned(item) ? context.t('取消置顶', 'Unpin') : context.t('置顶', 'Pin to top')),
      ),
      if (item.isNoteLike || item.isFolder)
        PopupMenuItem(value: 'rename', child: OpticalText(context.t('重命名', 'Rename'))),
      if (item.isFile)
        PopupMenuItem(value: 'download', child: OpticalText(context.t('下载文件', 'Download'))),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: 'trash',
        child: OpticalText(context.t('移入回收站', 'Move to Trash'), style: TextStyle(color: pal.red)),
      ),
    ];
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final pos = anchor ?? overlay.size.center(Offset.zero);
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, overlay.size.width - pos.dx, overlay.size.height - pos.dy),
      items: entries,
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case 'done':
        await sync.enqueueUpdate(item.id, payload: {'done': !item.done});
      case 'pin':
        await sync.enqueueUpdate(item.id, payload: {'pinned': !isPinned(item)});
      case 'rename':
        final next = await showAppleTextPrompt(
          context: context,
          title: context.t('重命名', 'Rename'),
          hint: context.t('输入新名称', 'New name'),
          initialValue: item.displayTitle,
        );
        if (next != null && mounted) {
          await sync.enqueueUpdate(item.id, payload: {item.isFolder ? 'name' : 'title': next});
        }
      case 'download':
        final res = await sync.saveFileToDevice(item, directToDownloads: true);
        if (mounted) showFileSaveSnackBar(context, sync, item, res);
      case 'trash':
        await sync.trashItem(item.id);
        if (mounted) showTrashUndoBar(context, sync, [item.id]);
    }
  }

  List<Item> _filteredItems(SyncController? sync, String? effectiveFolderId) {
    if (sync == null) return const [];
    final q = _query.trim().toLowerCase();
    final rows = sync.items.values.where((item) {
      if (item.lifecycle != Lifecycle.active) return false;
      if (item.type == 'profile' || item.type == 'block' || isTemplate(item)) return false;
      if (isCalendarType(item.type) || TaskRecord.isTaskItem(item)) return false;
      if (item.isFile && sync.transfers.activeUploadForItem(item.id) != null) return false;
      if (q.isEmpty) {
        if ((item.parentId ?? '') != (effectiveFolderId ?? '')) return false;
      } else {
        if (!matchesQuery(item, q) && !blockTextMatches(item, sync.items, q)) return false;
      }
      return switch (_filter) {
        _AppleStreamFilter.all => !item.done,
        _AppleStreamFilter.messages => item.type == 'message' && !item.done,
        _AppleStreamFilter.notes => item.isNoteLike && !item.done,
        _AppleStreamFilter.files => item.isFile && !item.done,
        _AppleStreamFilter.folders => item.isFolder && !item.done,
        _AppleStreamFilter.done => item.done,
      };
    }).toList();
    rows.sort((a, b) {
      if (isPinned(a) != isPinned(b)) return isPinned(a) ? -1 : 1;
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return rows;
  }

  List<Item> _folderTrail(Map<String, Item> items, String folderId) {
    final trail = <Item>[];
    final visited = <String>{};
    String? cur = folderId;
    while (cur != null && visited.add(cur)) {
      final it = items[cur];
      if (it == null || it.lifecycle != Lifecycle.active || !it.isFolder) break;
      trail.add(it);
      cur = it.parentId;
    }
    return trail.reversed.toList();
  }

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = AppleTokens.isCompact(context);
    final effectiveFolderId = _effectiveFolderId(sync);
    final items = _filteredItems(sync, effectiveFolderId);
    final crumbs = sync == null || effectiveFolderId == null
        ? const <Item>[]
        : _folderTrail(sync.items, effectiveFolderId);
    final activeUploads = sync == null
        ? const <TransferJob>[]
        : sync.transfers.jobs
            .where((j) => j.direction == TransferDirection.upload && j.phase != TransferPhase.done)
            .toList();

    return Stack(
      key: const Key('applePageStream'),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 16 : 28, compact ? 10 : 18, compact ? 16 : 28, 10),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1020),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              effectiveFolderId == null
                                  ? context.t('信息流', 'Stream')
                                  : (sync?.items[effectiveFolderId]?.displayTitle ?? context.t('文件夹', 'Folder')),
                              style: tt.headlineMedium,
                            ),
                          ),
                          if (!compact) ...[
                            SizedBox(
                              width: 220,
                              child: AppleSearchField(
                                controller: _searchCtl,
                                hintText: context.t('搜索信息流…', 'Search…'),
                                onChanged: (v) => setState(() => _query = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          IconButton(
                            tooltip: _gridView ? context.t('列表视图', 'List view') : context.t('卡片视图', 'Gallery view'),
                            icon: Icon(
                              _gridView ? CupertinoIcons.list_bullet : CupertinoIcons.square_grid_2x2,
                              size: 19,
                              color: pal.accent,
                            ),
                            onPressed: () => setState(() => _gridView = !_gridView),
                          ),
                          if (sync != null && !compact) ...[
                            const SizedBox(width: 4),
                            AppleButton(
                              tone: AppleButtonTone.tinted,
                              icon: CupertinoIcons.doc_text,
                              label: context.t('新建笔记', 'Note'),
                              onPressed: () => unawaited(_createNote(sync)),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      AppleSlidingSegmented<_AppleStreamFilter>(
                        selected: _filter,
                        onSelected: (v) => setState(() => _filter = v),
                        options: [
                          AppleSegmentOption(value: _AppleStreamFilter.all, label: context.t('全部', 'All')),
                          AppleSegmentOption(value: _AppleStreamFilter.messages, label: context.t('速记', 'Notes')),
                          AppleSegmentOption(value: _AppleStreamFilter.notes, label: context.t('文档', 'Pages')),
                          AppleSegmentOption(value: _AppleStreamFilter.files, label: context.t('文件', 'Files')),
                          AppleSegmentOption(value: _AppleStreamFilter.folders, label: context.t('文件夹', 'Folders')),
                          AppleSegmentOption(value: _AppleStreamFilter.done, label: context.t('已完成', 'Done')),
                        ],
                      ),
                      if (crumbs.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            AppleButton(
                              tone: AppleButtonTone.plain,
                              height: 28,
                              icon: CupertinoIcons.folder,
                              label: context.t('根目录', 'Root'),
                              onPressed: () => setState(() => _folderId = null),
                            ),
                            for (final c in crumbs) ...[
                              Icon(CupertinoIcons.chevron_forward, size: 12, color: pal.tertiaryLabel),
                              AppleButton(
                                tone: AppleButtonTone.plain,
                                height: 28,
                                label: c.displayTitle,
                                onPressed: c.id == effectiveFolderId ? null : () => setState(() => _folderId = c.id),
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
            Expanded(
              child: items.isEmpty && activeUploads.isEmpty
                  ? AppleEmptyState(
                      icon: CupertinoIcons.tray,
                      title: context.t('这里还没有内容', 'Nothing here yet'),
                      message: context.t('在下方输入速记，或新建笔记页面与上传加密文件。', 'Capture a quick note below or create a page.'),
                      action: sync == null
                          ? null
                          : AppleButton(
                              icon: CupertinoIcons.doc_text,
                              label: context.t('新建笔记页面', 'New Note'),
                              onPressed: () => unawaited(_createNote(sync)),
                            ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 16 : 28,
                        6,
                        compact ? 16 : 28,
                        AppleTokens.pageBottomPadding(context) + 74,
                      ),
                      children: [
                        Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1020),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (activeUploads.isNotEmpty) ...[
                                  AppleGroupedSection(
                                    header: context.t('正在上传 · ${activeUploads.length}', 'Uploading · ${activeUploads.length}'),
                                    children: [
                                      for (final job in activeUploads)
                                        Padding(
                                          padding: const EdgeInsets.all(14),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(child: Text(job.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleSmall)),
                                                  Text('${(job.fraction * 100).round()}%', style: tt.labelSmall?.copyWith(fontFeatures: AppleTokens.tabular)),
                                                ],
                                              ),
                                              const SizedBox(height: 6),
                                              LinearProgressIndicator(value: job.fraction > 0 ? job.fraction : null),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                if (_gridView)
                                  LayoutBuilder(
                                    builder: (_, box) {
                                      final cols = box.maxWidth >= 780 ? 3 : 2;
                                      return Column(
                                        children: [
                                          for (var i = 0; i < items.length; i += cols) ...[
                                            if (i > 0) const SizedBox(height: 12),
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                for (var k = 0; k < cols; k++) ...[
                                                  if (k > 0) const SizedBox(width: 12),
                                                  Expanded(
                                                    child: i + k < items.length
                                                        ? _buildGridCard(context, sync, items[i + k])
                                                        : const SizedBox.shrink(),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                        ],
                                      );
                                    },
                                  )
                                else
                                  AppleGroupedSection(
                                    dividerIndent: 54,
                                    children: [
                                      for (final item in items) _buildListRow(context, sync, item),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
        // Bottom Frosted iMessage-style Quick-Capture Capsule
        if (sync != null)
          Positioned(
            left: compact ? 14 : 28,
            right: compact ? 14 : 28,
            bottom: compact ? AppleTokens.tabBarHeight + MediaQuery.paddingOf(context).bottom + 10 : 18,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: AppleFrostSurface(
                  borderRadius: BorderRadius.circular(AppleTokens.rPill),
                  tintColor: pal.card,
                  border: Border.all(color: pal.stroke, width: 0.75),
                  shadows: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: pal.isDark ? 0.32 : 0.09),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                  padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                  child: Row(
                    children: [
                      PopupMenuButton<String>(
                        tooltip: context.t('更多新建', 'More'),
                        onSelected: (v) {
                          if (v == 'note') unawaited(_createNote(sync));
                          if (v == 'file') unawaited(_uploadFiles(sync));
                          if (v == 'folder') unawaited(_createFolder(sync));
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(value: 'note', child: OpticalText(ctx.t('新建笔记页面', 'New note page'))),
                          PopupMenuItem(value: 'file', child: OpticalText(ctx.t('上传加密文件', 'Upload files'))),
                          PopupMenuItem(value: 'folder', child: OpticalText(ctx.t('新建文件夹', 'New folder'))),
                        ],
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(color: pal.fill, shape: BoxShape.circle),
                          child: Icon(CupertinoIcons.plus, size: 18, color: pal.accent),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('appleQuickCaptureField'),
                          controller: _captureCtl,
                          focusNode: _captureFocus,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => unawaited(_sendQuickMessage(sync)),
                          style: tt.bodyMedium,
                          decoration: InputDecoration(
                            isCollapsed: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: context.t('快速记录想法，回车发送…', 'Quick note, press Enter to send…'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: pal.accent,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const Key('appleQuickSendBtn'),
                          onTap: _sending ? null : () => unawaited(_sendQuickMessage(sync)),
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(CupertinoIcons.arrow_up, size: 17, color: Colors.white),
                          ),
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
  }

  (IconData, Color) _kindVisual(Item item, ApplePalette pal) {
    if (item.isFolder) return (CupertinoIcons.folder_fill, pal.indigo);
    if (item.isNoteLike) return (CupertinoIcons.doc_text_fill, pal.orange);
    if (item.isFile) return (CupertinoIcons.doc_fill, pal.teal);
    return (CupertinoIcons.chat_bubble_fill, pal.accent);
  }

  Widget _buildListRow(BuildContext context, SyncController? sync, Item item) {
    final pal = ApplePalette.of(context);
    final (icon, color) = _kindVisual(item, pal);
    final rel = m3RelativeTime(DateTime.fromMillisecondsSinceEpoch(item.updatedAt));
    final subtitle = item.isFile
        ? formatFileSize(item.fileSize ?? 0)
        : (item.isNoteLike ? (item.bodyText.trim().isEmpty ? typeLabel(item.type) : item.bodyText.trim()) : null);
    return GestureDetector(
      onSecondaryTapDown: sync == null ? null : (d) => unawaited(_showItemMenu(sync, item, d.globalPosition)),
      child: AppleListRow(
        leading: AppleIconBadge(icon: icon, color: color, size: 28, iconSize: 15),
        title: item.displayTitle,
        subtitle: subtitle,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isPinned(item)) ...[
              Icon(CupertinoIcons.pin_fill, size: 13, color: pal.orange),
              const SizedBox(width: 6),
            ],
            Text(
              rel,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: pal.tertiaryLabel,
                fontFeatures: AppleTokens.tabular,
              ),
            ),
          ],
        ),
        showChevron: item.isFolder || item.isNoteLike,
        onTap: sync == null ? null : () => unawaited(_openItem(sync, item)),
      ),
    );
  }

  Widget _buildGridCard(BuildContext context, SyncController? sync, Item item) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final (icon, color) = _kindVisual(item, pal);
    return GestureDetector(
      onSecondaryTapDown: sync == null ? null : (d) => unawaited(_showItemMenu(sync, item, d.globalPosition)),
      child: AppleCard(
        padding: const EdgeInsets.all(14),
        onTap: sync == null ? null : () => unawaited(_openItem(sync, item)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppleIconBadge(icon: icon, color: color, size: 26, iconSize: 14),
                const Spacer(),
                Text(
                  m3RelativeTime(DateTime.fromMillisecondsSinceEpoch(item.updatedAt)),
                  style: tt.labelSmall?.copyWith(color: pal.tertiaryLabel, fontFeatures: AppleTokens.tabular),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(item.displayTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.titleSmall),
            if (item.bodyText.trim().isNotEmpty && item.bodyText.trim() != item.displayTitle.trim()) ...[
              const SizedBox(height: 4),
              Text(
                item.bodyText.trim(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
