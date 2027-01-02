import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../editor/page_editor.dart';
import '../../l10n/strings.dart';
import '../../pages/inbox_actions.dart';
import '../../pages/trash_page.dart';
import '../../platform/save_file.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../tasks/model.dart';
import '../../widgets/ui.dart';
import '../studio_primitives.dart';
import '../studio_theme.dart';

enum _NoteFilter { all, notes, quick, folders, done }

/// Authentic Apple Notes / Bear / Craft 3-Column Master-Detail Workspace:
/// - Desktop (>= 860px): Master List (316px, search + filter + inline quick-capture)
///   paired directly with the LIVE right-pane Note Block Editor / Quick-Note Editor /
///   File Quick-Look (with 1-click Focus Mode expand). ZERO empty oceans!
/// - Mobile (< 860px): Clean full-width Apple Notes list; tap pushes full-screen editor.
class StudioNotesView extends StatefulWidget {
  const StudioNotesView({
    super.key,
    this.initialSelectedId,
    required this.onOpenNoteMobile,
    required this.onOpenSearch,
  });

  final String? initialSelectedId;
  final void Function(Item note) onOpenNoteMobile;
  final VoidCallback onOpenSearch;

  @override
  State<StudioNotesView> createState() => StudioNotesViewState();
}

class StudioNotesViewState extends State<StudioNotesView> {
  _NoteFilter _filter = _NoteFilter.all;
  String? _folderId;
  late String? _selectedId = widget.initialSelectedId;
  bool _focusExpanded = false;
  bool _sending = false;
  String _query = '';
  final _searchCtl = TextEditingController();
  final _captureCtl = TextEditingController();
  final _captureFocus = FocusNode();
  final _editorKey = GlobalKey<PageEditorState>();

  void selectItem(Item item) {
    if (!mounted) return;
    if (item.isFolder) {
      setState(() => _folderId = item.id);
    } else {
      setState(() {
        _selectedId = item.id;
        _folderId = item.parentId;
      });
    }
  }

  Future<void> flushEditor() async {
    await _editorKey.currentState?.flush();
  }

  bool handleBack() {
    if (!mounted) return false;
    if (_focusExpanded) {
      setState(() => _focusExpanded = false);
      return true;
    }
    final sync = AppScope.maybeOf(context);
    final cur = _effectiveFolderId(sync);
    if (cur != null) {
      final parent = sync?.items[cur]?.parentId;
      final pItem = parent == null ? null : sync?.items[parent];
      setState(() => _folderId = (pItem != null && pItem.lifecycle == Lifecycle.active && pItem.isFolder) ? pItem.id : null);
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

  @override
  void dispose() {
    _searchCtl.dispose();
    _captureCtl.dispose();
    _captureFocus.dispose();
    super.dispose();
  }

  String? _effectiveFolderId(SyncController? sync) {
    final id = _folderId;
    if (id == null || sync == null) return null;
    final it = sync.items[id];
    if (it == null || it.lifecycle != Lifecycle.active || !it.isFolder) return null;
    return id;
  }

  List<Item> _folderTrail(Map<String, Item> items, String folderId) {
    final out = <Item>[];
    final seen = <String>{};
    String? cur = folderId;
    while (cur != null && seen.add(cur)) {
      final it = items[cur];
      if (it == null || it.lifecycle != Lifecycle.active || !it.isFolder) break;
      out.add(it);
      cur = it.parentId;
    }
    return out.reversed.toList();
  }

  List<Item> _itemsForView(SyncController? sync, String? folderId) {
    if (sync == null) return const [];
    final q = _query.trim().toLowerCase();
    final rows = <Item>[];
    for (final item in sync.items.values) {
      if (item.lifecycle != Lifecycle.active) continue;
      if (item.type == 'profile' || item.type == 'block' || isTemplate(item)) continue;
      if (isCalendarType(item.type) || TaskRecord.isTaskItem(item)) continue;
      if (item.isFile && sync.transfers.activeUploadForItem(item.id) != null) continue;
      if (q.isEmpty) {
        if (folderId == null) {
          if (!isInboxRoot(item, sync.items)) continue;
        } else if (item.parentId != folderId) {
          continue;
        }
      } else {
        if (!matchesQuery(item, q) && !blockTextMatches(item, sync.items, q)) continue;
      }
      final ok = switch (_filter) {
        _NoteFilter.all => !item.done,
        _NoteFilter.notes => item.isNoteLike && !item.done,
        _NoteFilter.quick => item.isMessage && !item.done,
        _NoteFilter.folders => item.isFolder,
        _NoteFilter.done => item.done,
      };
      if (ok) rows.add(item);
    }
    rows.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      if (isPinned(a) != isPinned(b)) return isPinned(a) ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return rows;
  }

  Future<void> _sendQuick(SyncController sync) async {
    final text = _captureCtl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final created = await sync.enqueueRecord(
        text: text,
        parentId: _effectiveFolderId(sync),
        payload: const {'unread': false, 'done': false, 'priority': 'default'},
      );
      _captureCtl.clear();
      if (mounted) {
        setState(() {
          if (_filter != _NoteFilter.all && _filter != _NoteFilter.quick) _filter = _NoteFilter.all;
          _selectedId = created.id;
        });
        _captureFocus.requestFocus();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _createNote(SyncController sync, {required bool isSplit}) async {
    final item = await sync.createNote(
      title: context.t('无标题笔记', 'Untitled'),
      parentId: _effectiveFolderId(sync),
    );
    if (!mounted) return;
    if (isSplit) {
      setState(() => _selectedId = item.id);
    } else {
      widget.onOpenNoteMobile(item);
    }
  }

  Future<void> _createFolder(SyncController sync) async {
    final name = await showStudioTextPrompt(
      context: context,
      title: context.t('新建文件夹', 'New Folder'),
      hint: context.t('文件夹名称', 'Folder name'),
      confirmLabel: context.t('创建', 'Create'),
    );
    if (name == null || !mounted) return;
    await sync.createFolder(name: name, parentId: _effectiveFolderId(sync));
  }

  Future<void> _showItemMenu(SyncController sync, Item item, Offset pos) async {
    final p = StudioPalette.of(context);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, overlay.size.width - pos.dx, overlay.size.height - pos.dy),
      items: [
        PopupMenuItem(value: 'pin', child: OpticalText(isPinned(item) ? context.t('取消置顶', 'Unpin') : context.t('置顶', 'Pin'))),
        PopupMenuItem(value: 'done', child: OpticalText(item.done ? context.t('标为未完成', 'Mark active') : context.t('归档完成', 'Mark done'))),
        if (item.isNoteLike || item.isFolder)
          PopupMenuItem(value: 'rename', child: OpticalText(context.t('重命名', 'Rename'))),
        if (item.isMessage)
          PopupMenuItem(value: 'promote', child: OpticalText(context.t('转为笔记页面', 'Convert to note page'))),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'trash',
          child: OpticalText(context.t('移入回收站', 'Move to Trash'), style: TextStyle(color: p.danger)),
        ),
      ],
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case 'pin':
        await sync.enqueueUpdate(item.id, payload: {'pinned': !isPinned(item)});
      case 'done':
        await sync.enqueueUpdate(item.id, payload: {'done': !item.done});
      case 'rename':
        final next = await showStudioTextPrompt(
          context: context,
          title: context.t('重命名', 'Rename'),
          hint: context.t('输入新名称', 'New name'),
          initialValue: item.displayTitle,
        );
        if (next != null && mounted) {
          await sync.enqueueUpdate(item.id, payload: {item.isFolder ? 'name' : 'title': next});
        }
      case 'promote':
        final promoted = await sync.createNote(
          title: item.bodyText.split('\n').first.trim().isEmpty ? context.t('无标题笔记', 'Untitled') : item.bodyText.split('\n').first.trim(),
          parentId: item.parentId,
        );
        await sync.enqueueUpdate(promoted.id, payload: {'body': item.bodyText});
        if (mounted) setState(() => _selectedId = promoted.id);
      case 'trash':
        if (_selectedId == item.id) setState(() => _selectedId = null);
        await sync.trashItem(item.id);
        if (mounted) showTrashUndoBar(context, sync, [item.id]);
    }
  }

  String _previewOf(Item item) {
    if (item.isFolder) return context.t('文件夹', 'Folder');
    if (item.isFile) return formatFileSize(item.fileSize ?? 0);
    final title = item.displayTitle.trim();
    for (final line in item.bodyText.split('\n')) {
      final t = line.trim();
      if (t.isNotEmpty && t != title) return t;
    }
    return item.isNoteLike ? context.t('空白笔记', 'Empty note') : '';
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final sync = AppScope.maybeOf(context);
    final compact = StudioTokens.isCompact(context);
    final folderId = _effectiveFolderId(sync);
    final items = _itemsForView(sync, folderId);
    final crumbs = (sync == null || folderId == null) ? const <Item>[] : _folderTrail(sync.items, folderId);

    return LayoutBuilder(
      builder: (context, box) {
        final isSplit = box.maxWidth >= StudioTokens.splitDetailBreak;
        Item? activeItem;
        if (sync != null) {
          if (_selectedId != null) {
            final cand = sync.items[_selectedId!];
            if (cand != null && cand.lifecycle == Lifecycle.active && !cand.isFolder) {
              activeItem = cand;
            }
          }
          if (activeItem == null && isSplit) {
            activeItem = items.where((i) => !i.isFolder).firstOrNull;
          }
        }

        final masterPane = Container(
          key: const Key('studioPageNotes'),
          color: isSplit ? p.listPane : p.canvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Single unified Master List header (omitted at mobile root to avoid duplicating mobile top bar)
              if (!compact || folderId != null)
                Container(
                  height: StudioTokens.headerHeight,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: isSplit ? p.listPane : p.canvas,
                    border: Border(bottom: BorderSide(color: p.divider)),
                  ),
                  child: Row(
                    children: [
                      if (folderId != null) ...[
                        StudioIconButton(
                          icon: CupertinoIcons.chevron_left,
                          tooltip: context.t('返回上一级', 'Up'),
                          onPressed: handleBack,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: OpticalText(
                          folderId == null
                              ? context.t('笔记与收件箱', 'Notes & Inbox')
                              : (sync?.items[folderId]?.displayTitle ?? context.t('文件夹', 'Folder')),
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.ink),
                        ),
                      ),
                      if (sync != null) ...[
                        if (isSplit && activeItem != null && activeItem.isNoteLike) ...[
                          StudioIconButton(
                            tooltip: context.t('专注全宽编辑', 'Focus mode'),
                            icon: CupertinoIcons.arrow_up_left_arrow_down_right,
                            onPressed: () => setState(() => _focusExpanded = true),
                          ),
                          const SizedBox(width: 2),
                        ],
                        StudioIconButton(
                          tooltip: context.t('新建文件夹', 'New Folder'),
                          icon: CupertinoIcons.folder_badge_plus,
                          onPressed: () => unawaited(_createFolder(sync)),
                        ),
                        const SizedBox(width: 2),
                        StudioIconButton(
                          key: const Key('studioNewNoteBtn'),
                          tooltip: context.t('新建笔记页面', 'New Note'),
                          icon: CupertinoIcons.square_pencil,
                          active: true,
                          onPressed: () => unawaited(_createNote(sync, isSplit: isSplit)),
                        ),
                      ],
                    ],
                  ),
                ),
              // Compact search + monochrome filter tabs
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: StudioSearchInput(
                            controller: _searchCtl,
                            hint: context.t('筛选笔记与速记…', 'Filter notes…'),
                            onChanged: (v) => setState(() => _query = v),
                          ),
                        ),
                        if (compact && folderId == null && sync != null) ...[
                          const SizedBox(width: 6),
                          StudioIconButton(
                            tooltip: context.t('新建文件夹', 'New Folder'),
                            icon: CupertinoIcons.folder_badge_plus,
                            size: 32,
                            onPressed: () => unawaited(_createFolder(sync)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (f, lbl) in [
                            (_NoteFilter.all, context.t('全部', 'All')),
                            (_NoteFilter.notes, context.t('文档', 'Notes')),
                            (_NoteFilter.quick, context.t('速记', 'Quick')),
                            (_NoteFilter.folders, context.t('文件夹', 'Folders')),
                            (_NoteFilter.done, context.t('归档', 'Done')),
                          ]) ...[
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Material(
                                color: _filter == f ? p.selected : Colors.transparent,
                                borderRadius: BorderRadius.circular(p.controlRadius),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => setState(() => _filter = f),
                                  hoverColor: p.hover,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                    child: OpticalText(
                                      lbl,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: _filter == f ? FontWeight.w600 : FontWeight.w500,
                                        color: _filter == f ? p.accent : p.ink2,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (crumbs.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          InkWell(
                            onTap: () => setState(() => _folderId = null),
                            child: Text(context.t('根目录', 'Root'), style: TextStyle(fontSize: 11.5, color: p.accent)),
                          ),
                          for (final c in crumbs) ...[
                            Icon(CupertinoIcons.chevron_forward, size: 10, color: p.ink3),
                            InkWell(
                              onTap: c.id == folderId ? null : () => setState(() => _folderId = c.id),
                              child: Text(
                                c.displayTitle,
                                style: TextStyle(fontSize: 11.5, color: c.id == folderId ? p.ink2 : p.accent),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 1, color: p.divider),
              // Scannable Note/Inbox Master List
              Expanded(
                child: items.isEmpty
                    ? StudioEmpty(
                        icon: CupertinoIcons.doc_text,
                        title: context.t('暂无笔记或速记', 'No notes yet'),
                        subtitle: context.t('点击右上角新建笔记，或在下方输入速记。', 'Create a note or capture a thought below.'),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.only(bottom: compact ? 12 : 8),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => Divider(height: 1, indent: 14, color: p.divider),
                        itemBuilder: (_, idx) {
                          final item = items[idx];
                          final selected = isSplit && activeItem?.id == item.id;
                          final preview = _previewOf(item);
                          return GestureDetector(
                            onSecondaryTapDown: sync == null ? null : (d) => unawaited(_showItemMenu(sync, item, d.globalPosition)),
                            child: Material(
                              color: selected ? p.selected : Colors.transparent,
                              child: InkWell(
                                key: Key('studioNoteRow-${item.id}'),
                                hoverColor: p.hover,
                                onTap: () async {
                                  if (sync != null) unawaited(sync.markItemRead(item, unread: false));
                                  if (item.isFolder) {
                                    setState(() => _folderId = item.id);
                                    return;
                                  }
                                  if (isSplit) {
                                    await _editorKey.currentState?.flush();
                                    if (mounted) setState(() => _selectedId = item.id);
                                  } else {
                                    widget.onOpenNoteMobile(item);
                                  }
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border(
                                      left: BorderSide(
                                        color: selected ? p.accent : Colors.transparent,
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                  padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            item.isFolder
                                                ? CupertinoIcons.folder
                                                : item.isFile
                                                    ? CupertinoIcons.paperclip
                                                    : item.isNoteLike
                                                        ? CupertinoIcons.doc_text
                                                        : CupertinoIcons.text_quote,
                                            size: 13.5,
                                            color: selected ? p.accent : p.ink3,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              item.displayTitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: p.ink,
                                              ),
                                            ),
                                          ),
                                          if (isPinned(item)) ...[
                                            const SizedBox(width: 4),
                                            Icon(CupertinoIcons.pin, size: 11, color: p.accent),
                                          ],
                                        ],
                                      ),
                                      if (preview.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          preview,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 12.5, color: p.ink2, height: 1.35),
                                        ),
                                      ],
                                      const SizedBox(height: 5),
                                      Text(
                                        '${studioRelativeTime(DateTime.fromMillisecondsSinceEpoch(item.updatedAt))} · ${typeLabel(item.type)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.ink3,
                                          fontFeatures: StudioTokens.tabular,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              // Subtle docked quick-capture input INSIDE the Master List column (never floating across desktop!)
              if (sync != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  decoration: BoxDecoration(
                    color: isSplit ? p.listPane : p.canvas,
                    border: Border(top: BorderSide(color: p.divider)),
                  ),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.only(left: 10, right: 4),
                    decoration: BoxDecoration(
                      color: p.fill,
                      borderRadius: BorderRadius.circular(p.controlRadius),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('studioQuickCapture'),
                            controller: _captureCtl,
                            focusNode: _captureFocus,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => unawaited(_sendQuick(sync)),
                            style: TextStyle(fontSize: 13, color: p.ink),
                            decoration: InputDecoration(
                              isCollapsed: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintText: context.t('快速记一条想法…', 'Quick capture…'),
                              hintStyle: TextStyle(fontSize: 13, color: p.ink3),
                            ),
                          ),
                        ),
                        StudioIconButton(
                          key: const Key('studioQuickSend'),
                          icon: CupertinoIcons.arrow_up_circle_fill,
                          size: 28,
                          iconSize: 19,
                          active: true,
                          onPressed: _sending ? null : () => unawaited(_sendQuick(sync)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );

        if (!isSplit) return masterPane;

        // Right LIVE Detail / Editor Pane
        final Widget detailPane;
        if (sync == null || activeItem == null) {
          detailPane = StudioEmpty(
            icon: CupertinoIcons.doc_text,
            title: context.t('选择左侧条目开始编辑', 'Select a note to start writing'),
            subtitle: context.t('支持 Notion 风格块文档、Markdown 快捷键与加密文件预览。', 'Supports block documents, Markdown shortcuts & encrypted files.'),
            action: sync == null
                ? null
                : StudioButton(
                    icon: CupertinoIcons.plus,
                    label: context.t('新建笔记页面', 'New Note'),
                    onPressed: () => unawaited(_createNote(sync, isSplit: true)),
                  ),
          );
        } else if (activeItem.isNoteLike) {
          detailPane = PageEditor(
            key: ValueKey('studio-note-${activeItem.id}'),
            sync: sync,
            item: activeItem,
            onClose: () => setState(() {
              if (_focusExpanded) {
                _focusExpanded = false;
              } else {
                _selectedId = null;
              }
            }),
            onOpenPage: (child) => setState(() => _selectedId = child.id),
            onQuickSwitch: widget.onOpenSearch,
          );
        } else if (activeItem.isFile) {
          detailPane = _StudioFileDetail(sync: sync, item: activeItem);
        } else {
          detailPane = _StudioQuickNoteDetail(
            key: ValueKey('studio-msg-${activeItem.id}'),
            sync: sync,
            item: activeItem,
            onPromoted: (note) => setState(() => _selectedId = note.id),
            onTrashed: () => setState(() => _selectedId = null),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_focusExpanded) ...[
              SizedBox(width: StudioTokens.masterListWidth, child: masterPane),
              VerticalDivider(width: 1, thickness: 1, color: p.divider),
            ],
            Expanded(
              child: Container(color: p.canvas, child: detailPane),
            ),
          ],
        );
      },
    );
  }
}

class _StudioQuickNoteDetail extends StatefulWidget {
  const _StudioQuickNoteDetail({
    super.key,
    required this.sync,
    required this.item,
    required this.onPromoted,
    required this.onTrashed,
  });

  final SyncController sync;
  final Item item;
  final void Function(Item note) onPromoted;
  final VoidCallback onTrashed;

  @override
  State<_StudioQuickNoteDetail> createState() => _StudioQuickNoteDetailState();
}

class _StudioQuickNoteDetailState extends State<_StudioQuickNoteDetail> {
  late final _ctl = TextEditingController(text: widget.item.bodyText);
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      if (v.trim() != widget.item.bodyText.trim()) {
        unawaited(widget.sync.enqueueUpdate(widget.item.id, payload: {'text': v}));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioPaneHeader(
          title: context.t('速记详情', 'Quick Note'),
          subtitle: studioRelativeTime(DateTime.fromMillisecondsSinceEpoch(widget.item.updatedAt)),
          trailing: [
            StudioButton(
              variant: StudioBtnVariant.subtle,
              icon: CupertinoIcons.doc_text,
              label: context.t('转为文档', 'Convert to Note'),
              onPressed: () async {
                final txt = _ctl.text.trim();
                final first = txt.split('\n').first.trim();
                final note = await widget.sync.createNote(
                  title: first.isEmpty ? context.t('无标题笔记', 'Untitled') : first,
                  parentId: widget.item.parentId,
                );
                await widget.sync.enqueueUpdate(note.id, payload: {'body': txt});
                widget.onPromoted(note);
              },
            ),
            StudioIconButton(
              tooltip: context.t('移入回收站', 'Move to Trash'),
              icon: CupertinoIcons.trash,
              danger: true,
              onPressed: () async {
                await widget.sync.trashItem(widget.item.id);
                if (context.mounted) showTrashUndoBar(context, widget.sync, [widget.item.id]);
                widget.onTrashed();
              },
            ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(36, 28, 36, 48),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: TextField(
                  controller: _ctl,
                  onChanged: _onChanged,
                  maxLines: null,
                  style: TextStyle(fontSize: 15.5, color: p.ink, height: 1.65),
                  decoration: InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: context.t('写下想法…', 'Write your thought…'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StudioFileDetail extends StatelessWidget {
  const _StudioFileDetail({required this.sync, required this.item});

  final SyncController sync;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final blobRaw = item.payload['blob_id'];
    final ready = blobRaw is String && blobRaw.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioPaneHeader(
          title: item.displayTitle,
          subtitle: formatFileSize(item.fileSize ?? 0),
          trailing: [
            if (ready)
              StudioButton(
                icon: CupertinoIcons.cloud_download,
                label: context.t('下载', 'Download'),
                onPressed: () async {
                  final res = await sync.saveFileToDevice(item, directToDownloads: true);
                  if (context.mounted) showFileSaveSnackBar(context, sync, item, res);
                },
              ),
            if (ready && !kIsWeb && supportsDesktopSaveDialog)
              StudioButton(
                variant: StudioBtnVariant.subtle,
                label: context.t('另存为', 'Save As'),
                onPressed: () async {
                  final res = await sync.saveFileToDevice(item, directToDownloads: false);
                  if (context.mounted) showFileSaveSnackBar(context, sync, item, res);
                },
              ),
          ],
        ),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.doc, size: 44, color: p.ink3),
                const SizedBox(height: 12),
                Text(item.displayTitle, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink)),
                const SizedBox(height: 4),
                Text(
                  '${formatFileSize(item.fileSize ?? 0)} · ${context.t('端到端加密存储', 'End-to-end encrypted')}',
                  style: TextStyle(fontSize: 12.5, color: p.ink3, fontFeatures: StudioTokens.tabular),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
