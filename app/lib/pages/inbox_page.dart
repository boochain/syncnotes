import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../editor/quick_switch.dart';
import '../widgets/overlay_card.dart';
import '../widgets/shell_shortcuts.dart';
import '../widgets/stage.dart';
import '../widgets/sync_status.dart';
import '../widgets/ui.dart';
import '../widgets/frost.dart';
import '../widgets/item_card.dart';
import '../widgets/page_motion.dart';
import '../widgets/list_motion.dart';
import '../widgets/wallpaper.dart';
import '../theme/motion.dart';
import 'inbox_actions.dart';
import 'template_picker.dart';
import 'trash_page.dart';
import 'inbox_canvas.dart';
import '../tasks/model.dart';
import 'inbox_note_page.dart';

/// Inbox host for messages, notes/pages and files/folders.
/// Filters and search are in-page; they are not separate root destinations.
class InboxPage extends StatefulWidget {
  const InboxPage({super.key, this.onOpenTask, this.onOpenCalendar, this.onOpenItemChanged});

  /// Tells the shell which page is open so the sidebar shows one selection.
  final ValueChanged<String?>? onOpenItemChanged;

  final void Function(Item task)? onOpenTask;
  final void Function(Item item)? onOpenCalendar;

  @override
  State<InboxPage> createState() => InboxPageState();
}

enum InboxFilter { all, messages, notes, files }

enum InboxView { list, canvas }

class InboxPageState extends State<InboxPage> {
  final _motion = KeyedListMotion<Item>((i) => i.id);
  InboxFilter _filter = InboxFilter.all;
  String? _tag;
  InboxView _view = InboxView.list;
  final _composer = TextEditingController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  bool _searchOpen = false;
  String? _folderId;
  Item? _openItem;
  Rect? _openOrigin;
  final List<String> _pageStack = [];

  String? get openItemId => _openItem?.id;
  String? _reportedOpen;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    final id = _openItem?.id;
    if (id == _reportedOpen) return;
    _reportedOpen = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onOpenItemChanged?.call(id);
    });
  }

  bool _sending = false;
  final _noteKey = GlobalKey<InboxNotePageState>();

  @override
  void dispose() {
    _motion.dispose();
    _composer.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }

  void _closeSearch() => setState(() {
    _search.clear();
    _query = '';
    _searchOpen = false;
  });

  /// Open a page or note in the block editor. [push] nests it on the back stack.
  void openPage(Item item, {bool push = false}) {
    if (!item.isNoteLike) return;
    setState(() {
      if (push) {
        if (_pageStack.isEmpty && _openItem != null) {
          _pageStack.add(_openItem!.id);
        }
        if (_pageStack.isEmpty || _pageStack.last != item.id) {
          _pageStack.add(item.id);
        }
      } else {
        _pageStack
          ..clear()
          ..add(item.id);
      }
      _openItem = item;
      _openOrigin = push ? null : OpenOrigin.take();
    });
  }

  Future<void> showQuickSwitch() async {
    final sync = AppScope.maybeOf(context);
    if (sync == null) return;
    final picked = await showQuickSwitchDialog(context: context, items: sync.items, currentId: _openItem?.id);
    if (picked == null || !mounted) return;
    if (TaskRecord.isTaskItem(picked)) {
      widget.onOpenTask?.call(picked);
    } else if (isCalendarType(picked.type)) {
      widget.onOpenCalendar?.call(picked);
    } else {
      openPage(picked);
    }
  }

  /// Returns true if this press was consumed (pop a nested page, close editor, or leave a folder).
  bool handleBack() {
    if (_openItem != null) {
      if (_pageStack.length > 1) {
        final note = _noteKey.currentState;
        if (note != null) {
          note.flush();
        }
        setState(() {
          _pageStack.removeLast();
          final id = _pageStack.last;
          _openItem = AppScope.maybeOf(context)?.items[id];
        });
        return true;
      }
      final note = _noteKey.currentState;
      if (note != null) {
        note.close();
      } else {
        setState(() {
          _openItem = null;
          _pageStack.clear();
        });
      }
      return true;
    }
    if (_folderId != null) {
      _leaveFolder();
      return true;
    }
    return false;
  }

  InboxKind get _kind => switch (_filter) {
    InboxFilter.all => InboxKind.all,
    InboxFilter.messages => InboxKind.messages,
    InboxFilter.notes => InboxKind.notes,
    InboxFilter.files => InboxKind.files,
  };

  void _leaveFolder() {
    final sync = AppScope.maybeOf(context);
    final current = sync?.items[_folderId];
    setState(() => _folderId = current?.parentId);
  }

  Future<void> _send(SyncController sync) async {
    final text = _composer.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await sync.enqueueRecord(
        text: text,
        parentId: _folderId,
        payload: {'unread': false, 'done': false, 'priority': 'default'},
      );
      _composer.clear();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _open(Item item) async {
    if (item.isFolder) {
      setState(() {
        _folderId = item.id;
        _query = '';
        _search.clear();
        _openItem = null;
      });
      return;
    }
    final syncRead = AppScope.maybeOf(context);
    if (syncRead != null && syncRead.itemAppearsUnread(item)) {
      await syncRead.markItemRead(item, unread: false);
    }
    if (!mounted) return;
    if (item.isMessage) {
      Clipboard.setData(ClipboardData(text: item.bodyText));
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
      return;
    }
    if (item.isFile) {
      await _showFileInfo(item);
      return;
    }
    if (TaskRecord.isTaskItem(item)) {
      widget.onOpenTask?.call(item);
      return;
    }
    openPage(item);
  }

  Future<void> _showFileInfo(Item item) async {
    final colors = AppColors.ofContext(context);
    final size = formatFileSize(item.fileSize);
    await showOverlayCard<void>(
      context: context,
      builder: (context) => OverlayCard(
        child: Column(
          key: const Key('fileInfoDialog'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.displayTitle, style: AppText.title.style.copyWith(color: colors.text)),
            if (item.payload['blob_id'] is String && _isPreviewableImage(item)) ...[
              const SizedBox(height: Space.s),
              _BlobImagePreview(sync: AppScope.maybeOf(context), blobId: item.payload['blob_id'] as String),
            ],
            const SizedBox(height: Space.s),
            Text(
              [
                '类型：文件',
                if (size.isNotEmpty) '大小：$size',
                if (item.payload['mime'] != null) 'MIME：${item.payload['mime']}',
                if (item.payload['blob_id'] != null) '文件内容已同步，可以用系统程序打开。' else '还没有文件内容。',
              ].join('\n'),
              style: AppText.body.style.copyWith(color: colors.text2),
            ),
            const SizedBox(height: Space.m),
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.payload['blob_id'] != null)
                    TextButton(
                      key: const Key('fileOpenButton'),
                      onPressed: () async {
                        final sync = AppScope.maybeOf(context);
                        final message = sync == null ? '未登录' : await sync.openSavedFile(item);
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        if (message != null) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
                        }
                      },
                      child: const Text('用系统程序打开'),
                    ),
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Prompt for a title and open a new page (sidebar "+" uses this).
  Future<void> createPage() async {
    final sync = AppScope.maybeOf(context);
    if (sync != null) await _createNote(sync);
  }

  Future<void> _createNote(SyncController sync) async {
    final name = await promptText(
      context: context,
      title: '新建页面',
      label: '标题',
      fieldKey: const Key('noteTitleField'),
      submitKey: const Key('noteCreateSubmit'),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final item = await sync.createNote(title: name, parentId: _folderId);
    if (mounted) openPage(item);
  }

  Future<void> _createFromTemplate(SyncController sync) async {
    final id = await showTemplatePicker(context, sync);
    if (id == null || !mounted) return;
    if (id.startsWith('open:')) {
      final t = sync.items[id.substring(5)];
      if (t != null) openPage(t);
      return;
    }
    if (id.startsWith('delete:')) {
      await sync.trashItem(id.substring(7));
      if (mounted) showTrashUndoBar(context, sync, [id.substring(7)]);
      return;
    }
    final item = await sync.createFromTemplate(id, parentId: _folderId);
    if (item != null && mounted) openPage(item);
  }

  Future<void> _createFolder(SyncController sync) async {
    final name = await promptText(
      context: context,
      title: '新建文件夹',
      label: '名称',
      fieldKey: const Key('folderNameField'),
      submitKey: const Key('folderCreateSubmit'),
    );
    if (name == null || name.isEmpty) return;
    await sync.createFolder(name: name, parentId: _folderId);
  }

  Future<void> _createFile(SyncController sync) async {
    final meta = await promptFileMeta(context);
    if (meta == null) return;
    await sync.createFile(name: meta.name, size: meta.size, parentId: _folderId);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    return CallbackShortcuts(
      bindings: offWebKeyBindings(LogicalKeyboardKey.keyF, _openSearch),
      child: Focus(
        child: PageFrame(
          pageKey: const Key('pageInbox'),
          child: OpenFromOrigin(
            open: _openItem != null && sync != null,
            origin: _openOrigin,
            background: _inboxBody(context, colors, sync, wide),
            foreground: _openItem != null && sync != null
                ? InboxNotePage(
                    key: _noteKey,
                    sync: sync,
                    item: sync.items[_openItem!.id] ?? _openItem!,
                    onClose: () => setState(() {
                      _openItem = null;
                      _pageStack.clear();
                    }),
                    onOpenPage: (page) => openPage(page, push: true),
                    onQuickSwitch: () => showQuickSwitch(),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Widget _inboxBody(BuildContext context, AppColors colors, SyncController? sync, bool wide) {
    final rows = sync == null
        ? const <Item>[]
        : sync.inboxItems(kind: _kind, folderId: _folderId, query: _query, tag: _tag);
    return LayoutBuilder(
      builder: (context, constraints) {
        final roomy = constraints.maxWidth >= 640;
        final viewToggle = PillSegmented<InboxView>(
          iconOnly: true,
          selected: _view,
          onChanged: (v) => setState(() => _view = v),
          segments: const [
            Segment(value: InboxView.list, label: '列表', icon: Icons.view_agenda_outlined, key: Key('inboxViewList')),
            Segment(value: InboxView.canvas, label: '画布', icon: Icons.dashboard_outlined, key: Key('inboxViewCanvas')),
          ],
        );
        final filters = PillSegmented<InboxFilter>(
          selected: _filter,
          onChanged: (f) => setState(() => _filter = f),
          segments: [
            for (final f in InboxFilter.values)
              Segment(
                value: f,
                label: _label(f),
                icon: roomy ? _filterIcon(f) : null,
                key: Key('inboxFilter-${f.name}'),
              ),
          ],
        );
        final gutter = roomy ? PageInsets.desktop : PageInsets.mobile;
        // 0.8.5-style header: title + status centered on the content column,
        // 新建 compact at the top right, then one centered group: filter,
        // search and view toggle. No outlines; fills and spacing only.
        final create = sync == null ? null : _createMenu(colors, sync, compact: !roomy);
        final searchOpen = _searchOpen || _query.isNotEmpty;
        final header = Padding(
          padding: EdgeInsets.fromLTRB(gutter, roomy ? Space.xl : Space.s, gutter, Space.m),
          child: CenteredHeader(
            title: '收件箱',
            showTitle: roomy,
            status: _StatusLine(sync: sync, total: rows.length, compact: !roomy),
            // Phone: one + only, in the composer (or the FAB on 笔记/文件).
            action: roomy ? create : null,
            controls: [
              filters,
              // Phone: the app bar already has the one search button.
              if (roomy || searchOpen)
                RoundIconButton(
                  buttonKey: const Key('inboxSearchToggle'),
                  icon: Icons.search_rounded,
                  tooltip: '搜索（Ctrl F）',
                  active: searchOpen,
                  onTap: searchOpen ? _closeSearch : _openSearch,
                ),
              viewToggle,
            ],
            below: [
              if (searchOpen) ...[
                const SizedBox(height: Space.s + 2),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: _searchField(colors, roomy),
                  ),
                ),
              ],
              if (sync != null) Center(child: _tagBar(colors, sync)),
              if (sync != null && _folderId != null) ...[
                const SizedBox(height: Space.s),
                Center(
                  child: _Breadcrumb(
                    sync: sync,
                    folderId: _folderId,
                    onRoot: () => setState(() => _folderId = null),
                    onOpen: (id) => setState(() => _folderId = id),
                  ),
                ),
              ],
            ],
          ),
        );
        final showComposer = sync != null && (_filter == InboxFilter.all || _filter == InboxFilter.messages);
        final listInset = EdgeInsets.fromLTRB(gutter, 0, gutter, showComposer ? 0 : Space.l);
        final Widget list;
        if (rows.isEmpty) {
          final loading =
              sync != null &&
              sync.items.isEmpty &&
              (sync.status == SyncStatus.connecting || sync.status == SyncStatus.syncing);
          list = loading
              ? const SkeletonList()
              : Padding(padding: EdgeInsets.only(bottom: 0), child: _emptyState(colors, sync));
        } else if (_view == InboxView.canvas) {
          list = InboxCanvas(
            items: rows,
            sync: sync,
            wide: wide,
            onOpen: _open,
            onMore: (item) {
              if (sync == null) return;
              showItemActions(context: context, sync: sync, item: item, onOpen: _open);
            },
          );
        } else {
          list = _ItemList(
            items: rows,
            motion: _motion,
            drawn: _motion.merge(
              rows,
              rebuild: () {
                if (mounted) setState(() {});
              },
              enabled: !Motion.reduced(context),
              scope: (_filter, _kind, _folderId, _query, _tag),
            ),
            sync: sync,
            all: sync?.items ?? const {},
            searching: _query.trim().isNotEmpty,
            padding: listInset,
            onOpen: _open,
            onMore: (item, at) {
              if (sync == null) return;
              showItemActions(context: context, sync: sync, item: item, onOpen: _open, position: at);
            },
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Expanded(
              child: Stack(
                children: [
                  // The list stops above the composer so no card peeks out
                  // beneath it (no fade, no overlap).
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    bottom: showComposer ? 52 + (roomy ? Space.l : Space.m) + Space.s : 0,
                    child: list,
                  ),
                  // Same left/right edges as the header and the cards.
                  if (showComposer)
                    Positioned(
                      left: gutter,
                      right: gutter,
                      bottom: roomy ? Space.l : Space.m,
                      child: _Composer(
                        controller: _composer,
                        sending: _sending,
                        onSend: () => _send(sync),
                        onCreate: (v) => _onCreate(sync, v),
                      ),
                    ),
                  // Phone, 笔记/文件 (no composer): the M3 FAB carries the same menu.
                  if (!showComposer && !roomy && sync != null)
                    Positioned(
                      right: gutter,
                      bottom: Space.l,
                      child: _createFab(colors, sync),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Tags in use, as a horizontal strip of chips. Tapping one filters the inbox.
  Widget _tagBar(AppColors colors, SyncController sync) {
    final tags = allTags(sync.items.values);
    if (tags.isEmpty && _tag == null) return const SizedBox.shrink();
    final accent = CategoryTint(colors.accent, colors.accent.withValues(alpha: colors.isDark ? 0.20 : 0.12));
    Widget chip({required Key key, required String label, required VoidCallback onTap, bool selected = false}) =>
        Padding(
          padding: const EdgeInsets.only(right: Space.xs),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(Radii.small),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: MetaChip(
                  label: label,
                  icon: selected ? Icons.close_rounded : Icons.tag_rounded,
                  tint: selected ? accent : null,
                  strong: selected,
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: SingleChildScrollView(
        key: const Key('inboxTagBar'),
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (_tag != null)
              chip(
                key: const Key('inboxTagClear'),
                label: _tag!,
                selected: true,
                onTap: () => setState(() => _tag = null),
              ),
            for (final (tag, count) in tags)
              if (_tag == null || tag.toLowerCase() != _tag!.toLowerCase())
                chip(key: Key('inboxTag-$tag'), label: '$tag · $count', onTap: () => setState(() => _tag = tag)),
          ],
        ),
      ),
    );
  }

  Widget _searchField(AppColors colors, bool roomy) {
    return SizedBox(
      height: Sizes.input,
      child: TextField(
        key: const Key('inboxSearch'),
        controller: _search,
        focusNode: _searchFocus,
        style: AppText.body.style.copyWith(color: colors.text),
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: '搜索标题、正文或文件名…',
          fillColor: paneFill(context, colors),
          prefixIcon: const Icon(Icons.search_rounded, size: 18),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          suffixIcon: _query.isNotEmpty
              ? IconButton(
                  tooltip: '清除',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: () => setState(() {
                    _search.clear();
                    _query = '';
                  }),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(minWidth: 24, minHeight: 20),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: Space.s),
        ),
        onChanged: (v) => setState(() => _query = v),
      ),
    );
  }

  Widget _emptyState(AppColors colors, SyncController? sync) {
    final searching = _query.trim().isNotEmpty;
    if (searching) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: '没有找到“${_query.trim()}”',
        message: '换个关键词，或切换到“全部”再试试。',
        tint: 'link',
      );
    }
    final (icon, title, tint) = switch (_filter) {
      InboxFilter.all => (Icons.inbox_outlined, _folderId == null ? '收件箱是空的' : '这个文件夹是空的', 'message'),
      InboxFilter.messages => (Icons.chat_bubble_outline_rounded, '还没有消息', 'message'),
      InboxFilter.notes => (Icons.description_outlined, '还没有笔记和页面', 'page'),
      InboxFilter.files => (Icons.folder_open_outlined, '还没有文件', 'folder'),
    };
    final Widget? action = sync == null
        ? null
        : switch (_filter) {
            InboxFilter.notes => FilledButton.icon(
              onPressed: () => _createNote(sync),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新建页面'),
            ),
            InboxFilter.files => FilledButton.icon(
              onPressed: () => _createFile(sync),
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text('添加文件'),
            ),
            _ => null,
          };
    return EmptyState(icon: icon, title: title, message: _hint(_filter), action: action, tint: tint);
  }

  IconData _filterIcon(InboxFilter f) => switch (f) {
    InboxFilter.all => Icons.all_inbox_rounded,
    InboxFilter.messages => Icons.chat_bubble_outline_rounded,
    InboxFilter.notes => Icons.description_outlined,
    InboxFilter.files => Icons.folder_outlined,
  };

  Widget _createMenu(AppColors colors, SyncController sync, {bool compact = false}) {
    return PopupMenuButton<String>(
      key: const Key('inboxCreate'),
      tooltip: '新建',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      onSelected: (value) => _onCreate(sync, value),
      itemBuilder: (context) => createMenuEntries(),
      child: PrimaryActionChip(label: '新建', compact: compact, menu: true),
    );
  }

  void _onCreate(SyncController sync, String value) {
    switch (value) {
      case 'note':
        _createNote(sync);
      case 'template':
        _createFromTemplate(sync);
      case 'folder':
        _createFolder(sync);
      case 'file':
        _createFile(sync);
    }
  }

  /// M3 FAB (56dp, 16dp corners) for phone 笔记/文件, where the composer is hidden.
  Widget _createFab(AppColors colors, SyncController sync) {
    return PopupMenuButton<String>(
      key: const Key('inboxCreateFab'),
      tooltip: '新建',
      position: PopupMenuPosition.over,
      offset: const Offset(0, -(4 * 44.0 + 16 + 8)),
      onSelected: (value) => _onCreate(sync, value),
      itemBuilder: (context) => createMenuEntries(),
      child: Container(
        width: 56,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.accentFill,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(color: Color(0x1F000000), blurRadius: 3, offset: Offset(0, 1)),
            BoxShadow(color: Color(0x24000000), blurRadius: 8, offset: Offset(0, 4)),
          ],
        ),
        child: Icon(Icons.add_rounded, size: 24, color: colors.onAccent),
      ),
    );
  }

  String _label(InboxFilter f) => switch (f) {
    InboxFilter.all => '全部',
    InboxFilter.messages => '消息',
    InboxFilter.notes => '笔记',
    InboxFilter.files => '文件',
  };

  String _hint(InboxFilter f) => switch (f) {
    InboxFilter.all => '将显示消息、笔记（含页面）与文件（含文件夹）。',
    InboxFilter.messages => '快速消息将显示在这里。',
    InboxFilter.notes => 'Markdown 笔记与 Notion 式页面将显示在这里。',
    InboxFilter.files => '文件与文件夹将显示在这里。',
  };
}

/// Floating quick-send composer: attach, text, send. The border turns accent
/// on focus; the send button only lights up once there is something to send.
class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
    required this.onCreate,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;
  /// 'file' | 'note' | 'template' | 'folder'.
  final ValueChanged<String> onCreate;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(_Composer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final focused = _focus.hasFocus;
    final ready = widget.controller.text.trim().isNotEmpty && !widget.sending;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final frosted = WallpaperScope.of(context);
    final composer = AnimatedContainer(
      duration: reduce ? Duration.zero : Motion.micro,
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.fromLTRB(Space.xs + 2, Space.xs + 2, Space.xs + 2, Space.xs + 2),
      decoration: BoxDecoration(
        color: WallpaperScope.of(context) ? null : cardFill(colors),
        borderRadius: BorderRadius.circular(Radii.dialog),
        // No resting outline; focus alone draws the accent ring.
        border: focused ? Border.all(color: colors.accent, width: 1.5) : null,
        // Soft, close shadow: lifts the composer without a slab under it.
        boxShadow: colors.isDark
            ? const [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 2))]
            : const [
                BoxShadow(color: Color(0x0F000000), blurRadius: 2),
                BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 3)),
              ],
      ),
      child: Row(
        children: [
          PopupMenuButton<String>(
            key: const Key('inboxComposerAttach'),
            tooltip: '添加',
            position: PopupMenuPosition.over,
            // Opens above the button, its bottom 8dp over the composer.
            offset: const Offset(0, -(4 * 44.0 + 16 + 8)),
            onSelected: widget.onCreate,
            itemBuilder: (context) => createMenuEntries(fileFirst: true),
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: colors.fill, shape: BoxShape.circle),
              child: Icon(Icons.add_rounded, size: 22, color: colors.text2),
            ),
          ),
          const SizedBox(width: Space.s),
          Expanded(
            child: TextField(
              key: const Key('inboxComposer'),
              controller: widget.controller,
              focusNode: _focus,
              // readOnly (not disabled) while sending, and no unfocus on
              // submit: rapid entry keeps the caret here (Ctrl+F etc. still
              // reach the page shortcuts).
              readOnly: widget.sending,
              textInputAction: TextInputAction.send,
              style: AppText.body.style.copyWith(color: colors.text, fontSize: 15),
              decoration: InputDecoration(
                hintText: '快速发送消息…',
                hintStyle: AppText.body.style.copyWith(color: colors.text3, fontSize: 15),
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: Space.s),
              ),
              onSubmitted: (_) => widget.onSend(),
              onEditingComplete: () {},
            ),
          ),
          const SizedBox(width: Space.s),
          Tooltip(
            message: '发送 (Enter)',
            child: Material(
              color: ready ? colors.accentFill : colors.fill,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('inboxSend'),
                onTap: widget.sending ? null : widget.onSend,
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: widget.sending
                      ? Padding(
                          padding: const EdgeInsets.all(11),
                          child: CircularProgressIndicator(strokeWidth: 2, color: colors.text3),
                        )
                      : Icon(Icons.arrow_upward_rounded, size: 20, color: ready ? colors.onAccent : colors.text3),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    // Over a wallpaper the composer is its own frosted pane (blur + tint).
    return frosted
        ? Stack(
            children: [
              Positioned.fill(
                child: FrostSurface(
                  sigma: frostSigma,
                  tint: paneFill(context, colors),
                  borderRadius: BorderRadius.circular(Radii.dialog),
                  child: const SizedBox.expand(),
                ),
              ),
              composer,
            ],
          )
        : composer;
  }
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.sync, required this.folderId, required this.onRoot, required this.onOpen});
  final SyncController sync;
  final String? folderId;
  final VoidCallback onRoot;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final crumbs = folderAncestors(folderId, sync.items);
    Widget crumb(Key key, String label, VoidCallback? onTap, {IconData? icon}) => InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.extraSmall + 2),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xs + 2, vertical: Space.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 15, color: colors.text3), const SizedBox(width: Space.xs)],
            Text(
              label,
              style: (onTap == null ? AppText.bodyStrong : AppText.body).style.copyWith(
                color: onTap == null ? colors.text : colors.text2,
              ),
            ),
          ],
        ),
      ),
    );
    return Wrap(
      key: const Key('inboxBreadcrumb'),
      spacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        crumb(const Key('inboxCrumbRoot'), '全部', folderId == null ? null : onRoot, icon: Icons.home_outlined),
        for (final folder in crumbs) ...[
          Icon(Icons.chevron_right_rounded, size: 16, color: colors.text3),
          crumb(
            Key('inboxCrumb-${folder.id}'),
            folder.displayTitle,
            folder.id == folderId ? null : () => onOpen(folder.id),
            icon: Icons.folder_outlined,
          ),
        ],
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.sync, required this.total, this.compact = false});
  final SyncController? sync;
  final int total;

  /// Phone width: drop the long detail so the line never truncates.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = this.sync;
    if (sync == null) {
      return Text('消息、笔记与文件在同一收件箱里筛选，而不是拆成互不相通的根级页面。', style: AppText.caption.style.copyWith(color: colors.text2));
    }
    final unread = sync.items.values.where((i) => i.lifecycle == Lifecycle.active && sync.itemAppearsUnread(i)).length;
    final detailRestates = !compact && (sync.statusDetail?.startsWith(syncStatusLabel(sync.status)) ?? false);
    final parts = <String>[
      detailRestates ? sync.statusDetail! : syncStatusLabel(sync.status),
      // The detail often restates the label ("离线，将使用本地队列"): show it
      // once, as the detail alone.
      if (sync.statusDetail != null && !compact && !sync.statusDetail!.startsWith(syncStatusLabel(sync.status)))
        sync.statusDetail!,
      '$total 项',
      if (unread > 0) '$unread 未读',
      if (sync.outbox.isNotEmpty) '待发送 ${sync.outbox.length}',
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusDot(color: syncStatusColor(sync.status, colors), size: 7),
        const SizedBox(width: Space.s - 2),
        Flexible(
          child: Text(
            key: const Key('inboxSyncStatus'),
            parts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.style.copyWith(color: colors.text2),
          ),
        ),
      ],
    );
  }
}

class _ItemList extends StatelessWidget {
  const _ItemList({
    required this.items,
    required this.motion,
    required this.drawn,
    required this.sync,
    required this.all,
    required this.searching,
    required this.padding,
    required this.onOpen,
    required this.onMore,
  });

  final List<Item> items;
  final KeyedListMotion<Item> motion;
  final List<({Item item, String key})> drawn;
  final SyncController? sync;
  final Map<String, Item> all;
  final bool searching;
  final EdgeInsets padding;
  final void Function(Item item) onOpen;
  final void Function(Item item, Offset? at) onMore;

  static DateTime stamp(Item item) {
    final ms = item.updatedAt > item.createdAt ? item.updatedAt : item.createdAt;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    // Folders stay on top (Files / Finder); everything else is grouped by day.
    // [drawn] is [items] plus rows that are animating out.
    final folders = drawn.where((d) => d.item.isFolder).toList();
    final pinned = drawn.where((d) => !d.item.isFolder && isPinned(d.item)).toList();
    final groups = <DateBucket, List<({Item item, String key})>>{};
    for (final d in drawn.where((d) => !d.item.isFolder && !isPinned(d.item))) {
      final item = d.item;
      final b = item.createdAt == 0 && item.updatedAt == 0 ? DateBucket.earlier : dateBucket(stamp(item), now: now);
      groups.putIfAbsent(b, () => []).add(d);
    }
    for (final g in groups.values) {
      g.sort((a, b) => stamp(b.item).compareTo(stamp(a.item)));
    }
    // Over a wallpaper the base layer is translucent, so a pinned header would
    // let rows show through it; it scrolls with the list instead.
    final pin = !WallpaperScope.of(context);
    Widget section(String label, List<({Item item, String key})> rows) => SliverMainAxisGroup(
      slivers: [
        SliverPersistentHeader(
          pinned: pin,
          delegate: _SectionHeader(label, rows.where((r) => !motion.isLeaving(r.key)).length),
        ),
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final d = rows[i];
            final entering = motion.isEntering(d.key);
            return MotionRow(
              key: ValueKey('${d.key}${entering ? '#in' : ''}'),
              entering: entering,
              leaving: motion.isLeaving(d.key),
              onGone: () => motion.gone(d.key),
              child: _InboxRow(
                item: d.item,
                sync: sync,
                all: all,
                searching: searching,
                now: now,
                onOpen: onOpen,
                onMore: onMore,
              ),
            );
          },
        ),
      ],
    );
    return Scrollbar(
      child: CustomScrollView(
        key: const Key('inboxList'),
        slivers: [
          SliverPadding(
            padding: padding,
            sliver: SliverMainAxisGroup(
              slivers: [
                if (pinned.isNotEmpty) section('置顶', pinned),
                if (folders.isNotEmpty) section('文件夹', folders),
                for (final b in DateBucket.values)
                  if (groups[b] != null) section(dateBucketLabel(b), groups[b]!),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends SliverPersistentHeaderDelegate {
  _SectionHeader(this.label, this.count);
  final String label;
  final int count;

  @override
  double get minExtent => 40;
  @override
  double get maxExtent => 40;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final colors = AppColors.ofContext(context);
    final wallpaper = WallpaperScope.of(context);
    // Label on the base layer, left edge = card edge. No divider: spacing
    // separates the groups (Fluent 2 layout, M3 lists "gaps over dividers").
    return Container(
      color: wallpaper ? Colors.transparent : colors.sidebar,
      padding: const EdgeInsets.fromLTRB(0, Space.m, 0, Space.s),
      alignment: Alignment.bottomLeft,
      child: Row(
        children: [
          Text(label, style: AppText.label.style.copyWith(color: colors.text2)),
          const SizedBox(width: Space.s - 2),
          Text('$count', style: AppText.caption.style.copyWith(color: colors.text3)),
        ],
      ),
    );
  }

  @override
  // Colors come from the theme and wallpaper scope, so always rebuild.
  bool shouldRebuild(_SectionHeader old) => true;
}

final _urlPattern = RegExp(r'https?://[^\s]+');

class _InboxRow extends StatelessWidget {
  const _InboxRow({
    required this.item,
    required this.sync,
    required this.all,
    required this.searching,
    required this.now,
    required this.onOpen,
    required this.onMore,
  });

  final Item item;
  final SyncController? sync;
  final Map<String, Item> all;
  final bool searching;
  final DateTime now;
  final void Function(Item item) onOpen;
  final void Function(Item item, Offset? at) onMore;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final unread = sync?.itemAppearsUnread(item) ?? item.markedUnread;
    final mime = (item.payload['mime'] ?? '').toString();
    final text = item.isMessage ? item.bodyText.trim() : '';
    final url = item.isMessage ? _urlPattern.firstMatch(text)?.group(0) : null;
    final domain = url == null ? null : Uri.tryParse(url)?.host.replaceFirst('www.', '');
    final kind = url != null
        ? 'link'
        : (item.isFile && mime.startsWith('image/'))
        ? 'image'
        : (TaskRecord.isTaskItem(item) ? 'task' : item.type);
    final icon = switch (kind) {
      'link' => Icons.link_rounded,
      'image' => Icons.image_outlined,
      'message' => Icons.chat_bubble_outline_rounded,
      'note' => Icons.sticky_note_2_outlined,
      'page' => Icons.description_outlined,
      'folder' => Icons.folder_outlined,
      'file' => Icons.insert_drive_file_outlined,
      'task' => Icons.assignment_outlined,
      _ => typeIcon(item.type),
    };
    final emoji = item.isNoteLike ? item.payload['icon'] as String? : null;

    // Preview: the line under the title.
    String? preview;
    if (item.isNoteLike) {
      final body = item.bodyText.trim().split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
      preview = body.isEmpty ? null : body;
    } else if (item.isMessage) {
      final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
      if (lines.length > 1) preview = lines.skip(1).join(' ');
    }
    final childCount = item.isFolder
        ? all.values.where((i) => i.parentId == item.id && i.lifecycle == Lifecycle.active).length
        : 0;
    final path = searching && item.parentId != null
        ? folderAncestors(item.parentId, all).map((f) => f.displayTitle).join(' / ')
        : null;
    final ext = item.isFile ? (item.fileName ?? '').split('.').last.toUpperCase() : '';

    // At most two quiet secondary items per row. Types, priorities and tags
    // are plain gray text (Things / Linear restraint); only "urgent" gets a
    // small red dot, and conflicts get a danger-colored word.
    final urgent = item.priority == ItemPriority.urgent;
    final time = item.createdAt == 0 && item.updatedAt == 0 ? '' : relativeTime(_ItemList.stamp(item), now: now);
    final meta = <String>[
      if (item.priority != ItemPriority.standard && !urgent) priorityLabel(item.priority),
      ?domain,
      if (item.isFolder) '$childCount 项',
      if (item.isFolder && time.isNotEmpty) time,
      if (item.isFile && ext.isNotEmpty && ext.length <= 5) ext,
      if (item.isFile && item.fileSize != null) formatFileSize(item.fileSize),
      if (item.isFile && item.payload['blob_id'] == null) '仅元数据',
      if (item.pending) '待同步',
      for (final tag in itemTags(item)) '#$tag',
      if (path != null && path.isNotEmpty) path,
    ].take(2).toList();
    final secondary = preview ?? meta.join(' · ');

    final m = Metrics.of(context);
    final title = Text(
      item.displayTitle,
      key: Key('inboxTitle-${item.id}'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: RowText.title(context).copyWith(
        color: item.done ? colors.text3 : colors.text,
        fontWeight: unread ? FontWeight.w600 : FontWeight.w500,
        decoration: item.done ? TextDecoration.lineThrough : null,
        decorationColor: colors.text3,
      ),
    );
    final lead = LeadIcon(key: Key('inboxLead-${item.id}'), icon: icon, emoji: emoji, badge: unread, done: item.done);
    // Pointer devices: hovering anywhere on the row swaps the time (or the
    // folder chevron) for a "…" button in the same spot, so no empty column is
    // reserved on the right and the row keeps equal side padding. Touch: no
    // button (long-press / swipe instead).
    Widget endSlot(Widget meta) {
      if (!hoverCapable) return meta;
      return Builder(
        builder: (context) {
          final hovered = _RowHover.of(context);
          final d = Motion.of(context, Motion.hover);
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerRight,
            children: [
              AnimatedOpacity(opacity: hovered ? 0 : 1, duration: d, child: meta),
              Positioned.fill(
                child: OverflowBox(
                  alignment: Alignment.centerRight,
                  minWidth: 0,
                  maxWidth: m.trailing - 4,
                  maxHeight: m.trailing - 4,
                  child: IgnorePointer(
                    ignoring: !hovered,
                    child: AnimatedOpacity(
                      opacity: hovered ? 1 : 0,
                      duration: d,
                      child: Builder(
                        builder: (context) => IconButton(
                          key: Key('inboxMore-${item.id}'),
                          tooltip: '更多操作',
                          icon: Icon(Icons.more_horiz_rounded, size: m.icon + 4),
                          style: IconButton.styleFrom(
                            minimumSize: Size.square(m.trailing - 4),
                            fixedSize: Size.square(m.trailing - 4),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () {
                            final r = globalRectOfContext(context);
                            onMore(item, r?.bottomLeft);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: m.cardGap),
      child: ItemCard(
        key: Key('inboxItem-${item.id}'),
        done: item.done,
        menuTitle: item.displayTitle,
        semanticLabel: item.displayTitle,
        onTap: () => onOpen(item),
        onToggleDone: sync == null || item.isFolder ? null : () => toggleItemDone(context, sync!, item),
        menuEntries: () =>
            sync == null ? const [] : itemMenuEntries(context: context, sync: sync!, item: item, onOpen: onOpen),
        child: _RowHover.wrap(
          child: ItemRowContent(
          lead: lead,
          title: title,
          titleTrailing: [
            if (urgent && !item.done) ...[const SizedBox(width: Space.s), StatusDot(color: colors.danger, size: 6)],
            if (item.isFolder) ...[
              const SizedBox(width: Space.s),
              // The glyph has ~36% side bearing; shift it so its ink, not its
              // box, ends on the same edge as the time stamps.
              endSlot(
                Transform.translate(
                  offset: Offset((m.icon + 4) * 0.36, 0),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    key: Key('inboxChevron-${item.id}'),
                    size: m.icon + 4,
                    color: colors.text3,
                  ),
                ),
              ),
            ] else if (time.isNotEmpty) ...[
              const SizedBox(width: Space.s),
              endSlot(
                Text(
                  time,
                  key: Key('inboxTime-${item.id}'),
                  style: AppText.caption.style.copyWith(
                    color: unread ? colors.accent : colors.text3,
                    fontWeight: unread ? FontWeight.w500 : null,
                  ),
                ),
              ),
            ] else if (hoverCapable) ...[
              const SizedBox(width: Space.s),
              endSlot(const SizedBox(width: 20, height: 20)),
            ],
          ],
          secondary: secondary.isEmpty && !item.conflict
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (item.conflict)
                          TextSpan(
                            text: '冲突副本${secondary.isEmpty ? '' : ' · '}',
                            style: TextStyle(color: colors.danger),
                          ),
                        TextSpan(text: secondary),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RowText.secondary(context).copyWith(color: colors.text2),
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

/// Hover state of a whole inbox row, read by its end slot.
class _RowHover extends InheritedWidget {
  const _RowHover({required this.hovered, required super.child});
  final bool hovered;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_RowHover>()?.hovered ?? false;

  static Widget wrap({required Widget child}) =>
      HoverReveal(builder: (context, hovered) => _RowHover(hovered: hovered, child: child));

  @override
  bool updateShouldNotify(_RowHover oldWidget) => oldWidget.hovered != hovered;
}

bool _isPreviewableImage(Item item) {
  final mime = item.payload['mime'];
  if (mime is String && mime.startsWith('image/') && !mime.contains('svg')) return true;
  final name = (item.fileName ?? item.displayTitle).toLowerCase();
  return RegExp(r'\.(png|jpe?g|gif|webp|bmp)$').hasMatch(name);
}

/// Thumbnail of an image attachment, fetched on demand.
class _BlobImagePreview extends StatefulWidget {
  const _BlobImagePreview({required this.sync, required this.blobId});
  final SyncController? sync;
  final String blobId;

  @override
  State<_BlobImagePreview> createState() => _BlobImagePreviewState();
}

class _BlobImagePreviewState extends State<_BlobImagePreview> {
  Uint8List? _bytes;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final sync = widget.sync;
    if (sync == null) {
      _done = true;
      return;
    }
    unawaited(
      sync.blobBytes(widget.blobId).then((bytes) {
        if (!mounted) return;
        setState(() {
          _bytes = bytes;
          _done = true;
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final bytes = _bytes;
    if (!_done) {
      return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    }
    if (bytes == null || bytes.isEmpty) {
      return Text('图片暂时无法载入', style: AppText.caption.style.copyWith(color: colors.text3));
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 320),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.small),
        child: Image.memory(
          bytes,
          key: const Key('fileImagePreview'),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stack) =>
              Text('这不是可显示的图片格式', style: AppText.caption.style.copyWith(color: colors.text3)),
        ),
      ),
    );
  }
}


/// One 新建 menu for every entry point (desktop header, phone composer, FAB):
/// monochrome line icons, 44dp rows.
List<PopupMenuEntry<String>> createMenuEntries({bool fileFirst = false}) {
  PopupMenuItem<String> item(String value, String key, IconData icon, String label) => PopupMenuItem(
    key: Key(key),
    value: value,
    height: 44,
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: Space.m),
        Text(label),
      ],
    ),
  );
  final file = item('file', 'inboxCreateFile', Icons.attach_file_rounded, '添加文件');
  return [
    if (fileFirst) file,
    item('note', 'inboxCreateNote', Icons.description_outlined, '新建页面'),
    item('template', 'inboxCreateTemplate', Icons.copy_all_outlined, '从模板新建'),
    item('folder', 'inboxCreateFolder', Icons.create_new_folder_outlined, '新建文件夹'),
    if (!fileFirst) file,
  ];
}
