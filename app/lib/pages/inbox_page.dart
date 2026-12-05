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
import 'inbox_actions.dart';
import 'inbox_canvas.dart';
import '../tasks/model.dart';
import 'inbox_note_page.dart';

/// Inbox host for messages, notes/pages and files/folders.
/// Filters and search are in-page; they are not separate root destinations.
class InboxPage extends StatefulWidget {
  const InboxPage({super.key, this.onOpenTask, this.onOpenCalendar});

  final void Function(Item task)? onOpenTask;
  final void Function(Item item)? onOpenCalendar;

  @override
  State<InboxPage> createState() => InboxPageState();
}

enum InboxFilter { all, messages, notes, files }

enum InboxView { list, canvas }

class InboxPageState extends State<InboxPage> {
  InboxFilter _filter = InboxFilter.all;
  InboxView _view = InboxView.list;
  final _composer = TextEditingController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  String? _folderId;
  Item? _openItem;
  final List<String> _pageStack = [];

  String? get openItemId => _openItem?.id;
  bool _sending = false;
  final _noteKey = GlobalKey<InboxNotePageState>();

  @override
  void dispose() {
    _composer.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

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
    });
  }

  Future<void> showQuickSwitch() async {
    final sync = AppScope.maybeOf(context);
    if (sync == null) return;
    final picked = await showQuickSwitchDialog(
      context: context,
      items: sync.items,
      currentId: _openItem?.id,
    );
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
      bindings: offWebKeyBindings(LogicalKeyboardKey.keyF, () => _searchFocus.requestFocus()),
      child: Focus(
        child: PageFrame(
          pageKey: const Key('pageInbox'),
          child: _openItem != null && sync != null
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
              : _inboxBody(context, colors, sync, wide),
        ),
      ),
    );
  }

  Widget _inboxBody(BuildContext context, AppColors colors, SyncController? sync, bool wide) {
    final rows = sync == null
        ? const <Item>[]
        : sync.inboxItems(kind: _kind, folderId: _folderId, query: _query);
    return LayoutBuilder(
      builder: (context, constraints) {
        final rail = constraints.maxWidth >= 640;
        final list = _inboxList(context, colors, sync, wide, rows);
        if (!rail) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _inboxIntro(colors, sync),
              SizedBox(
                height: Sizes.bar,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.s),
                  children: [
                    for (final filter in InboxFilter.values) _filterMark(filter),
                    const SizedBox(width: Space.s),
                    _viewMark(InboxView.list, '列表', 'inboxViewList'),
                    _viewMark(InboxView.canvas, '画布', 'inboxViewCanvas'),
                    if (sync != null) _createMenu(colors, sync),
                  ],
                ),
              ),
              Expanded(child: list),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 168,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: colors.separator)),
                  color: colors.fill.withValues(alpha: 0.45),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _inboxIntro(colors, sync),
                    for (final filter in InboxFilter.values) _filterMark(filter, expand: true),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, Space.xs),
                      child: Text('视图', style: AppText.caption.style.copyWith(color: colors.text3)),
                    ),
                    _viewMark(InboxView.list, '列表', 'inboxViewList', expand: true),
                    _viewMark(InboxView.canvas, '画布', 'inboxViewCanvas', expand: true),
                    if (sync != null)
                      Padding(
                        padding: const EdgeInsets.all(Space.s),
                        child: _createMenu(colors, sync),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(child: list),
          ],
        );
      },
    );
  }

  Widget _inboxIntro(AppColors colors, SyncController? sync) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xs),
      child: sync != null
          ? _StatusLine(sync: sync)
          : Text(
              '消息、笔记与文件在同一收件箱里筛选，而不是拆成互不相通的根级页面。',
              style: AppText.caption.style.copyWith(color: colors.text2),
            ),
    );
  }

  Widget _filterMark(InboxFilter filter, {bool expand = false}) {
    return SelectMark(
      key: Key('inboxFilter-${filter.name}'),
      label: _label(filter),
      selected: _filter == filter,
      expand: expand,
      onTap: () => setState(() => _filter = filter),
    );
  }

  Widget _viewMark(InboxView view, String label, String keyName, {bool expand = false}) {
    return SelectMark(
      key: Key(keyName),
      label: label,
      selected: _view == view,
      expand: expand,
      onTap: () => setState(() => _view = view),
    );
  }

  Widget _createMenu(AppColors colors, SyncController sync) {
    return PopupMenuButton<String>(
      key: const Key('inboxCreate'),
      tooltip: '新建',
      onSelected: (value) {
        switch (value) {
          case 'note':
            _createNote(sync);
          case 'folder':
            _createFolder(sync);
          case 'file':
            _createFile(sync);
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(key: Key('inboxCreateNote'), value: 'note', child: Text('新建页面')),
        PopupMenuItem(key: Key('inboxCreateFolder'), value: 'folder', child: Text('新建文件夹')),
        PopupMenuItem(key: Key('inboxCreateFile'), value: 'file', child: Text('添加文件')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add, size: 18, color: colors.accent),
            const SizedBox(width: Space.xs),
            Text('新建', style: AppText.bodyStrong.style.copyWith(color: colors.accent)),
          ],
        ),
      ),
    );
  }

  Widget _inboxList(
    BuildContext context,
    AppColors colors,
    SyncController? sync,
    bool wide,
    List<Item> rows,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xs),
          child: TextField(
            key: const Key('inboxSearch'),
            controller: _search,
            focusNode: _searchFocus,
            decoration: const InputDecoration(
              hintText: '搜索标题、正文或文件名…',
              prefixIcon: Icon(Icons.search, size: 18),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        if (sync != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            child: _Breadcrumb(
              sync: sync,
              folderId: _folderId,
              onRoot: () => setState(() => _folderId = null),
              onOpen: (id) => setState(() => _folderId = id),
            ),
          ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Text(
                      _hint(_filter),
                      textAlign: TextAlign.center,
                      style: AppText.body.style.copyWith(color: colors.text3),
                    ),
                  ),
                )
              : (_view == InboxView.canvas
                  ? InboxCanvas(
                      items: rows,
                      sync: sync,
                      wide: wide,
                      onOpen: _open,
                      onMore: (item) {
                        if (sync == null) return;
                        showItemActions(context: context, sync: sync, item: item, onOpen: _open);
                      },
                    )
                  : _ItemList(
                      items: rows,
                      sync: sync,
                      all: sync?.items ?? const {},
                      searching: _query.trim().isNotEmpty,
                      onOpen: _open,
                      onMore: (item) {
                        if (sync == null) return;
                        showItemActions(context: context, sync: sync, item: item, onOpen: _open);
                      },
                    )),
        ),
        if (sync != null && (_filter == InboxFilter.all || _filter == InboxFilter.messages))
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.fill,
              border: Border(top: BorderSide(color: colors.separator)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('inboxComposer'),
                      controller: _composer,
                      enabled: !_sending,
                      decoration: const InputDecoration(
                        hintText: '写一条消息并同步…',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _send(sync),
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  FilledButton(
                    key: const Key('inboxSend'),
                    onPressed: _sending ? null : () => _send(sync),
                    child: const Text('发送'),
                  ),
                ],
              ),
            ),
          ),
      ],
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
    return Wrap(
      key: const Key('inboxBreadcrumb'),
      spacing: Space.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          key: const Key('inboxCrumbRoot'),
          onPressed: folderId == null ? null : onRoot,
          child: const Text('全部'),
        ),
        for (final folder in crumbs) ...[
          Text('/', style: AppText.caption.style.copyWith(color: colors.text3)),
          TextButton(
            key: Key('inboxCrumb-${folder.id}'),
            onPressed: folder.id == folderId ? null : () => onOpen(folder.id),
            child: Text(folder.displayTitle),
          ),
        ],
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.sync});
  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final label = switch (sync.status) {
      SyncStatus.signedOut => '未登录',
      SyncStatus.connecting => '正在连接…',
      SyncStatus.online => '已同步',
      SyncStatus.offline => '离线',
      SyncStatus.syncing => '正在同步…',
    };
    final extra = sync.statusDetail;
    final queue = sync.outbox.isEmpty ? '' : ' · 待发送 ${sync.outbox.length}';
    return Text(
      key: const Key('inboxSyncStatus'),
      extra == null ? '$label$queue' : '$label · $extra$queue',
      style: AppText.caption.style.copyWith(color: colors.text3),
    );
  }
}

class _ItemList extends StatelessWidget {
  const _ItemList({
    required this.items,
    required this.sync,
    required this.all,
    required this.searching,
    required this.onOpen,
    required this.onMore,
  });

  final List<Item> items;
  final SyncController? sync;
  final Map<String, Item> all;
  final bool searching;
  final void Function(Item item) onOpen;
  final void Function(Item item) onMore;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return ListView.separated(
      key: const Key('inboxList'),
      itemCount: items.length,
      separatorBuilder: (context, index) => Divider(height: 1, color: colors.separator),
      itemBuilder: (context, i) {
        final item = items[i];
        final path = searching && item.parentId != null
            ? folderAncestors(item.parentId, all).map((f) => f.displayTitle).join(' / ')
            : null;
        final bits = <String>[
          typeLabel(item.type),
          if (item.priority != ItemPriority.standard) priorityLabel(item.priority),
          if (item.isFile && item.fileSize != null) formatFileSize(item.fileSize),
          if (item.pending) '待同步',
          if (item.conflict) '冲突副本',
          if (sync?.itemAppearsUnread(item) ?? item.markedUnread) '未读',
          if (path != null && path.isNotEmpty) path,
        ];
        final tint = priorityColor(item.priority, colors);
        return ListTile(
          key: Key('inboxItem-${item.id}'),
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.xs),
          minLeadingWidth: 72,
          leading: SizedBox(
            width: 72,
            child: Row(
            children: [
              Container(width: 4, height: 32, color: tint),
              const SizedBox(width: Space.s),
              if (sync != null)
                Checkbox(
                  key: Key('inboxDone-${item.id}'),
                  value: item.done,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) => sync!.enqueueUpdate(item.id, payload: {'done': v == true}),
                )
              else
                Icon(typeIcon(item.type), color: colors.text2),
            ],
            ),
          ),
          title: Text(
            item.displayTitle,
            style: AppText.body.style.copyWith(
              color: colors.text,
              decoration: item.done ? TextDecoration.lineThrough : null,
              fontWeight: (sync?.itemAppearsUnread(item) ?? item.markedUnread) ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          subtitle: Text(bits.join(' · '), style: AppText.caption.style.copyWith(color: colors.text3)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.isFolder) Icon(Icons.chevron_right, color: colors.text3),
              IconButton(
                key: Key('inboxMore-${item.id}'),
                tooltip: '更多',
                icon: const Icon(Icons.more_vert),
                onPressed: () => onMore(item),
              ),
            ],
          ),
          onTap: () => onOpen(item),
          onLongPress: () => onMore(item),
        );
      },
    );
  }
}
