import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/save_file.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../widgets/shell_shortcuts.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../pages/inbox_actions.dart';
import '../tasks/actions.dart';
import '../widgets/overlay_card.dart';
import '../widgets/ui.dart';
import 'block.dart';
import 'find.dart';
import 'markdown.dart';
import 'markdown_import.dart';
import 'markdown_import_dialog.dart';
import 'block_tile.dart';
import 'page_session.dart';
import 'page_tree.dart';
import 'slash.dart';
import 'slash_menu.dart';
import '../widgets/wallpaper.dart';

const _coverPalette = ['FFE8E8', 'FFF4E0', 'FFFBE6', 'E8F8EE', 'E8F3FF', 'F3E8FF', 'F2F2F7', '1D1D1F'];

const _emojiPalette = [
  '📄',
  '📝',
  '✅',
  '💡',
  '🎯',
  '📌',
  '⭐',
  '🏠',
  '📂',
  '🔖',
  '🌸',
  '🍀',
  '⚡️',
  '🔥',
  '🌈',
  '🎵',
  '📷',
  '🧪',
  '🗓️',
  '🧩',
];

/// Full-screen (in the inbox card) block editor for a page or legacy note.
class PageEditor extends StatefulWidget {
  const PageEditor({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
    this.onOpenPage,
    this.onQuickSwitch,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;
  final void Function(Item page)? onOpenPage;
  final VoidCallback? onQuickSwitch;

  @override
  State<PageEditor> createState() => PageEditorState();
}

class PageEditorState extends State<PageEditor> {
  late PageSession _session;
  final _title = TextEditingController();
  final _nodes = <String, FocusNode>{};
  bool _ready = false;
  String? _focusId;
  int _focusOffset = 0;
  String? _slashId;
  int _slashIndex = 0;
  final _known = <String>{};

  PageSession get session => _session;

  @override
  void initState() {
    super.initState();
    _title.addListener(_onTitle);
    unawaited(_boot());
  }

  @override
  void didUpdateWidget(PageEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      unawaited(_swap());
    }
  }

  @override
  void dispose() {
    _title.removeListener(_onTitle);
    _title.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    _session.dispose();
    _find.dispose();
    _replace.dispose();
    _findFocus.dispose();
    super.dispose();
  }

  Future<void> _swap() async {
    await _session.flush();
    _session.dispose();
    if (!mounted) return;
    setState(() => _ready = false);
    await _boot();
  }

  Future<void> _boot() async {
    _session = PageSession(sync: widget.sync, pageId: widget.item.id);
    _session.addListener(_onSession);
    try {
      await _session.load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _ready = true;
        });
      }
      return;
    }
    _known
      ..clear()
      ..addAll([for (final b in _session.doc.blocks) b.id]);
    _title.text = _session.doc.title;
    _ready = true;
    _focusId ??= _session.doc.visibleBlocks().cast<dynamic>().isEmpty ? null : _session.doc.visibleBlocks().first.id;
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
  }

  void _onSession() {
    if (!mounted) return;
    _loadImageBlocks();
    setState(() {});
  }

  void _onTitle() {
    if (!_ready) return;
    if (_session.doc.title == _title.text) return;
    _session.doc.title = _title.text;
    _session.markPageDirty();
  }

  FocusNode _node(String id) => _nodes.putIfAbsent(id, FocusNode.new);

  void _pruneNodes() {
    final live = {for (final b in _session.doc.blocks) b.id};
    final gone = [
      for (final id in _nodes.keys)
        if (!live.contains(id)) id,
    ];
    for (final id in gone) {
      _nodes.remove(id)?.dispose();
    }
  }

  Future<void> flush() => _session.flush();

  Future<void> close() async {
    await _session.close();
    if (mounted) widget.onClose();
  }

  void _structure({bool immediate = true}) {
    final live = {for (final b in _session.doc.blocks) b.id};
    for (final id in _known) {
      if (!live.contains(id)) _session.markRemoved(id);
    }
    for (final b in _session.doc.blocks) {
      _session.markBlockDirty(b.id);
    }
    _known
      ..clear()
      ..addAll(live);
    _session.markPageDirty();
    _pruneNodes();
    setState(() {});
    if (immediate) unawaited(_session.flush());
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
  }

  void _applyFocus() {
    final id = _focusId;
    if (id == null || !mounted) return;
    final node = _nodes[id];
    if (node == null || !node.canRequestFocus) return;
    node.requestFocus();
  }

  List<SlashCommand> get _slashHits {
    final id = _slashId;
    if (id == null) return const [];
    final text = _session.doc.byId(id)?.text ?? '';
    final q = slashQuery(text);
    if (q == null) return const [];
    return filterSlash(q);
  }

  void _updateSlash(String blockId) {
    final q = slashQuery(_session.doc.byId(blockId)?.text ?? '');
    final nextId = q == null ? null : blockId;
    if (nextId == _slashId && q == null) return;
    setState(() {
      if (_slashId != nextId) _slashIndex = 0;
      _slashId = nextId;
    });
  }

  final _imageCache = <String, Uint8List>{};
  final _imageLoading = <String>{};

  void _loadImageBlocks() {
    for (final block in _session.doc.blocks) {
      final blobId = block.imageBlobId;
      if (block.type != BlockType.image || blobId == null) continue;
      final key = '${block.id}:$blobId';
      if (_imageCache.containsKey(block.id) || _imageLoading.contains(key)) continue;
      _imageLoading.add(key);
      unawaited(
        _session.imageBytes(block.id).then((bytes) {
          _imageLoading.remove(key);
          if (!mounted) return;
          if (bytes != null) {
            _imageCache[block.id] = bytes;
          } else {
            _imageCache[block.id] = Uint8List(0);
          }
          setState(() {});
        }),
      );
    }
  }

  Future<void> _pickImage(String blockId) async {
    try {
      final file = ImagePickHook.debugPick != null
          ? await ImagePickHook.debugPick!()
          : await openFile(
              acceptedTypeGroups: const [
                XTypeGroup(
                  label: '图片',
                  extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
                  mimeTypes: ['image/*'],
                ),
              ],
            );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > maxImageBlockBytes) {
        _say('图片超过 25 MB，请先压缩，或作为文件放进收件箱');
        return;
      }
      final mime = file.mimeType ?? imageMimeFor(file.name);
      final ok = await _session.attachImageBytes(blockId, bytes, name: file.name, mime: mime);
      if (!ok) {
        _say('图片没能存下来');
        return;
      }
      _imageCache[blockId] = Uint8List.fromList(bytes);
      if (mounted) setState(() {});
    } catch (e) {
      _say('选择图片失败：$e');
    }
  }

  String _markdown() => exportPageMarkdown(_session.doc);

  String _markdownFileName() {
    final raw = _session.doc.title.trim().isEmpty ? '未命名页面' : _session.doc.title.trim();
    final safe = raw.replaceAll(RegExp(r'[\\/:*?"<>|\n\r]'), '_');
    return '${safe.length > 80 ? safe.substring(0, 80) : safe}.md';
  }

  Future<void> _exportMarkdown() async {
    try {
      final where = await saveBytesAs(
        suggestedName: _markdownFileName(),
        bytes: utf8.encode(_markdown()),
        mimeType: 'text/markdown',
        typeGroup: const XTypeGroup(label: 'Markdown', extensions: ['md'], mimeTypes: ['text/markdown']),
      );
      if (where != null) _say('已导出：$where');
    } catch (e) {
      _say('导出失败：$e');
    }
  }

  Future<void> _copyMarkdown() async {
    await Clipboard.setData(ClipboardData(text: _markdown()));
    _say('已复制为 Markdown');
  }

  Future<void> _importMarkdown() async {
    final source = await showMarkdownImportDialog(context);
    if (source == null || !mounted) return;
    final parsed = parseMarkdown(source);
    final n = appendImportedBlocks(_session.doc, parsed.blocks);
    final title = parsed.title?.trim() ?? '';
    if (title.isNotEmpty && _session.doc.title.trim().isEmpty) {
      _session.doc.title = title;
      _title.text = title;
    }
    _structure();
    _say(n == 0 ? '没有可导入的内容' : '已导入 $n 个块');
  }

  Future<void> _saveTemplate() async {
    await _session.flush();
    final t = await _session.sync.saveAsTemplate(_session.pageId);
    _say(t == null ? '没能保存模板' : '已另存为模板，可在「新建 → 从模板新建」使用');
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _applySlash(SlashCommand cmd) async {
    final id = _slashId;
    if (id == null) return;
    final leftover = (_session.doc.byId(id)?.text ?? '').replaceFirst(RegExp(r'^/[^\n]*'), '').trim();
    _session.doc.setType(id, cmd.type);
    _session.doc.setText(id, leftover);
    _slashId = null;
    if (cmd.type == BlockType.childPage) {
      await _session.createChildPage(blockId: id, title: leftover.isEmpty ? '未命名页面' : leftover);
    }
    if (cmd.type == BlockType.divider) {
      _focusId = _session.doc.insert(afterId: id).id;
      _focusOffset = 0;
    } else {
      _focusId = id;
      _focusOffset = leftover.length;
    }
    _structure();
  }

  void _onText(String id, String text, int start, int deleted, int inserted) {
    final atomic = text == '---' || text == '***' || text == '```';
    final completed = atomic || text.endsWith(' ');
    final shortcut = completed ? _session.doc.applyMarkdownShortcut(id, text) : null;
    if (shortcut != null) {
      _slashId = null;
      _focusId = id;
      _focusOffset = shortcut.text.length;
      if (shortcut.type == BlockType.divider) {
        _focusId = _session.doc.insert(afterId: id).id;
        _focusOffset = 0;
      }
      _structure();
      return;
    }
    _session.doc.setText(id, text, replaceStart: start, deleted: deleted, inserted: inserted);
    _session.markBlockDirty(id);
    _session.markPageDirty();
    _updateSlash(id);
  }

  void _split(String id, int caret) {
    final created = _session.doc.split(id, caret);
    _slashId = null;
    _focusId = created.id;
    _focusOffset = 0;
    _structure();
  }

  void _merge(String id) {
    final result = _session.doc.mergeWithPrevious(id);
    _slashId = null;
    if (result == null) return;
    _focusId = result.$1.id;
    _focusOffset = result.$2;
    _structure();
  }

  void _indent(String id, int delta) {
    _session.doc.setIndent(id, delta);
    _focusId = id;
    _structure();
  }

  void _toggleMark(String id, String mark, {String? href}) {
    final node = _nodes[id];
    final ctx = node?.context;
    var start = 0;
    var end = 0;
    if (ctx != null) {
      final editable = ctx.findAncestorWidgetOfExactType<EditableText>();
      final sel = editable?.controller.selection;
      if (sel != null && sel.isValid) {
        start = sel.start;
        end = sel.end;
      }
    }
    if (end <= start) return;
    _session.doc.toggleMark(id, mark, start, end, href: href);
    _session.markBlockDirty(id);
    setState(() {});
  }

  Future<void> _askLink(String id) async {
    final href = await promptText(
      context: context,
      title: '链接',
      label: '地址',
      fieldKey: const Key('linkHrefField'),
      submitKey: const Key('linkHrefSubmit'),
    );
    if (href == null || href.isEmpty) return;
    _toggleMark(id, 'link', href: href);
  }

  KeyEventResult _extraKeys(KeyEvent event, EditorBlock block, TextEditingController ctl) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_slashId == block.id) {
      final hits = _slashHits;
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        if (hits.isNotEmpty) setState(() => _slashIndex = (_slashIndex + 1) % hits.length);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        if (hits.isNotEmpty) {
          setState(() => _slashIndex = (_slashIndex - 1 + hits.length) % hits.length);
        }
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.enter && event is KeyDownEvent) {
        if (hits.isNotEmpty) unawaited(_applySlash(hits[_slashIndex.clamp(0, hits.length - 1)]));
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape && event is KeyDownEvent) {
        setState(() => _slashId = null);
        return KeyEventResult.handled;
      }
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isMeta = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    if (isMeta && event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        _session.doc.redo();
      } else {
        _session.doc.undo();
      }
      _title.text = _session.doc.title;
      _structure();
      return KeyEventResult.handled;
    }
    if (isMeta && event.logicalKey == LogicalKeyboardKey.keyY) {
      _session.doc.redo();
      _title.text = _session.doc.title;
      _structure();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp || event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
      final text = ctl.text;
      final off = ctl.selection.extentOffset.clamp(0, text.length);
      final first = !text.substring(0, off).contains('\n');
      final last = !text.substring(off).contains('\n');
      if ((down && last) || (!down && first)) {
        final vis = _session.doc.visibleBlocks();
        final i = vis.indexWhere((b) => b.id == block.id);
        final j = i + (down ? 1 : -1);
        if (i >= 0 && j >= 0 && j < vis.length && blockHasText(vis[j].type)) {
          _focusId = vis[j].id;
          _focusOffset = down ? 0 : vis[j].text.length;
          _applyFocus();
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _blockMenu(String id) async {
    final colors = AppColors.ofContext(context);
    final action = await showOverlayCard<String>(
      context: context,
      builder: (context) => OverlayCard(
        child: Column(
          key: const Key('blockMenu'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('块操作', style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.s),
            for (final cmd in slashCatalog)
              ListTile(
                dense: true,
                title: Text('转为${cmd.label}'),
                onTap: () => Navigator.pop(context, 'type:${cmd.type.name}'),
              ),
            if (_session.doc.byId(id)?.type == BlockType.todo)
              ListTile(
                key: const Key('blockTrackTask'),
                dense: true,
                title: const Text('在任务仪表盘中跟踪'),
                onTap: () => Navigator.pop(context, 'track'),
              ),
            ListTile(dense: true, title: const Text('在下方插入'), onTap: () => Navigator.pop(context, 'insert')),
            ListTile(
              dense: true,
              title: Text('删除', style: TextStyle(color: colors.danger)),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == null) return;
    if (action.startsWith('type:')) {
      final name = action.substring(5);
      final type = BlockType.values.firstWhere((t) => t.name == name, orElse: () => BlockType.paragraph);
      _session.doc.setType(id, type);
      if (type == BlockType.childPage) {
        await _session.createChildPage(blockId: id);
      }
      _structure();
      return;
    }
    if (action == 'insert') {
      final created = _session.doc.insert(afterId: id);
      _focusId = created.id;
      _focusOffset = 0;
      _structure();
      return;
    }
    if (action == 'track') {
      final block = _session.doc.byId(id);
      await _session.flush();
      final task = await trackBlockAsTask(
        widget.sync,
        blockId: id,
        title: (block?.text ?? '').trim(),
        checked: block?.checked ?? false,
      );
      block?.extra['task_id'] = task.id;
      _session.markBlockDirty(id);
      await _session.flush();
      if (mounted) setState(() {});
      return;
    }
    if (action == 'delete') {
      _session.doc.deleteBlock(id);
      _focusId = _session.doc.visibleBlocks().isEmpty ? null : _session.doc.visibleBlocks().first.id;
      _focusOffset = 0;
      _structure();
    }
  }

  int _depthOf(EditorBlock block) {
    var d = 0;
    var pid = block.parentBlockId;
    final seen = <String>{};
    while (pid != null && seen.add(pid)) {
      d++;
      pid = _session.doc.byId(pid)?.parentBlockId;
    }
    return d;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    if (!_ready) {
      return const Column(
        key: Key('pageNoteEditor'),
        children: [
          SizedBox(height: 80),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }
    final doc = _session.doc;
    final crumbs = pageAncestors(widget.item.id, widget.sync.items);
    final vis = doc.visibleBlocks();
    final firstText = vis.cast<EditorBlock?>().firstWhere((b) => b != null && blockHasText(b.type), orElse: () => null);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => unawaited(flush()),
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => unawaited(flush()),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => widget.onQuickSwitch?.call(),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => widget.onQuickSwitch?.call(),
        ...offWebKeyBindings(LogicalKeyboardKey.keyF, () => _openFind()),
      },
      child: Focus(
        autofocus: true,
        // A document is a full-screen reading surface: opaque paper over a
        // wallpaper (design-system §11: full-screen pages are opaque), so body
        // text never sits on the image.
        child: Material(
          key: const Key('editorPaper'),
          type: MaterialType.canvas,
          color: WallpaperScope.of(context) ? colors.elevated : colors.background,
          child: Column(
            key: const Key('pageNoteEditor'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topBar(colors, crumbs),
              if (doc.coverColor != null) _cover(colors, doc.coverColor!),
              _findBar(colors),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: EditorType.maxWidth),
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.only(bottom: Space.xxxl),
                      header: _header(colors),
                      itemCount: vis.length,
                      onReorderItem: (from, to) {
                        _session.doc.reorderVisible(from, to);
                        _structure();
                      },
                      itemBuilder: (context, i) {
                        final block = vis[i];
                        final child = block.childPageId == null ? null : widget.sync.items[block.childPageId!];
                        final showSlash = _slashId == block.id;
                        final hits = showSlash ? _slashHits : const <SlashCommand>[];
                        return BlockTile(
                          key: ValueKey(block.id),
                          block: block,
                          doc: doc,
                          depth: _depthOf(block),
                          reorderIndex: i,
                          caret: _focusId == block.id ? _focusOffset : null,
                          focusNode: _node(block.id),
                          showNoteBodyKey: firstText?.id == block.id,
                          childTitle: child?.displayTitle ?? (block.text.isEmpty ? null : block.text),
                          below: showSlash
                              ? Padding(
                                  padding: const EdgeInsets.only(top: Space.xs, bottom: Space.s),
                                  child: SlashMenu(
                                    commands: hits,
                                    selected: hits.isEmpty ? 0 : _slashIndex.clamp(0, hits.length - 1),
                                    onSelect: (cmd) => unawaited(_applySlash(cmd)),
                                    onHover: (idx) => setState(() => _slashIndex = idx),
                                  ),
                                )
                              : null,
                          onText: (t, s, d, ins) => _onText(block.id, t, s, d, ins),
                          onSplit: (c) => _split(block.id, c),
                          onMerge: () => _merge(block.id),
                          onIndent: (d) => _indent(block.id, d),
                          onToggleMark: (m) => _toggleMark(block.id, m),
                          onAskLink: () => unawaited(_askLink(block.id)),
                          onKeyExtra: _extraKeys,
                          onChecked: (v) {
                            _session.doc.setChecked(block.id, v);
                            _structure();
                            unawaited(applyTodoBlockChecked(widget.sync, block.id, v));
                          },
                          onCollapsed: (v) {
                            _session.doc.setCollapsed(block.id, v);
                            _session.markBlockDirty(block.id);
                            setState(() {});
                          },
                          onOpenChild: child == null ? null : () => widget.onOpenPage?.call(child),
                          onUrl: (u) {
                            block.url = u;
                            _session.markBlockDirty(block.id);
                          },
                          imageData: block.imageBlobId == null ? null : _imageCache[block.id],
                          onPickImage: () => unawaited(_pickImage(block.id)),
                          onRemoveImage: () {
                            _session.clearImageBlob(block.id);
                            _imageCache.remove(block.id);
                            _session.markBlockDirty(block.id);
                            setState(() {});
                          },
                          onMenu: () => unawaited(_blockMenu(block.id)),
                        );
                      },
                    ),
                  ),
                ),
              ),
              _statsBar(colors),
            ],
          ),
        ),
      ),
    );
  }

  bool _findOpen = false;
  bool _replaceOpen = false;
  final _find = TextEditingController();
  final _replace = TextEditingController();
  final _findFocus = FocusNode();
  int _findIndex = 0;

  List<FindHit> get _hits => findInBlocks(_session.doc.visibleBlocks(), _find.text);

  void _openFind({bool replace = false}) {
    setState(() {
      _findOpen = true;
      if (replace) _replaceOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _findFocus.requestFocus();
    });
  }

  void _closeFind() {
    setState(() {
      _findOpen = false;
      _replaceOpen = false;
    });
  }

  void _stepFind(int delta) {
    final hits = _hits;
    if (hits.isEmpty) return;
    setState(() => _findIndex = (_findIndex + delta) % hits.length);
    _showHit(hits[_findIndex]);
  }

  void _showHit(FindHit hit) {
    setState(() => _focusId = hit.blockId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _nodes[hit.blockId]?.context;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 150));
      final editable = ctx.findAncestorWidgetOfExactType<EditableText>();
      editable?.controller.selection = TextSelection(baseOffset: hit.start, extentOffset: hit.end);
    });
  }

  void _replaceHit(FindHit hit) {
    final block = _session.doc.byId(hit.blockId);
    if (block == null) return;
    final text = block.text.replaceRange(hit.start, hit.end, _replace.text);
    _session.doc.setText(
      hit.blockId,
      text,
      replaceStart: hit.start,
      deleted: hit.end - hit.start,
      inserted: _replace.text.length,
    );
    _session.markBlockDirty(hit.blockId);
  }

  void _replaceCurrent() {
    final hits = _hits;
    if (hits.isEmpty) return;
    _replaceHit(hits[_findIndex % hits.length]);
    final after = _hits;
    if (after.isNotEmpty) {
      _findIndex = _findIndex % after.length;
      _showHit(after[_findIndex]);
    }
    setState(() {});
  }

  void _replaceAll() {
    final hits = _hits;
    if (hits.isEmpty) return;
    // From the end so offsets of earlier hits stay valid.
    for (final hit in hits.reversed) {
      _replaceHit(hit);
    }
    setState(() => _findIndex = 0);
  }

  Widget _findBar(AppColors colors) {
    if (!_findOpen) return const SizedBox.shrink();
    final hits = _hits;
    final label = _find.text.isEmpty ? '' : (hits.isEmpty ? '无结果' : '${(_findIndex % hits.length) + 1}/${hits.length}');
    return Container(
      key: const Key('editorFindBar'),
      padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.search, size: 18),
              const SizedBox(width: Space.s),
              Expanded(
                child: TextField(
                  key: const Key('editorFindField'),
                  controller: _find,
                  focusNode: _findFocus,
                  decoration: const InputDecoration(
                    hintText: '在本页查找',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() => _findIndex = 0),
                  onSubmitted: (_) => _stepFind(1),
                ),
              ),
              Text(
                label,
                key: const Key('editorFindCount'),
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
              IconButton(
                key: const Key('editorFindPrev'),
                tooltip: '上一个',
                onPressed: hits.isEmpty ? null : () => _stepFind(-1),
                icon: const Icon(Icons.keyboard_arrow_up, size: 20),
              ),
              IconButton(
                key: const Key('editorFindNext'),
                tooltip: '下一个',
                onPressed: hits.isEmpty ? null : () => _stepFind(1),
                icon: const Icon(Icons.keyboard_arrow_down, size: 20),
              ),
              IconButton(
                tooltip: _replaceOpen ? '收起替换' : '替换',
                onPressed: () => setState(() => _replaceOpen = !_replaceOpen),
                icon: const Icon(Icons.find_replace, size: 20),
              ),
              IconButton(
                key: const Key('editorFindClose'),
                tooltip: '关闭',
                onPressed: _closeFind,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          if (_replaceOpen)
            Row(
              children: [
                const Icon(Icons.edit_outlined, size: 18),
                const SizedBox(width: Space.s),
                Expanded(
                  child: TextField(
                    key: const Key('editorReplaceField'),
                    controller: _replace,
                    decoration: const InputDecoration(
                      hintText: '替换为',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('editorReplaceOne'),
                  onPressed: hits.isEmpty ? null : _replaceCurrent,
                  child: const Text('替换'),
                ),
                TextButton(
                  key: const Key('editorReplaceAll'),
                  onPressed: hits.isEmpty ? null : _replaceAll,
                  child: const Text('全部替换'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _statsBar(AppColors colors) {
    final stats = textStats(_session.doc.blocks, title: _session.doc.title);
    if (stats.chars == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
      child: Align(
        alignment: Alignment.centerRight,
        child: Text(
          '${stats.words} 字词 · ${stats.chars} 字符',
          key: const Key('editorStats'),
          style: AppText.caption.style.copyWith(color: colors.text3),
        ),
      ),
    );
  }

  Widget _topBar(AppColors colors, List<Item> crumbs) {
    String status;
    if (_session.lastError != null) {
      status = '保存失败';
    } else if (_session.saving) {
      status = '保存中…';
    } else {
      status = '已保存';
    }
    final m = Metrics.of(context);
    Widget cmd(String tip, IconData icon, VoidCallback? onTap, {Key? key}) => IconButton(
      key: key,
      tooltip: tip,
      onPressed: onTap,
      icon: Icon(icon, size: m.icon + (m == Metrics.desktop ? 2 : 0)),
      style: IconButton.styleFrom(
        minimumSize: Size.square(m.hitTarget),
        fixedSize: Size.square(m == Metrics.desktop ? m.control : m.hitTarget),
        padding: EdgeInsets.zero,
        foregroundColor: colors.text2,
      ),
    );
    // Notion-like page chrome: one quiet bar (48 desktop / 64 phone), back +
    // breadcrumb on the left, save state as quiet text, a few 16px commands.
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: SizedBox(
        height: m == Metrics.desktop ? 48 : m.appBar,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: m == Metrics.desktop ? Space.m : Space.xs),
          child: Row(
            children: [
              cmd('返回', AppIcons.back, () => unawaited(close()), key: const Key('noteBack')),
            const SizedBox(width: Space.xs),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < crumbs.length; i++) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                          child: Text('/', style: AppText.body.style.copyWith(color: colors.text3)),
                        ),
                      InkWell(
                        borderRadius: BorderRadius.circular(m.controlRadius),
                        onTap: i == crumbs.length - 1
                            ? null
                            : () {
                                final item = crumbs[i];
                                if (item.type == 'page' || item.type == 'note') widget.onOpenPage?.call(item);
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.xs),
                          child: Text(
                            crumbs[i].displayTitle,
                            maxLines: 1,
                            style: AppText.body.style.copyWith(
                              color: i == crumbs.length - 1 ? colors.text : colors.text2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Tooltip(
              message: _session.lastError != null ? '点按重试保存' : '点按立即保存（Ctrl S）',
              child: InkWell(
                key: const Key('noteSave'),
                borderRadius: BorderRadius.circular(m.controlRadius),
                onTap: () => unawaited(flush()),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
                  child: Text(
                    status,
                    style: AppText.caption.style.copyWith(
                      color: _session.lastError != null ? colors.danger : colors.text3,
                    ),
                  ),
                ),
              ),
            ),
            cmd('快速切换（Ctrl K）', AppIcons.search, widget.onQuickSwitch, key: const Key('noteQuickSwitch')),
            cmd(
              '撤销（Ctrl Z）',
              AppIcons.undo,
              _session.doc.canUndo
                  ? () {
                      _session.doc.undo();
                      _title.text = _session.doc.title;
                      _structure();
                    }
                  : null,
            ),
            cmd(
              '重做（Ctrl Shift Z）',
              AppIcons.redo,
              _session.doc.canRedo
                  ? () {
                      _session.doc.redo();
                      _title.text = _session.doc.title;
                      _structure();
                    }
                  : null,
            ),
            PopupMenuButton<String>(
              key: const Key('noteMore'),
              tooltip: '更多',
              icon: Icon(AppIcons.more, size: m.icon + 2, color: colors.text2),
              onSelected: (value) {
                if (value == 'markdown') unawaited(_exportMarkdown());
                if (value == 'copy') unawaited(_copyMarkdown());
                if (value == 'find') _openFind();
                if (value == 'import') unawaited(_importMarkdown());
                if (value == 'template') unawaited(_saveTemplate());
              },
              itemBuilder: (context) => [
                PopupMenuItem(value: 'find', height: m.rowOneLine, child: const Text('在本页查找')),
                PopupMenuItem(value: 'markdown', height: m.rowOneLine, child: const Text('导出为 Markdown')),
                PopupMenuItem(value: 'copy', height: m.rowOneLine, child: const Text('复制为 Markdown')),
                PopupMenuItem(value: 'import', height: m.rowOneLine, child: const Text('导入 Markdown…')),
                if (_session.sync.items[_session.pageId] case final p? when !isTemplate(p))
                  PopupMenuItem(value: 'template', height: m.rowOneLine, child: const Text('另存为模板')),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _header(AppColors colors) {
    final doc = _session.doc;
    final m = Metrics.of(context);
    Widget quiet(String label, IconData icon, VoidCallback onTap, {Key? key}) => TextButton.icon(
      key: key,
      onPressed: onTap,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: colors.text3,
        backgroundColor: Colors.transparent,
        minimumSize: Size(0, m == Metrics.desktop ? 28 : m.hitTarget),
        padding: const EdgeInsets.symmetric(horizontal: Space.s),
        textStyle: AppText.caption.style,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(left: 28, right: Space.m, top: doc.coverColor == null ? Space.xxl : 0, bottom: Space.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Notion: the icon is shown only when set; otherwise "添加图标" and
          // "添加封面" sit quietly above the title. No default emoji.
          if (doc.icon != null)
            InkWell(
              key: const Key('pageIcon'),
              onTap: _pickEmoji,
              borderRadius: BorderRadius.circular(m.controlRadius),
              child: Padding(
                padding: const EdgeInsets.only(bottom: Space.s),
                child: Text(doc.icon!, style: const TextStyle(fontSize: 48, height: 1.1)),
              ),
            ),
          Wrap(
            spacing: Space.xs,
            children: [
              if (doc.icon == null) quiet('添加图标', Icons.mood_outlined, _pickEmoji, key: const Key('pageIcon')),
              quiet(
                doc.coverColor == null ? '添加封面' : '更换封面',
                Icons.image_outlined,
                _pickCover,
                key: const Key('pageCoverBtn'),
              ),
              if (doc.coverColor != null)
                quiet('移除封面', Icons.hide_image_outlined, () {
                  doc.coverColor = null;
                  _session.markPageDirty();
                  setState(() {});
                }),
            ],
          ),
          const SizedBox(height: Space.xs),
          TextField(
            key: const Key('noteTitle'),
            controller: _title,
            style: EditorType.pageTitle.style.copyWith(color: colors.text),
            decoration: InputDecoration(
              hintText: '无标题',
              hintStyle: EditorType.pageTitle.style.copyWith(color: colors.text3),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
            ),
          ),
          _formatBar(colors),
        ],
      ),
    );
  }

  Widget _formatBar(AppColors colors) {
    Widget btn(String tip, IconData icon, VoidCallback onTap, {Key? key}) {
      return IconButton(
        key: key,
        tooltip: tip,
        onPressed: onTap,
        icon: Icon(icon, size: 15),
        style: IconButton.styleFrom(
          foregroundColor: colors.text2,
          minimumSize: const Size.square(28),
          fixedSize: const Size.square(28),
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
      );
    }

    String? focused;
    for (final e in _nodes.entries) {
      if (e.value.hasFocus) focused = e.key;
    }
    focused ??= _focusId;
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          color: baseWash(colors),
          borderRadius: BorderRadius.circular(Radii.small),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            btn('粗体 (Ctrl+B)', Icons.format_bold_rounded, () {
              if (focused != null) _toggleMark(focused, 'bold');
            }, key: const Key('fmtBold')),
            btn('斜体 (Ctrl+I)', Icons.format_italic_rounded, () {
              if (focused != null) _toggleMark(focused, 'italic');
            }, key: const Key('fmtItalic')),
            btn('行内代码 (Ctrl+E)', Icons.code_rounded, () {
              if (focused != null) _toggleMark(focused, 'code');
            }, key: const Key('fmtCode')),
            btn('删除线 (Ctrl+Shift+S)', Icons.strikethrough_s_rounded, () {
              if (focused != null) _toggleMark(focused, 'strikethrough');
            }, key: const Key('fmtStrike')),
            Container(width: 1, height: 14, margin: const EdgeInsets.symmetric(horizontal: 2), color: colors.separator),
            btn('链接 (Ctrl+Shift+K)', Icons.link_rounded, () {
              if (focused != null) unawaited(_askLink(focused));
            }, key: const Key('fmtLink')),
          ],
        ),
      ),
    );
  }

  Widget _cover(AppColors colors, String hex) {
    final value = int.tryParse(hex, radix: 16);
    final color = value == null ? colors.fill : Color(0xFF000000 | value);
    return Container(
      key: const Key('pageCover'),
      height: 120,
      margin: const EdgeInsets.only(bottom: Space.s),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.card)),
    );
  }

  Future<void> _pickEmoji() async {
    final picked = await showOverlayCard<String>(
      context: context,
      builder: (context) => OverlayCard(
        child: Wrap(
          key: const Key('emojiPicker'),
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            for (final e in _emojiPalette)
              InkWell(
                onTap: () => Navigator.pop(context, e),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(child: Text(e, style: const TextStyle(fontSize: 24))),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    _session.doc.icon = picked;
    _session.markPageDirty();
    setState(() {});
  }

  Future<void> _pickCover() async {
    final picked = await showOverlayCard<String>(
      context: context,
      builder: (context) => OverlayCard(
        child: Wrap(
          key: const Key('coverPicker'),
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            for (final hex in _coverPalette)
              InkWell(
                onTap: () => Navigator.pop(context, hex),
                child: Container(
                  width: 44,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Color(0xFF000000 | int.parse(hex, radix: 16)),
                    borderRadius: BorderRadius.circular(Radii.extraSmall),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    _session.doc.coverColor = picked;
    _session.markPageDirty();
    setState(() {});
  }
}

/// Test hook for the image picker.
class ImagePickHook {
  static Future<XFile?> Function()? debugPick;
}
