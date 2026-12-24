import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../editor/quick_switch.dart';
import '../l10n/strings.dart';
import '../platform/save_file.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../sync/transfers.dart';
import '../tasks/model.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/item_card.dart';
import '../widgets/list_motion.dart';
import '../widgets/overlay_card.dart';
import '../widgets/page_motion.dart';
import '../widgets/shell_shortcuts.dart';
import '../widgets/stage.dart';
import '../widgets/sync_status.dart';
import '../widgets/ui.dart';
import '../widgets/wallpaper.dart';
import 'inbox_actions.dart';
import 'inbox_canvas.dart';
import 'inbox_note_page.dart';
import 'template_picker.dart';
import 'trash_page.dart';

/// Unified Inbox for messages, notes/pages and files/folders, built on the
/// v0.8.5 visual standard: balanced reading column, capsule filter bar, tactile
/// cards with rich 2-line previews & hover quick-actions, collapsible completed
/// section, sticky-note board view, and a floating frosted quick-send capsule.
class InboxPage extends StatefulWidget {
  const InboxPage({
    super.key,
    this.onOpenPage,
    this.onOpenTask,
    this.onOpenCalendar,
    this.onQuickSwitch,
    this.onOpenItemChanged,
  });

  final ValueChanged<String?>? onOpenItemChanged;
  final void Function(Item page, {bool push, Rect? origin})? onOpenPage;
  final void Function(Item task)? onOpenTask;
  final void Function(Item item)? onOpenCalendar;
  final VoidCallback? onQuickSwitch;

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
  bool _doneCollapsed = false;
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

  void openPage(Item item, {bool push = false}) {
    if (!item.isNoteLike) return;
    if (widget.onOpenPage != null) {
      final origin = push ? null : OpenOrigin.take();
      widget.onOpenPage!(item, push: push, origin: origin);
      return;
    }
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
    if (widget.onQuickSwitch != null) {
      widget.onQuickSwitch!();
      return;
    }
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
      messenger?.showSnackBar(
        SnackBar(content: Text(context.t('已复制到剪贴板', 'Copied to clipboard'))),
      );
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
    final outerSync = AppScope.maybeOf(context);
    await showOverlayCard<void>(
      context: context,
      builder: (context) => _FileInfoCard(
        sync: outerSync ?? AppScope.maybeOf(context),
        item: item,
      ),
    );
  }

  Future<void> createPage() async {
    final sync = AppScope.maybeOf(context);
    if (sync != null) await _createNote(sync);
  }

  Future<void> _createNote(SyncController sync) async {
    final name = await promptText(
      context: context,
      title: context.t('新建页面', 'New page'),
      label: context.t('标题', 'Title'),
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
      title: context.t('新建文件夹', 'New folder'),
      label: context.t('名称', 'Name'),
      fieldKey: const Key('folderNameField'),
      submitKey: const Key('folderCreateSubmit'),
    );
    if (name == null || name.isEmpty) return;
    await sync.createFolder(name: name, parentId: _folderId);
  }

  Future<void> _createFile(SyncController sync) async {
    final msg = await sync.pickAndUploadFiles(parentId: _folderId);
    if (msg != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    }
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
        final viewToggle = PillSegmented<InboxView>(
          iconOnly: true,
          selected: _view,
          onChanged: (v) => setState(() => _view = v),
          segments: [
            Segment(value: InboxView.list, label: context.t('列表', 'List'), icon: AppIcons.viewList, key: const Key('inboxViewList')),
            Segment(value: InboxView.canvas, label: context.t('画布', 'Canvas'), icon: AppIcons.viewCanvas, key: const Key('inboxViewCanvas')),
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
                key: Key('inboxFilter-${f.name}'),
              ),
          ],
        );
        final gutter = wide ? PageInsets.desktop : PageInsets.mobile;
        final create = sync == null ? null : _createMenu(colors, sync, compact: !wide);
        final searchOpen = _searchOpen || _query.isNotEmpty;

        // Keep the workspace header rock-solid in place across List <-> Canvas
        // switches so the view toggle never jumps out from under the cursor.
        Widget wrapHeader(Widget child) {
          if (!wide) return child;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: LayoutMax.inboxList),
              child: child,
            ),
          );
        }

        Widget wrapListColumn(Widget child) {
          if (!wide || _view != InboxView.list) return child;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: LayoutMax.inboxList),
              child: child,
            ),
          );
        }

        final header = Padding(
          padding: EdgeInsets.fromLTRB(gutter, wide ? Space.l + 2 : Space.xs + 2, gutter, Space.m - 2),
          child: wrapHeader(
            CenteredHeader(
              title: context.t('收件箱', 'Inbox'),
              showTitle: wide,
              status: _StatusLine(sync: sync, total: rows.length, compact: !wide),
              action: wide ? create : null,
              controls: [
                filters,
                if (wide || searchOpen)
                  RoundIconButton(
                    buttonKey: const Key('inboxSearchToggle'),
                    icon: AppIcons.search,
                    tooltip: context.t('搜索（Ctrl F）', 'Search (Ctrl+F)'),
                    active: searchOpen,
                    onTap: searchOpen ? _closeSearch : _openSearch,
                  ),
                viewToggle,
              ],
              below: [
                if (searchOpen) ...[
                  const SizedBox(height: Space.s + 2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: _searchField(colors, wide),
                  ),
                ],
                if (sync != null) _tagBar(colors, sync),
                if (sync != null && _folderId != null) ...[
                  const SizedBox(height: Space.s),
                  Align(
                    alignment: wide ? Alignment.centerLeft : Alignment.center,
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
          ),
        );

        final showComposer = sync != null && (_filter == InboxFilter.all || _filter == InboxFilter.messages);
        // Items scroll smoothly underneath the floating frosted quick-send capsule.
        final listInset = EdgeInsets.fromLTRB(
          gutter,
          0,
          gutter,
          showComposer ? 92 : Space.xl,
        );
        final pendingUploads = sync == null ||
                (_filter != InboxFilter.all && _filter != InboxFilter.files) ||
                _query.trim().isNotEmpty ||
                _tag != null
            ? const <TransferJob>[]
            : sync.transfers.jobs
                .where(
                  (j) =>
                      j.direction == TransferDirection.upload &&
                      j.phase != TransferPhase.done &&
                      j.itemId == null &&
                      j.parentId == _folderId,
                )
                .toList();
        final Widget list;
        if (rows.isEmpty && pendingUploads.isEmpty) {
          final loading =
              sync != null &&
              sync.items.isEmpty &&
              (sync.status == SyncStatus.connecting || sync.status == SyncStatus.syncing);
          list = loading
              ? wrapListColumn(const SkeletonList())
              : Padding(
                  padding: EdgeInsets.only(bottom: showComposer ? 72 : 0),
                  child: _emptyState(colors, sync),
                );
        } else if (_view == InboxView.canvas && rows.isNotEmpty) {
          list = InboxCanvas(
            items: rows,
            sync: sync,
            wide: wide,
            bottomInset: showComposer ? 92 : Space.xl,
            onOpen: _open,
            onMore: (item, [at]) {
              if (sync == null) return;
              showItemActions(context: context, sync: sync, item: item, onOpen: _open, position: at);
            },
          );
        } else {
          list = _ItemList(
            items: rows,
            uploading: pendingUploads,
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
            maxWidth: wide ? LayoutMax.inboxList : null,
            doneCollapsed: _doneCollapsed,
            onToggleDoneCollapsed: () => setState(() => _doneCollapsed = !_doneCollapsed),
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
                  Positioned.fill(child: list),
                  if (showComposer && !WallpaperScope.of(context))
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: wide ? 64 : 56,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                colors.canvas.withValues(alpha: 0.0),
                                colors.canvas.withValues(alpha: 0.88),
                                colors.canvas,
                              ],
                              stops: const [0.0, 0.55, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (showComposer)
                    Positioned(
                      left: gutter,
                      right: gutter,
                      bottom: wide ? Space.l : Space.m,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: wide ? LayoutMax.composer : double.infinity),
                          child: _Composer(
                            controller: _composer,
                            sending: _sending,
                            onSend: () => _send(sync),
                            onCreate: (v) => _onCreate(sync, v),
                          ),
                        ),
                      ),
                    ),
                  if (!showComposer && !wide && sync != null)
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

  Widget _tagBar(AppColors colors, SyncController sync) {
    final tags = allTags(sync.items.values);
    if (tags.isEmpty && _tag == null) return const SizedBox.shrink();
    final accent = CategoryTint(colors.accent, colors.accent.withValues(alpha: colors.isDark ? 0.20 : 0.12));
    Widget chip({required Key key, required String label, required VoidCallback onTap, bool selected = false}) =>
        Padding(
          padding: const EdgeInsets.only(right: Space.xs + 2),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(Radii.pill),
              onTap: onTap,
              child: MetaChip(
                label: label,
                icon: selected ? AppIcons.close : AppIcons.hash,
                tint: selected ? accent : null,
                strong: selected,
                pill: true,
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: Space.s + 2),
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
        style: AppText.body.style.copyWith(color: colors.text, fontSize: 13.5),
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: context.t('搜索标题、正文或文件名…', 'Search titles, content, or files…'),
          fillColor: paneFill(context, colors),
          prefixIcon: Icon(AppIcons.search, size: 16),
          prefixIconConstraints: const BoxConstraints.tightFor(width: 34, height: Sizes.input),
          suffixIcon: _query.isNotEmpty
              ? IconButton(
                  tooltip: context.t('清除', 'Clear'),
                  icon: Icon(AppIcons.close, size: 15),
                  onPressed: () => setState(() {
                    _search.clear();
                    _query = '';
                  }),
                )
              : null,
          suffixIconConstraints: const BoxConstraints.tightFor(width: 32, height: Sizes.input),
          isDense: true,
          contentPadding: const EdgeInsets.only(right: Space.m),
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
        title: context.t('没有找到“${_query.trim()}”', 'No results for "${_query.trim()}"'),
        message: context.t('换个关键词，或切换到“全部”再试试。', 'Try another keyword or switch filter to All.'),
        tint: 'link',
      );
    }
    final (icon, title, tint) = switch (_filter) {
      InboxFilter.all => (
        AppIcons.inbox(),
        _folderId == null ? context.t('收件箱是空的', 'Inbox is empty') : context.t('这个文件夹是空的', 'This folder is empty'),
        'message',
      ),
      InboxFilter.messages => (AppIcons.message, context.t('还没有消息', 'No messages yet'), 'message'),
      InboxFilter.notes => (AppIcons.page, context.t('还没有笔记和页面', 'No notes or pages yet'), 'page'),
      InboxFilter.files => (AppIcons.folder, context.t('还没有文件', 'No files yet'), 'folder'),
    };
    final Widget? action = sync == null
        ? null
        : switch (_filter) {
            InboxFilter.notes => FilledButton.icon(
              onPressed: () => _createNote(sync),
              icon: Icon(AppIcons.add, size: 18),
              label: Text(context.t('新建页面', 'New page')),
            ),
            InboxFilter.files => FilledButton.icon(
              onPressed: () => _createFile(sync),
              icon: Icon(AppIcons.attach, size: 18),
              label: Text(context.t('上传文件', 'Upload files')),
            ),
            _ => null,
          };
    return EmptyState(icon: icon, title: title, message: _hint(_filter), action: action, tint: tint);
  }

  Widget _createMenu(AppColors colors, SyncController sync, {bool compact = false}) {
    return PopupMenuButton<String>(
      key: const Key('inboxCreate'),
      tooltip: context.t('新建', 'New'),
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      onSelected: (value) => _onCreate(sync, value),
      itemBuilder: (context) => createMenuEntries(context: context),
      child: PrimaryActionChip(label: context.t('新建', 'New'), compact: compact, menu: true),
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

  Widget _createFab(AppColors colors, SyncController sync) {
    return PopupMenuButton<String>(
      key: const Key('inboxCreateFab'),
      tooltip: context.t('新建', 'New'),
      position: PopupMenuPosition.over,
      offset: const Offset(0, -(4 * 42.0 + 16 + 8)),
      onSelected: (value) => _onCreate(sync, value),
      itemBuilder: (context) => createMenuEntries(context: context),
      child: Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.accentFill,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(color: Color(0x1F000000), blurRadius: 4, offset: Offset(0, 1)),
            BoxShadow(color: Color(0x28000000), blurRadius: 12, offset: Offset(0, 4)),
          ],
        ),
        child: Icon(AppIcons.add, size: 22, color: colors.onAccent),
      ),
    );
  }

  String _label(InboxFilter f) => switch (f) {
    InboxFilter.all => tr('全部', 'All'),
    InboxFilter.messages => tr('消息', 'Messages'),
    InboxFilter.notes => tr('笔记', 'Notes'),
    InboxFilter.files => tr('文件', 'Files'),
  };

  String _hint(InboxFilter f) => switch (f) {
    InboxFilter.all => tr('将显示消息、笔记（含页面）与文件（含文件夹）。', 'Messages, notes, pages, and files appear here.'),
    InboxFilter.messages => tr('快速消息将显示在这里。', 'Quick messages sent across your devices appear here.'),
    InboxFilter.notes => tr('Markdown 笔记与 Notion 式页面将显示在这里。', 'Markdown notes and Notion-style pages appear here.'),
    InboxFilter.files => tr('文件与文件夹将显示在这里。', 'Uploaded files and folders appear here.'),
  };
}

/// v0.8.5 floating frosted capsule quick-send bar.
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
  final ValueChanged<String> onCreate;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _focus = FocusNode();
  bool _refocusAfterSend = false;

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
    if (old.sending && !widget.sending && _refocusAfterSend) {
      _refocusAfterSend = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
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
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final btnSize = wide ? 32.0 : 36.0;
    final focused = _focus.hasFocus;
    final ready = widget.controller.text.trim().isNotEmpty && !widget.sending;
    return FrostedBar(
      focused: focused,
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          PopupMenuButton<String>(
            key: const Key('inboxComposerAttach'),
            tooltip: context.t('新建或添加', 'New or upload'),
            position: PopupMenuPosition.over,
            offset: const Offset(0, -(4 * 42.0 + 16 + 8)),
            onSelected: widget.onCreate,
            itemBuilder: (context) => createMenuEntries(context: context, fileFirst: true),
            child: Container(
              width: btnSize,
              height: btnSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: baseWash(colors), shape: BoxShape.circle),
              child: Icon(AppIcons.add, size: wide ? 18 : 20, color: colors.text2),
            ),
          ),
          const SizedBox(width: Space.s),
          Expanded(
            child: TextField(
              key: const Key('inboxComposer'),
              controller: widget.controller,
              focusNode: _focus,
              readOnly: widget.sending,
              textInputAction: TextInputAction.send,
              textAlignVertical: TextAlignVertical.center,
              style: AppText.body.style.copyWith(color: colors.text, fontSize: 14),
              decoration: InputDecoration(
                hintText: context.t('快速发送消息…', 'Send a quick message…'),
                hintStyle: AppText.body.style.copyWith(color: colors.text3, fontSize: 14),
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
              ),
              onSubmitted: (_) {
                _refocusAfterSend = true;
                widget.onSend();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _focus.requestFocus();
                });
              },
              onEditingComplete: () {},
            ),
          ),
          const SizedBox(width: Space.s),
          Tooltip(
            message: context.t('发送 (Enter)', 'Send (Enter)'),
            child: Material(
              color: ready ? colors.accentFill : baseWash(colors),
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('inboxSend'),
                onTap: widget.sending ? null : widget.onSend,
                child: SizedBox(
                  width: btnSize,
                  height: btnSize,
                  child: widget.sending
                      ? Padding(
                          padding: const EdgeInsets.all(8),
                          child: CircularProgressIndicator(strokeWidth: 2, color: colors.text3),
                        )
                      : Icon(AppIcons.send, size: wide ? 16 : 18, color: ready ? colors.onAccent : colors.text3),
                ),
              ),
            ),
          ),
        ],
      ),
    );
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
      borderRadius: BorderRadius.circular(Radii.small),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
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
        crumb(const Key('inboxCrumbRoot'), context.t('全部', 'All'), folderId == null ? null : onRoot, icon: AppIcons.home),
        for (final folder in crumbs) ...[
          Icon(AppIcons.chevronRight, size: 16, color: colors.text3),
          crumb(
            Key('inboxCrumb-${folder.id}'),
            folder.displayTitle,
            folder.id == folderId ? null : () => onOpen(folder.id),
            icon: AppIcons.folder,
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
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = this.sync;
    if (sync == null) {
      return Text(
        context.t('消息、笔记与文件在同一收件箱里快速捕捉与筛选。', 'Messages, notes, and files in one unified inbox.'),
        style: AppText.caption.style.copyWith(color: colors.text2),
      );
    }
    final unread = sync.items.values
        .where((i) => i.lifecycle == Lifecycle.active && i.type != 'profile' && sync.itemAppearsUnread(i))
        .length;
    final detail = syncStatusDetailLabel(sync.statusDetail);
    final statusLbl = syncStatusLabel(sync.status);
    final detailRestates = !compact && (detail?.startsWith(statusLbl) ?? false);
    final parts = <String>[
      detailRestates ? detail! : statusLbl,
      if (detail != null && !compact && !detail.startsWith(statusLbl))
        detail,
      context.isEn ? '$total items' : '$total 项',
      if (unread > 0) context.isEn ? '$unread unread' : '$unread 未读',
      if (sync.outbox.isNotEmpty) context.isEn ? '${sync.outbox.length} pending' : '待发送 ${sync.outbox.length}',
    ];
    return Tooltip(
      message: sync.status == SyncStatus.offline
          ? context.t('点击立即重新连接服务器', 'Tap to reconnect to server')
          : context.t('点击立即同步', 'Tap to sync now'),
      child: InkWell(
        key: const Key('inboxSyncStatusTap'),
        borderRadius: BorderRadius.circular(Radii.small),
        onTap: sync.status == SyncStatus.connecting || sync.status == SyncStatus.syncing
            ? null
            : () {
                if (sync.status == SyncStatus.offline) {
                  unawaited(sync.reconnect(manual: true));
                } else {
                  unawaited(sync.syncNow());
                }
              },
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 0, vertical: 2),
          child: Row(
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
          ),
        ),
      ),
    );
  }
}

class _ItemList extends StatelessWidget {
  const _ItemList({
    required this.items,
    this.uploading = const [],
    required this.motion,
    required this.drawn,
    required this.sync,
    required this.all,
    required this.searching,
    required this.padding,
    this.maxWidth,
    required this.doneCollapsed,
    required this.onToggleDoneCollapsed,
    required this.onOpen,
    required this.onMore,
  });

  final List<Item> items;
  final List<TransferJob> uploading;
  final KeyedListMotion<Item> motion;
  final List<({Item item, String key})> drawn;
  final SyncController? sync;
  final Map<String, Item> all;
  final bool searching;
  final EdgeInsets padding;
  final double? maxWidth;
  final bool doneCollapsed;
  final VoidCallback onToggleDoneCollapsed;
  final void Function(Item item) onOpen;
  final void Function(Item item, Offset? at) onMore;

  static DateTime stamp(Item item) {
    final ms = item.updatedAt > item.createdAt ? item.updatedAt : item.createdAt;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    // Active items organize into Folders -> Pinned -> Date buckets; completed
    // items collect cleanly in a collapsible "已完成" section at the bottom
    // (v0.8.5 / Things 3 / Microsoft To Do).
    final folders = drawn.where((d) => d.item.isFolder).toList();
    final pinned = drawn.where((d) => !d.item.isFolder && !d.item.done && isPinned(d.item)).toList();
    final completed = drawn.where((d) => !d.item.isFolder && d.item.done).toList()
      ..sort((a, b) => stamp(b.item).compareTo(stamp(a.item)));
    final groups = <DateBucket, List<({Item item, String key})>>{};
    for (final d in drawn.where((d) => !d.item.isFolder && !d.item.done && !isPinned(d.item))) {
      final item = d.item;
      final b = item.createdAt == 0 && item.updatedAt == 0 ? DateBucket.earlier : dateBucket(stamp(item), now: now);
      groups.putIfAbsent(b, () => []).add(d);
    }
    for (final g in groups.values) {
      g.sort((a, b) => stamp(b.item).compareTo(stamp(a.item)));
    }

    Widget constrain(Widget child) {
      if (maxWidth == null) return child;
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth!),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );
    }

    final pin = !WallpaperScope.of(context);
    Widget section(
      String label,
      List<({Item item, String key})> rows, {
      bool collapsible = false,
      bool collapsed = false,
      VoidCallback? onToggle,
    }) => SliverMainAxisGroup(
      slivers: [
        SliverPersistentHeader(
          pinned: pin && !collapsible,
          delegate: _SectionHeader(
            label,
            rows.where((r) => !motion.isLeaving(r.key)).length,
            maxWidth: maxWidth,
            collapsible: collapsible,
            collapsed: collapsed,
            onToggle: onToggle,
          ),
        ),
        if (!collapsed)
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final d = rows[i];
              final entering = motion.isEntering(d.key);
              return constrain(
                MotionRow(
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
                if (uploading.isNotEmpty)
                  SliverMainAxisGroup(
                    slivers: [
                      SliverPersistentHeader(
                        pinned: false,
                        delegate: _SectionHeader(
                          context.t('上传中', 'Uploading'),
                          uploading.length,
                          maxWidth: maxWidth,
                        ),
                      ),
                      SliverList.builder(
                        itemCount: uploading.length,
                        itemBuilder: (context, i) => constrain(
                          _UploadingRow(job: uploading[i], sync: sync),
                        ),
                      ),
                    ],
                  ),
                if (pinned.isNotEmpty) section(context.t('置顶', 'Pinned'), pinned),
                if (folders.isNotEmpty) section(context.t('文件夹', 'Folders'), folders),
                for (final b in DateBucket.values)
                  if (groups[b] != null) section(dateBucketLabel(b), groups[b]!),
                if (completed.isNotEmpty)
                  section(
                    context.t('已完成', 'Completed'),
                    completed,
                    collapsible: true,
                    collapsed: doneCollapsed,
                    onToggle: onToggleDoneCollapsed,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends SliverPersistentHeaderDelegate {
  _SectionHeader(
    this.label,
    this.count, {
    this.maxWidth,
    this.collapsible = false,
    this.collapsed = false,
    this.onToggle,
  });

  final String label;
  final int count;
  final double? maxWidth;
  final bool collapsible;
  final bool collapsed;
  final VoidCallback? onToggle;

  @override
  double get minExtent => 38;
  @override
  double get maxExtent => 38;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final colors = AppColors.ofContext(context);
    final wallpaper = WallpaperScope.of(context);
    Widget row = Row(
      mainAxisSize: collapsible ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (collapsible) ...[
          AnimatedRotation(
            turns: collapsed ? 0 : 0.25,
            duration: Motion.of(context, Motion.micro),
            child: Icon(AppIcons.chevronRight, size: 15, color: colors.text3),
          ),
          const SizedBox(width: 4),
        ],
        Text(label, style: AppText.label.style.copyWith(color: colors.text2)),
        const SizedBox(width: Space.s - 2),
        Text('$count', style: AppText.caption.style.copyWith(color: colors.text3)),
      ],
    );
    if (collapsible && onToggle != null) {
      row = Align(
        alignment: Alignment.bottomLeft,
        child: InkWell(
          key: const Key('inboxDoneSectionToggle'),
          onTap: onToggle,
          borderRadius: BorderRadius.circular(Radii.small),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: row,
          ),
        ),
      );
    }
    Widget inner = Container(
      padding: const EdgeInsets.fromLTRB(0, Space.s + 2, 0, Space.xs + 2),
      alignment: Alignment.bottomLeft,
      child: row,
    );
    if (maxWidth != null) {
      inner = Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth!),
          child: SizedBox(width: double.infinity, child: inner),
        ),
      );
    }
    return ColoredBox(
      color: wallpaper ? Colors.transparent : colors.canvas,
      child: inner,
    );
  }

  @override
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
    final pinned = isPinned(item);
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
      'link' => AppIcons.link,
      'image' => AppIcons.image,
      'message' => AppIcons.message,
      'note' => AppIcons.note,
      'page' => AppIcons.page,
      'folder' => AppIcons.folder,
      'file' => AppIcons.file,
      'task' => AppIcons.task,
      _ => typeIcon(item.type),
    };
    final emoji = item.isNoteLike ? item.payload['icon'] as String? : null;

    // Rich preview body without repeating the first title line (v0.8.5 craft).
    String? preview;
    if (item.isNoteLike) {
      final bodyLines = item.bodyText
          .trim()
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && l != item.displayTitle.trim())
          .toList();
      if (bodyLines.isNotEmpty) preview = bodyLines.join(' ');
    } else if (item.isMessage) {
      final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (lines.length > 1) preview = lines.skip(1).join(' ');
    }

    final childCount = item.isFolder
        ? all.values.where((i) => i.parentId == item.id && i.lifecycle == Lifecycle.active).length
        : 0;
    final path = searching && item.parentId != null
        ? folderAncestors(item.parentId, all).map((f) => f.displayTitle).join(' / ')
        : null;
    final rawFileName = item.isFile ? (item.fileName ?? '') : '';
    final extDot = rawFileName.lastIndexOf('.');
    final ext = extDot > 0 && extDot < rawFileName.length - 1
        ? rawFileName.substring(extDot + 1).toUpperCase()
        : '';

    final urgent = item.priority == ItemPriority.urgent;
    final time = item.createdAt == 0 && item.updatedAt == 0 ? '' : relativeTime(_ItemList.stamp(item), now: now);
    final blobId = item.isFile && item.payload['blob_id'] is String ? item.payload['blob_id'] as String : '';
    final hasBlob = blobId.isNotEmpty;
    final activeUpload = item.isFile && !hasBlob
        ? sync?.transfers.activeUploadForItem(item.id)
        : null;
    final activeDownload = item.isFile && hasBlob
        ? (sync?.transfers.activeDownloadForBlob(blobId) ?? sync?.transfers.activeDownloadForItem(item.id))
        : null;
    final isCached = item.isFile && hasBlob && (sync?.isBlobCached(blobId, expectedSize: item.fileSize) ?? false);
    final meta = <String>[
      if (item.priority != ItemPriority.standard && !urgent) priorityLabel(item.priority),
      ?domain,
      if (item.isFolder) context.isEn ? '$childCount items' : '$childCount 项',
      if (item.isFolder && time.isNotEmpty) time,
      if (item.isFile && ext.isNotEmpty && ext.length <= 5) ext,
      if (item.isFile && item.fileSize != null) formatFileSize(item.fileSize),
      if (activeUpload != null)
        activeUpload.phase == TransferPhase.error
            ? context.t('上传失败', 'Upload failed')
            : context.t('上传中 ${(activeUpload.fraction * 100).round()}%', 'Uploading ${(activeUpload.fraction * 100).round()}%')
      else if (activeDownload == null && isCached)
        context.t('已缓存', 'Cached')
      else if (item.isFile && !hasBlob)
        context.t('上次未传完', 'Incomplete'),
      if (item.pending) context.t('待同步', 'Pending sync'),
      for (final tag in itemTags(item)) '#$tag',
      if (path != null && path.isNotEmpty) path,
    ].take(3).toList();

    final metaLine = meta.join(' · ');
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
    final lead = LeadIcon(
      key: Key('inboxLead-${item.id}'),
      icon: icon,
      emoji: emoji,
      badge: unread,
      done: item.done,
      active: pinned && !item.done,
    );

    // Desktop hover quick-action cluster (v0.8.5 convenience: 1-click complete,
    // pin, and overflow menu replacing the timestamp cleanly with zero layout jump).
    Widget endSlot(Widget restMeta) {
      if (!hoverCapable) return restMeta;
      return Builder(
        builder: (context) {
          final hovered = _RowHover.of(context);
          final d = Motion.of(context, Motion.hover);
          final btnSize = m.trailing - 4;
          Widget quickBtn({
            Key? key,
            required String tip,
            required IconData glyph,
            required VoidCallback onTap,
            Color? color,
          }) => IconButton(
            key: key,
            tooltip: tip,
            icon: Icon(glyph, size: m.icon + 2, color: color ?? colors.text2),
            style: IconButton.styleFrom(
              minimumSize: Size.square(btnSize),
              fixedSize: Size.square(btnSize),
              padding: EdgeInsets.zero,
            ),
            onPressed: onTap,
          );

          final actions = <Widget>[
            if (sync != null && item.isFile && hasBlob && activeDownload == null)
              quickBtn(
                key: Key('inboxQuickDownload-${item.id}'),
                tip: context.t('下载', 'Download'),
                glyph: AppIcons.download,
                color: colors.accentFill,
                onTap: () async {
                  final res = await sync!.saveFileToDevice(item, directToDownloads: true);
                  if (context.mounted) {
                    showFileSaveSnackBar(context, sync!, item, res);
                  }
                },
              ),
            if (sync != null && !item.isFolder)
              quickBtn(
                tip: item.done ? context.t('标为未完成', 'Mark incomplete') : context.t('标为已完成', 'Mark complete'),
                glyph: item.done ? AppIcons.undo : AppIcons.check,
                color: item.done ? colors.text2 : colors.success,
                onTap: () => toggleItemDone(context, sync!, item),
              ),
            if (sync != null && !item.isFolder)
              quickBtn(
                tip: pinned ? context.t('取消置顶', 'Unpin') : context.t('置顶', 'Pin'),
                glyph: AppIcons.pin,
                color: pinned ? colors.accentFill : colors.text2,
                onTap: () => sync!.enqueueUpdate(item.id, payload: {'pinned': !pinned}),
              ),
            Builder(
              builder: (btnCtx) => quickBtn(
                key: Key('inboxMore-${item.id}'),
                tip: context.t('更多操作', 'More actions'),
                glyph: AppIcons.more,
                onTap: () {
                  final r = globalRectOfContext(btnCtx);
                  onMore(item, r?.bottomLeft);
                },
              ),
            ),
          ];

          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerRight,
            children: [
              AnimatedOpacity(opacity: hovered ? 0 : 1, duration: d, child: restMeta),
              Positioned.fill(
                child: OverflowBox(
                  alignment: Alignment.centerRight,
                  minWidth: 0,
                  maxWidth: btnSize * actions.length + 12,
                  maxHeight: btnSize + 4,
                  child: IgnorePointer(
                    ignoring: !hovered,
                    child: AnimatedOpacity(
                      opacity: hovered ? 1 : 0,
                      duration: d,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cardFill(colors),
                          borderRadius: BorderRadius.circular(Radii.small),
                          border: Border.all(color: colors.separator, width: 0.75),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                          child: Row(mainAxisSize: MainAxisSize.min, children: actions),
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

    Widget? secondaryWidget;
    if (preview != null || metaLine.isNotEmpty || item.conflict || activeDownload != null) {
      final dlRate = activeDownload != null ? formatRate(activeDownload.bytesPerSecond) : '';
      final dlEta = activeDownload != null ? formatEta(activeDownload.etaSeconds) : '';
      final dlPct = activeDownload != null && activeDownload.total > 0
          ? '${(activeDownload.fraction * 100).round()}%'
          : '';
      secondaryWidget = Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (preview != null || item.conflict)
              Text.rich(
                TextSpan(
                  children: [
                    if (item.conflict)
                      TextSpan(
                        text: '${tr('冲突副本', 'Conflict copy')}${preview == null ? '' : ' · '}',
                        style: TextStyle(color: colors.danger, fontWeight: FontWeight.w500),
                      ),
                    if (preview != null) TextSpan(text: preview),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: RowText.secondary(context).copyWith(color: colors.text2),
              ),
            if (activeDownload != null) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.pill),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        value: activeDownload.total == 0 && activeDownload.phase == TransferPhase.active
                            ? null
                            : activeDownload.fraction,
                      ),
                    ),
                  ),
                  if (sync != null) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(Radii.pill),
                      onTap: () => sync!.cancelTransfer(activeDownload.id),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(Icons.close_rounded, size: 14, color: colors.text3),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                [
                  context.t('下载中', 'Downloading'),
                  if (dlPct.isNotEmpty) dlPct,
                  if (activeDownload.total > 0)
                    '${formatFileSize(activeDownload.done)} / ${formatFileSize(activeDownload.total)}',
                  if (dlRate.isNotEmpty) dlRate,
                  if (dlEta.isNotEmpty) dlEta,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.style.copyWith(color: colors.accent, fontSize: 11.5),
              ),
            ] else if (metaLine.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: preview != null ? 3 : 0),
                child: Text(
                  metaLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.style.copyWith(color: colors.text3, fontSize: 12),
                ),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: m.cardGap),
      child: ItemCard(
        key: Key('inboxItem-${item.id}'),
        done: item.done,
        pinnedAccent: pinned && !item.done,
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
              if (pinned && !item.done) ...[
                const SizedBox(width: Space.xs + 2),
                Icon(AppIcons.pin, size: 13, color: colors.accentFill),
              ],
              if (urgent && !item.done) ...[
                const SizedBox(width: Space.s),
                Tooltip(
                  message: tr('紧急', 'Urgent'),
                  child: Semantics(
                    label: tr('紧急', 'Urgent'),
                    child: StatusDot(color: colors.danger, size: 6),
                  ),
                ),
              ],
              if (item.isFolder) ...[
                const SizedBox(width: Space.s),
                endSlot(
                  Transform.translate(
                    offset: Offset((m.icon + 4) * 0.36, 0),
                    child: Icon(
                      AppIcons.chevronRight,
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
            secondary: secondaryWidget,
          ),
        ),
      ),
    );
  }
}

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

class _FileInfoCard extends StatefulWidget {
  const _FileInfoCard({required this.sync, required this.item});

  final SyncController? sync;
  final Item item;

  @override
  State<_FileInfoCard> createState() => _FileInfoCardState();
}

class _FileInfoCardState extends State<_FileInfoCard> {
  bool _busy = false;
  String? _statusMessage;
  bool _statusError = false;

  Future<void> _download({required bool directToDownloads}) async {
    final sync = widget.sync;
    if (sync == null || _busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusError = false;
    });
    final res = await sync.saveFileToDevice(widget.item, directToDownloads: directToDownloads);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res.ok) {
      Navigator.pop(context);
      showFileSaveSnackBar(context, sync, widget.item, res);
    } else {
      setState(() {
        _statusMessage = res.message;
        _statusError = res.message != tr('已取消保存', 'Save cancelled') &&
            res.message != tr('已取消下载', 'Download cancelled');
      });
    }
  }

  Future<void> _openWithApp() async {
    final sync = widget.sync;
    if (sync == null || _busy) {
      if (sync == null && mounted) {
        setState(() {
          _statusMessage = tr('未登录', 'Signed out');
          _statusError = true;
        });
      }
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusError = false;
    });
    final message = await sync.openSavedFile(widget.item);
    if (!mounted) return;
    setState(() => _busy = false);
    if (message == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _statusMessage = message;
        _statusError = message != tr('已取消下载', 'Download cancelled');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = widget.sync;
    final item = widget.item;
    final blobRaw = item.payload['blob_id'];
    final blobId = blobRaw is String ? blobRaw : '';
    final hasBlob = blobId.isNotEmpty;
    final size = formatFileSize(item.fileSize);
    final mime = item.payload['mime'] is String ? item.payload['mime'] as String : null;
    final isImage = hasBlob && _isPreviewableImage(item);

    Widget content(BuildContext context) {
      final colors = AppColors.ofContext(context);
      final activeDownload = hasBlob ? sync?.transfers.activeDownloadForBlob(blobId) : null;
      final cached = hasBlob && (sync?.isBlobCached(blobId, expectedSize: item.fileSize) ?? false);
      final downloading = activeDownload != null;
      final rate = downloading ? formatRate(activeDownload.bytesPerSecond) : '';
      final eta = downloading ? formatEta(activeDownload.etaSeconds) : '';
      final pct = downloading && activeDownload.total > 0
          ? '${(activeDownload.fraction * 100).round()}%'
          : '';

      return OverlayCard(
        width: 440,
        child: Column(
          key: const Key('fileInfoDialog'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    isImage ? AppIcons.image : typeIcon('file'),
                    size: 20,
                    color: colors.text2,
                  ),
                ),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.title.style.copyWith(color: colors.text),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (size.isNotEmpty) size,
                          if (mime != null && mime.isNotEmpty) mime,
                          if (hasBlob)
                            cached
                                ? context.t('已缓存到本地', 'Cached locally')
                                : context.t('云端按需下载', 'Cloud · On-demand'),
                        ].join(' · '),
                        style: AppText.caption.style.copyWith(color: colors.text3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (isImage) ...[
              const SizedBox(height: Space.m),
              _BlobImagePreview(
                sync: sync,
                blobId: blobId,
                expectedSize: item.fileSize,
                name: item.fileName ?? item.displayTitle,
                itemId: item.id,
                mime: mime,
              ),
            ],
            if (!hasBlob) ...[
              const SizedBox(height: Space.s),
              Text(
                context.t(
                  '此文件此前未上传完成，可重新选择上传或移入回收站。',
                  'This file did not finish uploading. Re-upload or move to Trash.',
                ),
                style: AppText.body.style.copyWith(color: colors.warning),
              ),
            ],
            if (downloading) ...[
              const SizedBox(height: Space.m),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.pill),
                      child: LinearProgressIndicator(
                        minHeight: 4.5,
                        value: activeDownload.total == 0 && activeDownload.phase == TransferPhase.active
                            ? null
                            : activeDownload.fraction,
                      ),
                    ),
                  ),
                  if (sync != null) ...[
                    const SizedBox(width: Space.s),
                    TextButton(
                      key: const Key('fileDownloadCancelButton'),
                      onPressed: () => sync.cancelTransfer(activeDownload.id),
                      child: Text(context.t('取消', 'Cancel')),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [
                  activeDownload.phase == TransferPhase.queued
                      ? context.t('排队等待下载', 'Queued')
                      : context.t('下载中', 'Downloading'),
                  if (pct.isNotEmpty) pct,
                  if (activeDownload.total > 0)
                    '${formatFileSize(activeDownload.done)} / ${formatFileSize(activeDownload.total)}',
                  if (rate.isNotEmpty) rate,
                  if (eta.isNotEmpty) eta,
                ].join(' · '),
                style: AppText.caption.style.copyWith(color: colors.accent),
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: Space.s),
              Text(
                _statusMessage!,
                style: AppText.caption.style.copyWith(
                  color: _statusError ? colors.danger : colors.text2,
                ),
              ),
            ],
            const SizedBox(height: Space.m),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: Space.xs,
                runSpacing: Space.xs,
                alignment: WrapAlignment.end,
                children: [
                  if (hasBlob) ...[
                    if (kIsWeb)
                      FilledButton.icon(
                        key: const Key('fileSaveAsButton'),
                        onPressed: _busy ? null : () => _download(directToDownloads: true),
                        icon: Icon(AppIcons.download, size: 15),
                        label: Text(
                          _busy
                              ? context.t('下载中…', 'Downloading…')
                              : context.t('下载文件', 'Download'),
                        ),
                      )
                    else ...[
                      FilledButton.icon(
                        key: const Key('fileDownloadButton'),
                        onPressed: _busy ? null : () => _download(directToDownloads: true),
                        icon: Icon(AppIcons.download, size: 15),
                        label: Text(
                          _busy
                              ? context.t('下载中…', 'Downloading…')
                              : context.t('下载', 'Download'),
                        ),
                      ),
                      OutlinedButton(
                        key: const Key('fileSaveAsButton'),
                        onPressed: _busy ? null : () => _download(directToDownloads: false),
                        child: Text(
                          supportsDesktopSaveDialog
                              ? context.t('另存为…', 'Save as…')
                              : context.t('分享…', 'Share…'),
                        ),
                      ),
                      OutlinedButton(
                        key: const Key('fileOpenButton'),
                        onPressed: _busy ? null : _openWithApp,
                        child: Text(context.t('用系统程序打开', 'Open with app')),
                      ),
                    ],
                  ] else ...[
                    OutlinedButton(
                      key: const Key('fileAttachButton'),
                      onPressed: () async {
                        if (sync == null) return;
                        final msg = await sync.reattachFileBytes(item);
                        if (!context.mounted) return;
                        Navigator.pop(context);
                        if (msg != null) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                        }
                      },
                      child: Text(context.t('重新上传', 'Re-upload')),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (sync == null) return;
                        Navigator.pop(context);
                        await sync.trashItem(item.id);
                      },
                      child: Text(context.t('删除', 'Delete')),
                    ),
                  ],
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.t('关闭', 'Close')),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (sync == null) return content(context);
    return ListenableBuilder(listenable: sync, builder: (context, _) => content(context));
  }
}

class _BlobImagePreview extends StatefulWidget {
  const _BlobImagePreview({
    required this.sync,
    required this.blobId,
    this.expectedSize,
    this.name,
    this.itemId,
    this.mime,
  });
  final SyncController? sync;
  final String blobId;
  final int? expectedSize;
  final String? name;
  final String? itemId;
  final String? mime;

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
      sync
          .blobBytes(
            widget.blobId,
            expectedSize: widget.expectedSize,
            name: widget.name,
            itemId: widget.itemId,
            mime: widget.mime,
          )
          .then((bytes) {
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

List<PopupMenuEntry<String>> createMenuEntries({BuildContext? context, bool fileFirst = false}) {
  final colors = context == null ? null : AppColors.ofContext(context);
  PopupMenuItem<String> item(String value, String key, IconData icon, String label) => PopupMenuItem(
    key: Key(key),
    value: value,
    height: 42,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: colors?.text2),
        const SizedBox(width: Space.m),
        Text(
          label,
          textHeightBehavior: FontTokens.buttonTextHeightBehavior,
          style: AppText.body.buttonStyle.copyWith(color: colors?.text),
        ),
      ],
    ),
  );
  final file = item('file', 'inboxCreateFile', AppIcons.upload, tr('上传文件', 'Upload files'));
  return [
    if (fileFirst) file,
    item('note', 'inboxCreateNote', AppIcons.page, tr('新建页面', 'New page')),
    item('template', 'inboxCreateTemplate', AppIcons.duplicate, tr('从模板新建', 'From template')),
    item('folder', 'inboxCreateFolder', AppIcons.folderAdd, tr('新建文件夹', 'New folder')),
    if (!fileFirst) file,
  ];
}

class _UploadingRow extends StatelessWidget {
  const _UploadingRow({required this.job, required this.sync});

  final TransferJob job;
  final SyncController? sync;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final isError = job.phase == TransferPhase.error;
    final rate = formatRate(job.bytesPerSecond);
    final pct = job.total > 0 ? '${(job.fraction * 100).round()}%' : '';
    final statusText = switch (job.phase) {
      TransferPhase.queued => sync?.status == SyncStatus.offline
          ? context.t('等待联网上传', 'Waiting for network')
          : context.t('等待上传', 'Queued'),
      TransferPhase.active => [
        context.t('上传中', 'Uploading'),
        if (pct.isNotEmpty) pct,
        if (rate.isNotEmpty) rate,
      ].join(' · '),
      TransferPhase.error => diagnoseTransferError(job.error),
      TransferPhase.done => context.t('已完成', 'Completed'),
    };
    return Padding(
      padding: EdgeInsets.only(bottom: m.cardGap),
      child: SurfaceCard(
        key: Key('inboxUploading-${job.id}'),
        child: ItemRowContent(
          lead: Center(
            child: Icon(
              AppIcons.upload,
              size: m.leadGlyph,
              color: isError ? colors.danger : colors.accent,
            ),
          ),
          title: Text(
            job.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RowText.title(context).copyWith(color: colors.text),
          ),
          titleTrailing: [
            if (isError && sync != null) ...[
              const SizedBox(width: Space.xs),
              TextButton(
                onPressed: () => sync!.retryTransfer(job.id),
                child: Text(context.t('重试', 'Retry')),
              ),
            ],
            if (sync != null)
              IconButton(
                tooltip: context.t('取消上传', 'Cancel upload'),
                iconSize: 15,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: () => sync!.cancelTransfer(job.id),
                icon: Icon(Icons.close_rounded, color: colors.text3),
              ),
          ],
          secondary: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.pill),
                child: LinearProgressIndicator(
                  minHeight: 3.5,
                  value: job.total == 0 && job.phase == TransferPhase.active ? null : job.fraction,
                  color: isError ? colors.danger : null,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  statusText,
                  if (job.total > 0) formatFileSize(job.total),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RowText.secondary(context).copyWith(
                  color: isError ? colors.danger : colors.text2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
