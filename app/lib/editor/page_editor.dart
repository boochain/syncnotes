import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../apple/apple_components.dart';
import '../apple/apple_theme.dart';
import '../l10n/strings.dart';
import '../m3/m3_components.dart';
import '../m3/m3_theme.dart';
import '../pages/inbox_actions.dart';
import '../platform/file_pick.dart';
import '../platform/save_file.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/actions.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../widgets/shell_shortcuts.dart';
import '../widgets/ui.dart';
import '../widgets/wallpaper.dart';
import 'block.dart';
import 'block_tile.dart';
import 'find.dart';
import 'markdown.dart';
import 'markdown_import.dart';
import 'markdown_import_dialog.dart';
import 'page_session.dart';
import 'page_tree.dart';
import 'slash.dart';
import 'slash_menu.dart';

const _coverPalette = [
  'FFE8E8',
  'FFF4E0',
  'FFFBE6',
  'E8F8EE',
  'E8F3FF',
  'F3E8FF',
  'F2F2F7',
  '1D1D1F',
];

/// Full-screen Notion-grade block editor for a page or note.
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
  PageSession? _sessionOrNull;
  PageSession get _session => _sessionOrNull!;
  int _bootSeq = 0;
  final _title = TextEditingController();
  final _titleFocus = FocusNode();
  final _scroll = ScrollController();
  final _nodes = <String, FocusNode>{};
  bool _ready = false;
  bool _closing = false;
  String? _loadError;
  bool _headerHovered = false;
  String? _focusId;
  int _focusOffset = 0;
  int _caretToken = 0;
  String? _slashId;
  int _slashIndex = 0;
  final _known = <String>{};

  PageSession get session => _session;

  void _jumpFocus(String? id, [int offset = 0]) {
    _focusId = id;
    _focusOffset = offset;
    _caretToken++;
  }

  @override
  void initState() {
    super.initState();
    _title.addListener(_onTitle);
    _titleFocus.onKeyEvent = (_, event) {
      if (_title.value.composing.isValid && !_title.value.composing.isCollapsed) {
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.enter &&
          !HardwareKeyboard.instance.isShiftPressed) {
        final vis = _ready ? _session.doc.visibleBlocks() : const <EditorBlock>[];
        if (vis.isNotEmpty) {
          _jumpFocus(vis.first.id, 0);
          setState(() {});
          WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    _findFocus.onKeyEvent = (_, event) {
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
        _closeFind();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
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
    _bootSeq++;
    _title.removeListener(_onTitle);
    _title.dispose();
    _titleFocus.dispose();
    _scroll.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    final s = _sessionOrNull;
    _sessionOrNull = null;
    s?.removeListener(_onSession);
    s?.dispose();
    _find.dispose();
    _replace.dispose();
    _findFocus.dispose();
    super.dispose();
  }

  Future<void> _swap() async {
    final prev = _sessionOrNull;
    _sessionOrNull = null;
    _bootSeq++;
    if (prev != null) {
      prev.removeListener(_onSession);
      await prev.flush(awaitSync: false);
      prev.dispose();
    }
    if (!mounted) return;
    for (final n in _nodes.values) {
      n.dispose();
    }
    _nodes.clear();
    _imageCache.clear();
    _imageLoading.clear();
    _imageFailed.clear();
    _focusId = null;
    _focusOffset = 0;
    _caretToken = 0;
    _slashId = null;
    _slashIndex = 0;
    _findOpen = false;
    _replaceOpen = false;
    _loadError = null;
    _find.clear();
    _replace.clear();
    setState(() => _ready = false);
    await _boot();
  }

  Future<void> _boot() async {
    final seq = ++_bootSeq;
    _loadError = null;
    final next = PageSession(sync: widget.sync, pageId: widget.item.id);
    try {
      await next.load();
    } catch (e) {
      next.dispose();
      if (mounted && seq == _bootSeq) {
        setState(() {
          _ready = false;
          _loadError = e.toString();
        });
      }
      return;
    }
    if (!mounted || seq != _bootSeq) {
      next.dispose();
      return;
    }
    _sessionOrNull?.removeListener(_onSession);
    _sessionOrNull?.dispose();
    _sessionOrNull = next;
    next.addListener(_onSession);
    _known
      ..clear()
      ..addAll([for (final b in next.doc.blocks) b.id]);
    _title.text = next.doc.title;
    _ready = true;
    final vis = next.doc.visibleBlocks();
    if (_focusId == null && vis.isNotEmpty) {
      _jumpFocus(vis.first.id, 0);
    }
    _loadImageBlocks();
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
  }

  void _onSession() {
    if (!mounted || !_ready || _sessionOrNull == null) return;
    if (widget.sync.status == SyncStatus.online && _imageFailed.isNotEmpty) {
      _imageFailed.clear();
    }
    _loadImageBlocks();
    setState(() {});
  }

  void _onTitle() {
    if (!_ready || _sessionOrNull == null) return;
    if (_session.doc.title == _title.text) return;
    _session.doc.title = _title.text;
    _session.markPageDirty();
  }

  FocusNode _node(String id) => _nodes.putIfAbsent(id, () {
    final node = FocusNode();
    node.addListener(() {
      if (node.hasFocus && _focusId != id && mounted) {
        setState(() => _focusId = id);
      }
    });
    return node;
  });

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

  Future<void> flush() => _sessionOrNull?.flush() ?? Future<void>.value();

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    try {
      await _sessionOrNull?.close();
      if (mounted) widget.onClose();
    } finally {
      _closing = false;
    }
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

  void _focusOrAppendTrailingParagraph() {
    final vis = _session.doc.visibleBlocks();
    if (vis.isNotEmpty) {
      final last = vis.last;
      if (last.type == BlockType.paragraph && last.text.isEmpty) {
        setState(() => _jumpFocus(last.id, 0));
        WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
        return;
      }
      final created = _session.doc.insert(afterId: last.id);
      _jumpFocus(created.id, 0);
      _structure();
      return;
    }
    final created = _session.doc.insert();
    _jumpFocus(created.id, 0);
    _structure();
  }

  void _insertBlockBelow(String afterId, {bool openSlash = true}) {
    final block = _session.doc.byId(afterId);
    if (block != null &&
        block.type == BlockType.paragraph &&
        block.text.isEmpty &&
        openSlash) {
      _session.doc.setText(afterId, '/');
      _session.markBlockDirty(afterId);
      _jumpFocus(afterId, 1);
      _slashId = afterId;
      _slashIndex = 0;
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
      return;
    }
    final created = _session.doc.insert(
      afterId: afterId,
      text: openSlash ? '/' : '',
    );
    _jumpFocus(created.id, openSlash ? 1 : 0);
    if (openSlash) {
      _slashId = created.id;
      _slashIndex = 0;
    }
    _structure();
  }

  List<SlashCommand> get _slashHits {
    final id = _slashId;
    if (id == null) return const [];
    final block = _session.doc.byId(id);
    if (block == null || block.type == BlockType.code) return const [];
    final q = slashQuery(block.text);
    if (q == null) return const [];
    return filterSlash(q);
  }

  void _updateSlash(String blockId) {
    final block = _session.doc.byId(blockId);
    if (block == null || block.type == BlockType.code) {
      if (_slashId != null) setState(() => _slashId = null);
      return;
    }
    final q = slashQuery(block.text);
    final nextId = q == null ? null : blockId;
    if (nextId == _slashId && q == null) return;
    setState(() {
      if (_slashId != nextId) _slashIndex = 0;
      _slashId = nextId;
    });
  }

  final _imageCache = <String, Uint8List>{};
  final _imageLoading = <String>{};
  final _imageFailed = <String>{};

  String _imageCacheKey(EditorBlock block) => '${block.id}:${block.imageBlobId ?? ''}';

  void _loadImageBlocks() {
    final seq = _bootSeq;
    for (final block in _session.doc.blocks) {
      final blobId = block.imageBlobId;
      if (block.type != BlockType.image || blobId == null) continue;
      final key = '${block.id}:$blobId';
      if (_imageCache.containsKey(key) ||
          _imageLoading.contains(key) ||
          _imageFailed.contains(key)) {
        continue;
      }
      _imageLoading.add(key);
      unawaited(
        _session.imageBytes(block.id).then((bytes) {
          _imageLoading.remove(key);
          if (!mounted || seq != _bootSeq) return;
          if (bytes != null && bytes.isNotEmpty) {
            _imageCache[key] = bytes;
            _imageFailed.remove(key);
          } else {
            _imageFailed.add(key);
          }
          setState(() {});
        }),
      );
    }
  }

  void _retryImageBlock(EditorBlock block) {
    final key = _imageCacheKey(block);
    _imageFailed.remove(key);
    _imageCache.remove(key);
    _loadImageBlocks();
    setState(() {});
  }

  Future<void> _pickImage(String blockId) async {
    try {
      final List<int> bytes;
      final String name;
      final String? pickedMime;
      if (ImagePickHook.debugPick != null) {
        final file = await ImagePickHook.debugPick!();
        if (file == null) return;
        bytes = await file.readAsBytes();
        name = file.name;
        pickedMime = file.mimeType;
      } else {
        final file = await pickSinglePlatformFile(
          acceptedTypeGroups: [
            XTypeGroup(
              label: tr('图片', 'Images'),
              extensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
              mimeTypes: const ['image/*'],
            ),
          ],
        );
        if (file == null) return;
        try {
          final len = await file.length();
          if (len > maxImageBlockBytes) {
            _say(
              tr(
                '图片超过 25 MB，请先压缩，或作为文件放进收件箱',
                'Image exceeds 25 MB. Compress it or upload as a file in Inbox.',
              ),
            );
            return;
          }
          bytes = await file.readAsBytes();
          name = file.name;
          pickedMime = file.mime;
        } finally {
          await file.cleanupTemporary();
        }
      }
      if (bytes.length > maxImageBlockBytes) {
        _say(
          tr(
            '图片超过 25 MB，请先压缩，或作为文件放进收件箱',
            'Image exceeds 25 MB. Compress it or upload as a file in Inbox.',
          ),
        );
        return;
      }
      final mime = pickedMime ?? imageMimeFor(name);
      final ok = await _session.attachImageBytes(
        blockId,
        bytes,
        name: name,
        mime: mime,
      );
      if (!ok) {
        _say(tr('图片没能存下来', 'Could not save image'));
        return;
      }
      final updatedBlock = _session.doc.byId(blockId);
      if (updatedBlock != null && updatedBlock.imageBlobId != null) {
        final key = _imageCacheKey(updatedBlock);
        _imageFailed.remove(key);
        _imageCache[key] = Uint8List.fromList(bytes);
      }
      if (mounted) setState(() {});
    } catch (e) {
      _say('${tr('选择图片失败', 'Failed to pick image')}: $e');
    }
  }

  String _markdown() => exportPageMarkdown(_session.doc);

  String _markdownFileName() {
    final raw = _session.doc.title.trim().isEmpty
        ? tr('未命名页面', 'Untitled')
        : _session.doc.title.trim();
    final safe = raw.replaceAll(RegExp(r'[\\/:*?"<>|\n\r]'), '_');
    return '${safe.length > 80 ? safe.substring(0, 80) : safe}.md';
  }

  Future<void> _exportMarkdown() async {
    try {
      final where = await saveBytesAs(
        suggestedName: _markdownFileName(),
        bytes: utf8.encode(_markdown()),
        mimeType: 'text/markdown',
        typeGroup: const XTypeGroup(
          label: 'Markdown',
          extensions: ['md'],
          mimeTypes: ['text/markdown'],
        ),
      );
      if (where != null) _say('${tr('已导出', 'Exported')}: $where');
    } catch (e) {
      _say('${tr('导出失败', 'Export failed')}: $e');
    }
  }

  Future<void> _copyMarkdown() async {
    await Clipboard.setData(ClipboardData(text: _markdown()));
    _say(tr('已复制为 Markdown', 'Copied as Markdown'));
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
    _say(
      n == 0
          ? tr('没有可导入的内容', 'Nothing to import')
          : tr('已导入 $n 个块', 'Imported $n blocks'),
    );
  }

  Future<void> _saveTemplate() async {
    await _session.flush();
    final t = await _session.sync.saveAsTemplate(_session.pageId);
    _say(
      t == null
          ? tr('没能保存模板', 'Could not save template')
          : tr(
              '已另存为模板，可在「新建 → 从模板新建」使用',
              'Saved as template (available under New → From template)',
            ),
    );
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _applySlash(SlashCommand cmd) async {
    final id = _slashId;
    if (id == null) return;
    final leftover = (_session.doc.byId(id)?.text ?? '')
        .replaceFirst(RegExp(r'^/[^\n]*'), '')
        .trim();
    _session.doc.setType(id, cmd.type);
    _session.doc.setText(id, leftover);
    _slashId = null;
    if (!blockHasText(cmd.type)) {
      // Close any active multiline <textarea> input connection before mounting
      // a non-text block (such as image URL <input>) on Flutter Web.
      FocusManager.instance.primaryFocus?.unfocus();
    }
    if (cmd.type == BlockType.childPage) {
      await _session.createChildPage(
        blockId: id,
        title: leftover.isEmpty ? tr('未命名页面', 'Untitled') : leftover,
      );
    }
    if (cmd.type == BlockType.divider) {
      _jumpFocus(_session.doc.insert(afterId: id).id, 0);
    } else if (blockHasText(cmd.type)) {
      _jumpFocus(id, leftover.length);
    } else {
      _focusId = null;
      _focusOffset = 0;
    }
    _structure();
  }

  bool _isBlockComposing(String id) {
    final ctx = _nodes[id]?.context;
    if (ctx == null) return false;
    final editable = ctx.findAncestorWidgetOfExactType<EditableText>();
    final c = editable?.controller.value.composing;
    return c != null && c.isValid && !c.isCollapsed;
  }

  void _onText(String id, String text, int start, int deleted, int inserted) {
    final composing = _isBlockComposing(id);
    final atomic = text == '---' || text == '***' || text == '```';
    final completed = !composing && (atomic || text.endsWith(' '));
    final shortcut = completed
        ? _session.doc.applyMarkdownShortcut(id, text)
        : null;
    if (shortcut != null) {
      _slashId = null;
      _jumpFocus(id, shortcut.text.length);
      if (shortcut.type == BlockType.divider) {
        _jumpFocus(_session.doc.insert(afterId: id).id, 0);
      }
      _structure();
      return;
    }
    _session.doc.setText(
      id,
      text,
      replaceStart: start,
      deleted: deleted,
      inserted: inserted,
    );
    _session.markBlockDirty(id);
    _session.markPageDirty();
    if (!composing) {
      _updateSlash(id);
    }
  }

  void _split(String id, int caret) {
    final created = _session.doc.split(id, caret);
    _slashId = null;
    _jumpFocus(created.id, 0);
    _structure();
  }

  void _merge(String id) {
    final result = _session.doc.mergeWithPrevious(id);
    _slashId = null;
    if (result == null) return;
    _jumpFocus(result.$1.id, result.$2);
    _structure();
  }

  void _indent(String id, int delta) {
    _session.doc.setIndent(id, delta);
    _focusId = id;
    _structure();
  }

  (int, int)? _selectionOf(String id) {
    final ctx = _nodes[id]?.context;
    if (ctx == null) return null;
    final editable = ctx.findAncestorWidgetOfExactType<EditableText>();
    final sel = editable?.controller.selection;
    if (sel == null || !sel.isValid || sel.end <= sel.start) return null;
    return (sel.start, sel.end);
  }

  void _toggleMark(String id, String mark, {String? href, int? start, int? end}) {
    var s = start ?? 0;
    var e = end ?? 0;
    if (e <= s) {
      final sel = _selectionOf(id);
      if (sel == null) return;
      s = sel.$1;
      e = sel.$2;
    }
    _session.doc.toggleMark(id, mark, s, e, href: href);
    _session.markBlockDirty(id);
    setState(() {});
  }

  Future<void> _askLink(String id) async {
    // Capture selection BEFORE opening the modal dialog, since focus transfer
    // to the dialog TextField would otherwise collapse the block selection.
    final sel = _selectionOf(id);
    if (sel == null) {
      _say(tr('请先选中要添加链接的文字', 'Select text first to add a link'));
      return;
    }
    final href = await promptText(
      context: context,
      title: context.t('链接', 'Link'),
      label: context.t('地址', 'URL'),
      fieldKey: const Key('linkHrefField'),
      submitKey: const Key('linkHrefSubmit'),
    );
    if (href == null || href.isEmpty || !mounted) return;
    _toggleMark(id, 'link', href: href, start: sel.$1, end: sel.$2);
  }

  KeyEventResult _extraKeys(
    KeyEvent event,
    EditorBlock block,
    TextEditingController ctl,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (ctl.value.composing.isValid && !ctl.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (_slashId == block.id) {
      final hits = _slashHits;
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        if (hits.isNotEmpty) {
          setState(() => _slashIndex = (_slashIndex + 1) % hits.length);
        }
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        if (hits.isNotEmpty) {
          setState(
            () => _slashIndex = (_slashIndex - 1 + hits.length) % hits.length,
          );
        }
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.enter &&
          event is KeyDownEvent) {
        if (hits.isNotEmpty) {
          unawaited(_applySlash(hits[_slashIndex.clamp(0, hits.length - 1)]));
        }
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape &&
          event is KeyDownEvent) {
        setState(() => _slashId = null);
        return KeyEventResult.handled;
      }
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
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
    if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
        event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
      final text = ctl.text;
      final off = ctl.selection.extentOffset.clamp(0, text.length);
      final first = !text.substring(0, off).contains('\n');
      final last = !text.substring(off).contains('\n');
      if ((down && last) || (!down && first)) {
        final vis = _session.doc.visibleBlocks();
        final i = vis.indexWhere((b) => b.id == block.id);
        final step = down ? 1 : -1;
        var j = i + step;
        while (i >= 0 && j >= 0 && j < vis.length && !blockHasText(vis[j].type)) {
          j += step;
        }
        if (i >= 0 && j >= 0 && j < vis.length && blockHasText(vis[j].type)) {
          _jumpFocus(vis[j].id, down ? 0 : vis[j].text.length);
          setState(() {});
          WidgetsBinding.instance.addPostFrameCallback((_) => _applyFocus());
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _pickCalloutEmoji(String blockId, {Rect? anchor}) async {
    final picked = await _showEmojiOverlay(
      anchor: anchor,
      title: context.t('选择提示图标', 'Choose callout icon'),
    );
    if (picked == null) return;
    final block = _session.doc.byId(blockId);
    if (block == null) return;
    block.emoji = picked;
    _session.markBlockDirty(blockId);
    setState(() {});
  }

  Future<void> _blockMenu(String id, {Rect? anchor}) async {
    final colors = AppColors.ofContext(context);
    final currentBlock = _session.doc.byId(id);
    Widget menuRow({
      Key? key,
      required IconData icon,
      required String label,
      required String value,
      Color? iconColor,
      Color? textColor,
    }) {
      return InkWell(
        key: key,
        borderRadius: BorderRadius.circular(Radii.small),
        hoverColor: colors.hover,
        onTap: () => Navigator.pop(context, value),
        child: SizedBox(
          height: 34,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 20,
                  child: Center(
                    child: Icon(icon, size: 16, color: iconColor ?? colors.text2),
                  ),
                ),
                const SizedBox(width: Space.s + 2),
                Expanded(
                  child: OpticalText(
                    label,
                    style: AppText.body.buttonStyle.copyWith(
                      color: textColor ?? colors.text,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final action = await showAnchoredOverlayCard<String>(
      context: context,
      anchor: anchor,
      builder: (context) => OverlayCard(
        width: 248,
        maxWidth: 280,
        padding: const EdgeInsets.all(Space.xs + 2),
        scrollable: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: SingleChildScrollView(
            child: Column(
              key: const Key('blockMenu'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.s,
                    Space.xs,
                    Space.s,
                    Space.xs,
                  ),
                  child: Text(
                    context.t('块操作', 'Block actions'),
                    style: AppText.label.style.copyWith(
                      color: colors.text3,
                      fontSize: 11,
                    ),
                  ),
                ),
                menuRow(
                  icon: AppIcons.add,
                  label: context.t('在下方插入', 'Insert below'),
                  value: 'insert',
                ),
                menuRow(
                  icon: AppIcons.duplicate,
                  label: context.t('复制当前块', 'Duplicate block'),
                  value: 'duplicate',
                ),
                if (currentBlock?.type == BlockType.todo)
                  menuRow(
                    key: const Key('blockTrackTask'),
                    icon: AppIcons.tasks(),
                    iconColor: colors.accent,
                    label: context.t('在任务仪表盘中跟踪', 'Track in Tasks dashboard'),
                    value: 'track',
                  ),
                menuRow(
                  icon: AppIcons.trash(),
                  iconColor: colors.danger,
                  textColor: colors.danger,
                  label: context.t('删除', 'Delete'),
                  value: 'delete',
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.s,
                    vertical: Space.xs + 2,
                  ),
                  child: Divider(height: 1, color: colors.separator),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.s,
                    Space.xxs,
                    Space.s,
                    Space.xs,
                  ),
                  child: Text(
                    context.t('转换为', 'Turn into'),
                    style: AppText.label.style.copyWith(
                      color: colors.text3,
                      fontSize: 11,
                    ),
                  ),
                ),
                for (final cmd in slashCatalog)
                  menuRow(
                    icon: cmd.glyph,
                    label: context.isEn
                        ? 'Turn into ${cmd.label}'
                        : '转为${cmd.label}',
                    value: 'type:${cmd.type.name}',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == null) return;
    if (action.startsWith('type:')) {
      final name = action.substring(5);
      final type = BlockType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => BlockType.paragraph,
      );
      if (!blockHasText(type)) {
        FocusManager.instance.primaryFocus?.unfocus();
        _focusId = null;
      }
      final prevText = currentBlock?.text.trim() ?? '';
      _session.doc.setType(id, type);
      if (type == BlockType.childPage) {
        await _session.createChildPage(
          blockId: id,
          title: prevText.isEmpty ? tr('未命名页面', 'Untitled') : prevText,
        );
      }
      _structure();
      return;
    }
    if (action == 'insert') {
      final created = _session.doc.insert(afterId: id);
      _jumpFocus(created.id, 0);
      _structure();
      return;
    }
    if (action == 'duplicate') {
      final src = _session.doc.byId(id);
      if (src != null) {
        final dup = _session.doc.insert(
          afterId: id,
          parentId: src.parentBlockId,
          type: src.type,
          text: src.text,
          indent: src.indent,
        );
        dup.spans = [for (final s in src.spans) s.copy()];
        dup.language = src.language;
        dup.emoji = src.emoji;
        dup.tone = src.tone;
        dup.checked = src.checked;
        dup.collapsed = src.collapsed;
        dup.url = src.url;
        dup.extra = Map<String, dynamic>.from(src.extra);
        _jumpFocus(dup.id, dup.text.length);
        _structure();
      }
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
      final vis = _session.doc.visibleBlocks();
      _jumpFocus(vis.isEmpty ? null : vis.first.id, 0);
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
    if (_loadError != null) {
      return Material(
        color: WallpaperScope.of(context) ? colors.elevated : colors.background,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Column(
                key: const Key('pageNoteEditorError'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline_rounded, size: 32, color: colors.danger),
                  const SizedBox(height: Space.m),
                  Text(
                    context.t('无法加载此笔记', 'Could not load this note'),
                    style: AppText.title.style.copyWith(color: colors.text),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    _loadError!,
                    textAlign: TextAlign.center,
                    style: AppText.caption.style.copyWith(color: colors.text3),
                  ),
                  const SizedBox(height: Space.l),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton(
                        onPressed: widget.onClose,
                        child: Text(context.t('返回', 'Back')),
                      ),
                      const SizedBox(width: Space.s),
                      FilledButton(
                        onPressed: () => unawaited(_boot()),
                        child: Text(context.t('重试', 'Retry')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (!_ready || _sessionOrNull == null) {
      return Material(
        color: WallpaperScope.of(context) ? colors.elevated : colors.background,
        child: const SafeArea(
          child: Column(
            key: Key('pageNoteEditor'),
            children: [
              SizedBox(height: 80),
              Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
      );
    }
    final doc = _session.doc;
    final crumbs = pageAncestors(widget.item.id, widget.sync.items);
    final vis = doc.visibleBlocks();
    final soleEmpty =
        vis.length == 1 &&
        vis.first.type == BlockType.paragraph &&
        vis.first.text.isEmpty;
    final firstText = vis
        .cast<EditorBlock?>()
        .firstWhere((b) => b != null && blockHasText(b.type), orElse: () => null);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
            unawaited(flush()),
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () =>
            unawaited(flush()),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            widget.onQuickSwitch?.call(),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            widget.onQuickSwitch?.call(),
        ...offWebKeyBindings(LogicalKeyboardKey.keyF, () => _openFind()),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          key: const Key('editorPaper'),
          type: MaterialType.canvas,
          color: WallpaperScope.of(context) ? colors.elevated : colors.background,
          child: SafeArea(
            child: Column(
              key: const Key('pageNoteEditor'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              _topBar(context, colors, crumbs),
              _findBar(context, colors),
              Expanded(
                child: Stack(
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: EditorType.maxWidth,
                        ),
                        child: ReorderableListView.builder(
                          scrollController: _scroll,
                          buildDefaultDragHandles: false,
                          padding: const EdgeInsets.only(bottom: 120),
                          header: _header(context, colors),
                          footer: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _focusOrAppendTrailingParagraph,
                            child: const SizedBox(height: 140),
                          ),
                          itemCount: vis.length,
                          onReorderItem: (from, to) {
                            _session.doc.reorderVisible(from, to);
                            _structure();
                          },
                          itemBuilder: (context, i) {
                            final block = vis[i];
                            final child = block.childPageId == null
                                ? null
                                : widget.sync.items[block.childPageId!];
                            final showSlash = _slashId == block.id;
                            final hits = showSlash
                                ? _slashHits
                                : const <SlashCommand>[];
                            final imgKey = _imageCacheKey(block);
                            return BlockTile(
                              key: ValueKey(
                                '${block.id}:${block.type == BlockType.image ? 'img' : 'blk'}',
                              ),
                              block: block,
                              doc: doc,
                              depth: _depthOf(block),
                              reorderIndex: i,
                              isFocused: _focusId == block.id,
                              isSoleEmptyBlock: soleEmpty,
                              caret: _focusId == block.id ? _focusOffset : null,
                              caretToken: _focusId == block.id ? _caretToken : 0,
                              focusNode: _node(block.id),
                              showNoteBodyKey: firstText?.id == block.id,
                              childTitle:
                                  child?.displayTitle ??
                                  (block.text.isEmpty ? null : block.text),
                              below: showSlash
                                  ? Padding(
                                      padding: const EdgeInsets.only(
                                        top: Space.xs,
                                        bottom: Space.s,
                                      ),
                                      child: SlashMenu(
                                        commands: hits,
                                        selected: hits.isEmpty
                                            ? 0
                                            : _slashIndex.clamp(
                                                0,
                                                hits.length - 1,
                                              ),
                                        onSelect: (cmd) =>
                                            unawaited(_applySlash(cmd)),
                                        onHover: (idx) =>
                                            setState(() => _slashIndex = idx),
                                      ),
                                    )
                                  : null,
                              onText: (t, s, d, ins) =>
                                  _onText(block.id, t, s, d, ins),
                              onSplit: (c) => _split(block.id, c),
                              onMerge: () => _merge(block.id),
                              onIndent: (d) => _indent(block.id, d),
                              onToggleMark: (m) => _toggleMark(block.id, m),
                              onAskLink: () => unawaited(_askLink(block.id)),
                              onKeyExtra: _extraKeys,
                              onInsertBelow: () => _insertBlockBelow(block.id),
                              onLanguageChanged: (lang) {
                                block.language = lang;
                                _session.markBlockDirty(block.id);
                                setState(() {});
                              },
                              onCalloutEmojiTap: (anchor) =>
                                  unawaited(_pickCalloutEmoji(block.id, anchor: anchor)),
                              onChecked: (v) {
                                _session.doc.setChecked(block.id, v);
                                _structure();
                                unawaited(
                                  applyTodoBlockChecked(
                                    widget.sync,
                                    block.id,
                                    v,
                                  ),
                                );
                              },
                              onCollapsed: (v) {
                                _session.doc.setCollapsed(block.id, v);
                                _session.markBlockDirty(block.id);
                                setState(() {});
                              },
                              onOpenChild: child == null
                                  ? null
                                  : () => widget.onOpenPage?.call(child),
                              onUrl: (u) {
                                block.url = u;
                                _session.markBlockDirty(block.id);
                                setState(() {});
                              },
                              imageData: block.imageBlobId == null
                                  ? null
                                  : _imageCache[imgKey],
                              imageFailed: block.imageBlobId != null &&
                                  _imageFailed.contains(imgKey),
                              onPickImage: () => unawaited(_pickImage(block.id)),
                              onRetryImage: () => _retryImageBlock(block),
                              onRemoveImage: () {
                                _session.clearImageBlob(block.id);
                                _imageCache.remove(imgKey);
                                _imageFailed.remove(imgKey);
                                _session.markBlockDirty(block.id);
                                setState(() {});
                              },
                              onMenu: (anchor) => unawaited(
                                _blockMenu(block.id, anchor: anchor),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    // Floating Notion-grade formatting & status dock at bottom.
                    Positioned(
                      left: Space.m,
                      right: Space.m,
                      bottom: Space.m,
                      child: _floatingDock(context, colors),
                    ),
                  ],
                ),
              ),
            ],
            ),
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

  List<FindHit> get _hits =>
      findInBlocks(_session.doc.visibleBlocks(), _find.text);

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
    void focusAndSelect() {
      if (!mounted) return;
      final ctx = _nodes[hit.blockId]?.context;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.3,
        duration: const Duration(milliseconds: 150),
      );
      final editable = ctx.findAncestorWidgetOfExactType<EditableText>();
      final ctl = editable?.controller;
      if (ctl != null) {
        final len = ctl.text.length;
        ctl.selection = TextSelection(
          baseOffset: hit.start.clamp(0, len),
          extentOffset: hit.end.clamp(0, len),
        );
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_nodes[hit.blockId]?.context != null) {
        focusAndSelect();
        return;
      }
      // Target block is outside the viewport cache of ReorderableListView:
      // scroll proportionally to materialize it, then refine with ensureVisible.
      if (_scroll.hasClients) {
        final vis = _session.doc.visibleBlocks();
        final idx = vis.indexWhere((b) => b.id == hit.blockId);
        if (idx >= 0 && vis.isNotEmpty) {
          final frac = idx / vis.length;
          _scroll.jumpTo(
            (frac * _scroll.position.maxScrollExtent)
                .clamp(0.0, _scroll.position.maxScrollExtent),
          );
          WidgetsBinding.instance.addPostFrameCallback((_) => focusAndSelect());
        }
      }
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
      recordUndo: false,
    );
    _session.markBlockDirty(hit.blockId);
  }

  void _replaceCurrent() {
    final hits = _hits;
    if (hits.isEmpty) return;
    final cur = hits[_findIndex % hits.length];
    final vis = _session.doc.visibleBlocks();
    final curBlockOrder = vis.indexWhere((b) => b.id == cur.blockId);
    final afterOffset = cur.start + _replace.text.length;
    _session.doc.recordImportUndo();
    _replaceHit(cur);
    _session.markPageDirty();
    final after = _hits;
    if (after.isNotEmpty) {
      // Advance strictly past the replaced span so replacing "foo" with
      // "foobar" moves to the next match instead of looping on index 0 forever.
      var nextIdx = 0;
      for (var i = 0; i < after.length; i++) {
        final h = after[i];
        final order = vis.indexWhere((b) => b.id == h.blockId);
        if (order > curBlockOrder ||
            (order == curBlockOrder && h.start >= afterOffset)) {
          nextIdx = i;
          break;
        }
      }
      _findIndex = nextIdx;
      _showHit(after[_findIndex]);
    } else {
      _findIndex = 0;
    }
    setState(() {});
  }

  void _replaceAll() {
    final hits = _hits;
    if (hits.isEmpty) return;
    _session.doc.recordImportUndo();
    for (final hit in hits.reversed) {
      _replaceHit(hit);
    }
    _session.markPageDirty();
    setState(() => _findIndex = 0);
  }

  Widget _findBar(BuildContext context, AppColors colors) {
    if (!_findOpen) return const SizedBox.shrink();
    final hits = _hits;
    final label = _find.text.isEmpty
        ? ''
        : (hits.isEmpty
              ? context.t('无结果', 'No matches')
              : '${(_findIndex % hits.length) + 1}/${hits.length}');
    final m = Metrics.of(context);
    final desktop = m == Metrics.desktop;
    final btnSize = desktop ? m.control : m.hitTarget;
    Widget findBtn({
      Key? key,
      required String tooltip,
      required IconData icon,
      required VoidCallback? onPressed,
    }) => IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      style: IconButton.styleFrom(
        minimumSize: Size.square(btnSize),
        fixedSize: Size.square(btnSize),
        padding: EdgeInsets.zero,
        foregroundColor: colors.text2,
      ),
    );

    return Container(
      key: const Key('editorFindBar'),
      padding: EdgeInsets.symmetric(
        horizontal: desktop ? Space.m : Space.s,
        vertical: Space.xs,
      ),
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 36,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Matches the top bar's back-button box width so `←`, `🔍`, and `✎`
                // share one vertical icon centerline and title/input share one left axis.
                SizedBox(
                  width: btnSize,
                  child: Center(
                    child: Icon(AppIcons.search, size: 16, color: colors.text3),
                  ),
                ),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: TextField(
                    key: const Key('editorFindField'),
                    controller: _find,
                    focusNode: _findFocus,
                    style: AppText.body.style.copyWith(
                      color: colors.text,
                      fontSize: 13.5,
                    ),
                    textAlignVertical: TextAlignVertical.center,
                    decoration: InputDecoration(
                      hintText: context.t('在本页查找', 'Find in page'),
                      hintStyle: AppText.body.style.copyWith(
                        color: colors.text3,
                        fontSize: 13.5,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.fromLTRB(
                        Space.xs,
                        5,
                        Space.xs,
                        7,
                      ),
                    ),
                    onChanged: (_) => setState(() => _findIndex = 0),
                    onSubmitted: (_) => _stepFind(1),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: label.isEmpty ? 0 : Space.xs,
                  ),
                  child: Transform.translate(
                    offset: Offset(0, FontTokens.opticalCenterDy(12)),
                    child: Text(
                      label,
                      key: const Key('editorFindCount'),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      textHeightBehavior: FontTokens.buttonTextHeightBehavior,
                      style: AppText.caption.buttonStyle.copyWith(
                        color: colors.text3,
                      ),
                    ),
                  ),
                ),
                findBtn(
                  key: const Key('editorFindPrev'),
                  tooltip: context.t('上一个', 'Previous'),
                  onPressed: hits.isEmpty ? null : () => _stepFind(-1),
                  icon: AppIcons.chevronUp,
                ),
                findBtn(
                  key: const Key('editorFindNext'),
                  tooltip: context.t('下一个', 'Next'),
                  onPressed: hits.isEmpty ? null : () => _stepFind(1),
                  icon: AppIcons.chevronDown,
                ),
                findBtn(
                  tooltip: _replaceOpen
                      ? context.t('收起替换', 'Hide replace')
                      : context.t('替换', 'Replace'),
                  onPressed: () => setState(() => _replaceOpen = !_replaceOpen),
                  icon: Icons.find_replace_rounded,
                ),
                findBtn(
                  key: const Key('editorFindClose'),
                  tooltip: context.t('关闭', 'Close'),
                  onPressed: _closeFind,
                  icon: AppIcons.close,
                ),
              ],
            ),
          ),
          if (_replaceOpen)
            SizedBox(
              height: 36,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: btnSize,
                    child: Center(
                      child: Icon(AppIcons.edit, size: 16, color: colors.text3),
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: TextField(
                      key: const Key('editorReplaceField'),
                      controller: _replace,
                      style: AppText.body.style.copyWith(
                        color: colors.text,
                        fontSize: 13.5,
                      ),
                      textAlignVertical: TextAlignVertical.center,
                      decoration: InputDecoration(
                        hintText: context.t('替换为', 'Replace with'),
                        hintStyle: AppText.body.style.copyWith(
                          color: colors.text3,
                          fontSize: 13.5,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.fromLTRB(
                          Space.xs,
                          5,
                          Space.xs,
                          7,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('editorReplaceOne'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 28),
                      padding: FontTokens.buttonOpticalPadding(10),
                      textStyle: AppText.caption.buttonStyle,
                    ),
                    onPressed: hits.isEmpty ? null : _replaceCurrent,
                    child: OpticalText(context.t('替换', 'Replace')),
                  ),
                  const SizedBox(width: 2),
                  TextButton(
                    key: const Key('editorReplaceAll'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 28),
                      padding: FontTokens.buttonOpticalPadding(10),
                      textStyle: AppText.caption.buttonStyle,
                    ),
                    onPressed: hits.isEmpty ? null : _replaceAll,
                    child: OpticalText(context.t('全部替换', 'Replace all')),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _floatingDock(BuildContext context, AppColors colors) {
    final stats = textStats(_session.doc.blocks, title: _session.doc.title);
    String? focused;
    for (final e in _nodes.entries) {
      if (e.value.hasFocus) focused = e.key;
    }
    focused ??= _focusId;

    Widget fmtBtn(String tip, IconData icon, VoidCallback onTap, {Key? key}) {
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

    final isM3 = M3ConfigScope.maybeOf(context) != null;
    final isApple = AppleConfigScope.maybeOf(context) != null;
    final pillContent = Padding(
      padding: EdgeInsets.symmetric(horizontal: (isM3 || isApple) ? 8 : 6, vertical: (isM3 || isApple) ? 4 : 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          fmtBtn(
            context.t('粗体 (Ctrl+B)', 'Bold (Ctrl+B)'),
            AppIcons.formatBold,
            () {
              if (focused != null) _toggleMark(focused, 'bold');
            },
            key: const Key('fmtBold'),
          ),
          fmtBtn(
            context.t('斜体 (Ctrl+I)', 'Italic (Ctrl+I)'),
            AppIcons.formatItalic,
            () {
              if (focused != null) _toggleMark(focused, 'italic');
            },
            key: const Key('fmtItalic'),
          ),
          fmtBtn(
            context.t('删除线 (Ctrl+Shift+S)', 'Strikethrough (Ctrl+Shift+S)'),
            AppIcons.formatStrike,
            () {
              if (focused != null) _toggleMark(focused, 'strikethrough');
            },
            key: const Key('fmtStrike'),
          ),
          fmtBtn(
            context.t('行内代码 (Ctrl+E)', 'Inline code (Ctrl+E)'),
            AppIcons.code,
            () {
              if (focused != null) _toggleMark(focused, 'code');
            },
            key: const Key('fmtCode'),
          ),
          Container(
            width: 1,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: colors.separator,
          ),
          fmtBtn(
            context.t('链接 (Ctrl+Shift+K)', 'Link (Ctrl+Shift+K)'),
            AppIcons.link,
            () {
              if (focused != null) unawaited(_askLink(focused));
            },
            key: const Key('fmtLink'),
          ),
          fmtBtn(
            context.t('插入块 (/)', 'Insert block (/)'),
            AppIcons.add,
            () {
              if (focused != null) {
                _insertBlockBelow(focused);
              } else {
                _focusOrAppendTrailingParagraph();
              }
            },
          ),
        ],
      ),
    );

    // ExcludeFocus ensures clicking formatting buttons never steals focus or
    // collapses the user's active text selection in the editor block.
    final pill = ExcludeFocus(
      child: isM3
          ? M3FrostedSurface(
              borderRadius: BorderRadius.circular(M3Tokens.rPill),
              child: pillContent,
            )
          : isApple
              ? AppleFrostSurface(
                  borderRadius: BorderRadius.circular(AppleTokens.rPill),
                  tintColor: colors.elevated,
                  border: Border.all(color: colors.stroke, width: 0.75),
                  shadows: floatingShadow(colors.isDark),
                  child: pillContent,
                )
              : Material(
              color: colors.elevated,
              elevation: 0,
              borderRadius: BorderRadius.circular(Radii.medium),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.medium),
                  border: Border.all(color: cardStroke(colors.isDark)),
                  boxShadow: floatingShadow(colors.isDark),
                ),
                child: pillContent,
              ),
            ),
    );

    final statsLabel = Text(
      context.isEn
          ? '${stats.words} words · ${stats.chars} chars'
          : '${stats.words} 字词 · ${stats.chars} 字符',
      key: const Key('editorStats'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.caption.style.copyWith(
        color: colors.text3,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final narrow = MediaQuery.sizeOf(context).width < 560;
    if (narrow) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          pill,
          if (stats.chars > 0) ...[
            const SizedBox(height: 6),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.elevated.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(Radii.pill),
                border: Border.all(color: cardStroke(colors.isDark)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                child: statsLabel,
              ),
            ),
          ],
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Spacer(),
        pill,
        Expanded(
          child: stats.chars == 0
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(left: Space.s),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: statsLabel,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _topBar(BuildContext context, AppColors colors, List<Item> crumbs) {
    final String status;
    if (_session.lastError != null) {
      status = context.t('保存失败', 'Save failed');
    } else if (_session.saving) {
      status = context.t('保存中…', 'Saving…');
    } else {
      status = context.t('已保存', 'Saved');
    }
    final m = Metrics.of(context);
    final btnSide = m == Metrics.desktop ? m.control : m.hitTarget;
    final iconSize = m.icon + (m == Metrics.desktop ? 2 : 0);
    final cmdStyle = IconButton.styleFrom(
      minimumSize: Size.square(m.hitTarget),
      fixedSize: Size.square(btnSide),
      padding: EdgeInsets.zero,
      foregroundColor: colors.text2,
    );
    Widget cmd(String tip, IconData icon, VoidCallback? onTap, {Key? key}) =>
        IconButton(
          key: key,
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, size: iconSize),
          style: cmdStyle,
        );
    final isM3 = M3ConfigScope.maybeOf(context) != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        border: isM3 ? null : Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: SizedBox(
        height: m == Metrics.desktop ? 52 : m.appBar,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: m == Metrics.desktop ? Space.m : Space.s,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              cmd(
                context.t('返回', 'Back'),
                AppIcons.back,
                () => unawaited(close()),
                key: const Key('noteBack'),
              ),
              const SizedBox(width: Space.xs),
              Expanded(
                child: crumbs.length <= 1
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.xs,
                        ),
                        child: OpticalText(
                          crumbs.isEmpty ? '' : crumbs.first.displayTitle,
                          style: AppText.body.buttonStyle.copyWith(
                            color: colors.text,
                          ),
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: () {
                          // Collapse middle ancestors to `…` when nested > 3 deep so
                          // narrow desktop / mobile top bars never overflow horizontally.
                          final ancestors = crumbs.sublist(0, crumbs.length - 1);
                          final collapsed = ancestors.length > 2;
                          final shown = collapsed ? [ancestors.first, ancestors.last] : ancestors;
                          return <Widget>[
                            for (var i = 0; i < shown.length; i++) ...[
                              if (i > 0) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                                  child: OpticalText('/', style: AppText.body.buttonStyle.copyWith(color: colors.text3)),
                                ),
                                if (collapsed) ...[
                                  OpticalText('…', style: AppText.body.buttonStyle.copyWith(color: colors.text3)),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                                    child: OpticalText('/', style: AppText.body.buttonStyle.copyWith(color: colors.text3)),
                                  ),
                                ],
                              ],
                              Flexible(
                                flex: 0,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: m == Metrics.desktop ? 140 : 76,
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(m.controlRadius),
                                    onTap: () {
                                      final item = shown[i];
                                      if (item.type == 'page' || item.type == 'note') {
                                        widget.onOpenPage?.call(item);
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: Space.xs,
                                        vertical: Space.xs,
                                      ),
                                      child: OpticalText(
                                        shown[i].displayTitle,
                                        style: AppText.body.buttonStyle.copyWith(
                                          color: colors.text2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                              child: OpticalText('/', style: AppText.body.buttonStyle.copyWith(color: colors.text3)),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                                child: OpticalText(
                                  crumbs.last.displayTitle,
                                  style: AppText.body.buttonStyle.copyWith(color: colors.text),
                                ),
                              ),
                            ),
                          ];
                        }(),
                      ),
              ),
              const SizedBox(width: Space.s),
              Tooltip(
                message: _session.lastError != null
                    ? context.t('点按重试保存', 'Tap to retry saving')
                    : context.t('点按立即保存（Ctrl S）', 'Save now (Ctrl+S)'),
                child: InkWell(
                  key: const Key('noteSave'),
                  borderRadius: BorderRadius.circular(m.controlRadius),
                  onTap: () => unawaited(flush()),
                  child: SizedBox(
                    height: btnSide,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.s),
                      child: Center(
                        child: OpticalText(
                          status,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: AppText.caption.buttonStyle.copyWith(
                            color: _session.lastError != null
                                ? colors.danger
                                : colors.text3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              cmd(
                context.t('快速切换（Ctrl K）', 'Quick switch (Ctrl+K)'),
                AppIcons.search,
                widget.onQuickSwitch,
                key: const Key('noteQuickSwitch'),
              ),
              if (MediaQuery.sizeOf(context).width >= 480) ...[
                cmd(
                  context.t('撤销（Ctrl Z）', 'Undo (Ctrl+Z)'),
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
                  context.t('重做（Ctrl Shift Z）', 'Redo (Ctrl+Shift+Z)'),
                  AppIcons.redo,
                  _session.doc.canRedo
                      ? () {
                          _session.doc.redo();
                          _title.text = _session.doc.title;
                          _structure();
                        }
                      : null,
                ),
              ],
              PopupMenuButton<String>(
                key: const Key('noteMore'),
                tooltip: context.t('更多', 'More'),
                padding: EdgeInsets.zero,
                style: cmdStyle,
                icon: Icon(
                  AppIcons.more,
                  size: iconSize,
                  color: colors.text2,
                ),
                onSelected: (value) {
                  if (value == 'undo' && _session.doc.canUndo) {
                    _session.doc.undo();
                    _title.text = _session.doc.title;
                    _structure();
                  }
                  if (value == 'redo' && _session.doc.canRedo) {
                    _session.doc.redo();
                    _title.text = _session.doc.title;
                    _structure();
                  }
                  if (value == 'markdown') unawaited(_exportMarkdown());
                  if (value == 'copy') unawaited(_copyMarkdown());
                  if (value == 'find') _openFind();
                  if (value == 'import') unawaited(_importMarkdown());
                  if (value == 'template') unawaited(_saveTemplate());
                },
                itemBuilder: (context) => [
                  if (MediaQuery.sizeOf(context).width < 480) ...[
                    PopupMenuItem(
                      value: 'undo',
                      enabled: _session.doc.canUndo,
                      height: m.rowOneLine,
                      child: Text(context.t('撤销', 'Undo')),
                    ),
                    PopupMenuItem(
                      value: 'redo',
                      enabled: _session.doc.canRedo,
                      height: m.rowOneLine,
                      child: Text(context.t('重做', 'Redo')),
                    ),
                  ],
                  PopupMenuItem(
                    value: 'find',
                    height: m.rowOneLine,
                    child: Text(context.t('在本页查找', 'Find in page')),
                  ),
                  PopupMenuItem(
                    value: 'markdown',
                    height: m.rowOneLine,
                    child: Text(context.t('导出为 Markdown', 'Export Markdown')),
                  ),
                  PopupMenuItem(
                    value: 'copy',
                    height: m.rowOneLine,
                    child: Text(context.t('复制为 Markdown', 'Copy as Markdown')),
                  ),
                  PopupMenuItem(
                    value: 'import',
                    height: m.rowOneLine,
                    child: Text(context.t('导入 Markdown…', 'Import Markdown…')),
                  ),
                  if (_session.sync.items[_session.pageId]
                      case final p? when !isTemplate(p))
                    PopupMenuItem(
                      value: 'template',
                      height: m.rowOneLine,
                      child: Text(context.t('另存为模板', 'Save as template')),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AppColors colors) {
    final doc = _session.doc;
    final m = Metrics.of(context);
    final desktop = m == Metrics.desktop;
    final sidePad = desktop ? EditorType.gutterWidth : EditorType.mobileGutterWidth;
    Widget quiet(
      String label,
      IconData icon,
      void Function(BuildContext btnCtx) onTap, {
      Key? key,
    }) => Builder(
      builder: (btnCtx) => InkWell(
        key: key,
        onTap: () => onTap(btnCtx),
        borderRadius: BorderRadius.circular(Radii.small),
        hoverColor: colors.hover,
        child: SizedBox(
          height: desktop ? 26 : 34,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(icon, size: 14, color: colors.text3),
                const SizedBox(width: 5),
                OpticalText(
                  label,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: AppText.caption.buttonStyle.copyWith(
                    color: colors.text3,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final showMetaControls =
        !desktop || _headerHovered || doc.coverColor != null;

    return MouseRegion(
      onEnter: (_) => setState(() => _headerHovered = true),
      onExit: (_) => setState(() => _headerHovered = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (doc.coverColor != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                sidePad,
                Space.l,
                sidePad,
                Space.s,
              ),
              child: _cover(colors, doc.coverColor!),
            ),
          Padding(
            padding: EdgeInsets.only(
              left: sidePad,
              right: sidePad,
              top: doc.coverColor == null ? Space.xxl + 4 : Space.s,
              bottom: Space.m,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!AppIcons.isDefaultPageIcon(doc.icon))
                  Builder(
                    builder: (iconCtx) => InkWell(
                      key: const Key('pageIcon'),
                      onTap: () => unawaited(_pickEmoji(anchor: globalRectOf(iconCtx))),
                      borderRadius: BorderRadius.circular(Radii.small),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: Space.s),
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Icon(
                              AppIcons.resolvePageIcon(doc.icon) ?? AppIcons.page,
                              size: 28,
                              color: colors.text2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                AnimatedOpacity(
                  opacity: showMetaControls ? 1.0 : 0.0,
                  duration: Motion.hover,
                  child: Transform.translate(
                    // Shift left by the exact 6px horizontal padding of quiet()
                    // so the leading icon aligns dead-flush with Cover & Title.
                    offset: const Offset(-6, 0),
                    child: Wrap(
                      spacing: 2,
                      runSpacing: 2,
                      children: [
                        if (AppIcons.isDefaultPageIcon(doc.icon))
                          quiet(
                            context.t('添加图标', 'Add icon'),
                            AppIcons.page,
                            (c) => unawaited(_pickEmoji(anchor: globalRectOf(c))),
                            key: const Key('pageIcon'),
                          )
                        else
                          quiet(
                            context.t('移除图标', 'Remove icon'),
                            AppIcons.close,
                            (_) {
                              doc.icon = null;
                              _session.markPageDirty();
                              setState(() {});
                            },
                          ),
                        quiet(
                          doc.coverColor == null
                              ? context.t('添加封面', 'Add cover')
                              : context.t('更换封面', 'Change cover'),
                          AppIcons.image,
                          (c) => unawaited(_pickCover(anchor: globalRectOf(c))),
                          key: const Key('pageCoverBtn'),
                        ),
                        if (doc.coverColor != null)
                          quiet(
                            context.t('移除封面', 'Remove cover'),
                            AppIcons.close,
                            (_) {
                              doc.coverColor = null;
                              _session.markPageDirty();
                              setState(() {});
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                TextField(
                  key: const Key('noteTitle'),
                  controller: _title,
                  focusNode: _titleFocus,
                  maxLines: null,
                  minLines: 1,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.next,
                  style: EditorType.pageTitle.style.copyWith(color: colors.text),
                  onSubmitted: (_) {
                    final vis = _session.doc.visibleBlocks();
                    if (vis.isNotEmpty) {
                      _focusId = vis.first.id;
                      _focusOffset = 0;
                      _applyFocus();
                    }
                  },
                  decoration: InputDecoration(
                    hintText: context.t('无标题', 'Untitled'),
                    hintStyle: EditorType.pageTitle.style.copyWith(
                      color: colors.text3.withValues(alpha: 0.65),
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 2),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cover(AppColors colors, String hex) {
    final value = int.tryParse(hex, radix: 16);
    final color = value == null ? colors.fill : Color(0xFF000000 | value);
    return Container(
      key: const Key('pageCover'),
      height: 128,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
    );
  }

  Future<String?> _showEmojiOverlay({Rect? anchor, String? title}) {
    return showAnchoredOverlayCard<String>(
      context: context,
      anchor: anchor,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          maxWidth: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title ?? context.t('选择页面图标', 'Choose page icon'),
                style: AppText.bodyStrong.style.copyWith(color: colors.text),
              ),
              const SizedBox(height: Space.m),
              Wrap(
                key: const Key('emojiPicker'),
                spacing: Space.xs,
                runSpacing: Space.xs,
                children: [
                  for (final iconKey in AppIcons.pageIconChoices)
                    InkWell(
                      key: Key('pageIconChoice-$iconKey'),
                      borderRadius: BorderRadius.circular(Radii.small),
                      onTap: () => Navigator.pop(context, iconKey),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: Icon(
                            AppIcons.resolvePageIcon(iconKey) ?? AppIcons.page,
                            size: 20,
                            color: colors.text2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickEmoji({Rect? anchor}) async {
    final picked = await _showEmojiOverlay(anchor: anchor);
    if (picked == null) return;
    _session.doc.icon = picked;
    _session.markPageDirty();
    setState(() {});
  }

  Future<void> _pickCover({Rect? anchor}) async {
    final picked = await showAnchoredOverlayCard<String>(
      context: context,
      anchor: anchor,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Wrap(
            key: const Key('coverPicker'),
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              for (final hex in _coverPalette)
                InkWell(
                  borderRadius: BorderRadius.circular(Radii.extraSmall),
                  onTap: () => Navigator.pop(context, hex),
                  child: Container(
                    width: 44,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Color(0xFF000000 | int.parse(hex, radix: 16)),
                      borderRadius: BorderRadius.circular(Radii.extraSmall),
                      border: Border.all(color: colors.separator),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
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
