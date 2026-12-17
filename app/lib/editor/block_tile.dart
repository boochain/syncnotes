import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'attributed.dart';
import 'block.dart';
import 'document.dart';

typedef BlockKeyHandler =
    KeyEventResult Function(
      KeyEvent event,
      EditorBlock block,
      TextEditingController ctl,
    );

const _codeLanguages = <String>[
  'plain',
  'dart',
  'rust',
  'python',
  'javascript',
  'typescript',
  'json',
  'bash',
  'sql',
  'markdown',
  'yaml',
  'html',
  'css',
  'go',
  'c++',
];

class BlockTile extends StatefulWidget {
  const BlockTile({
    super.key,
    required this.block,
    required this.doc,
    required this.depth,
    required this.focusNode,
    required this.onText,
    required this.onSplit,
    required this.onMerge,
    required this.onIndent,
    required this.onToggleMark,
    required this.onAskLink,
    required this.onKeyExtra,
    required this.showNoteBodyKey,
    this.isFocused = false,
    this.isSoleEmptyBlock = false,
    this.childTitle,
    this.onChecked,
    this.onCollapsed,
    this.onOpenChild,
    this.onUrl,
    this.onLanguageChanged,
    this.onCalloutEmojiTap,
    this.onInsertBelow,
    this.imageData,
    this.onPickImage,
    this.onRemoveImage,
    this.onMenu,
    this.readOnly = false,
    required this.reorderIndex,
    this.below,
    this.caret,
  });

  final EditorBlock block;
  final EditorDocument doc;
  final int depth;
  final FocusNode focusNode;
  final void Function(String text, int replaceStart, int deleted, int inserted)
  onText;
  final void Function(int caret) onSplit;
  final VoidCallback onMerge;
  final void Function(int delta) onIndent;
  final void Function(String mark) onToggleMark;
  final VoidCallback onAskLink;
  final BlockKeyHandler onKeyExtra;
  final bool showNoteBodyKey;
  final bool isFocused;
  final bool isSoleEmptyBlock;
  final String? childTitle;
  final ValueChanged<bool>? onChecked;
  final ValueChanged<bool>? onCollapsed;
  final VoidCallback? onOpenChild;
  final ValueChanged<String>? onUrl;
  final ValueChanged<String>? onLanguageChanged;
  final VoidCallback? onCalloutEmojiTap;
  final VoidCallback? onInsertBelow;

  /// Bytes of the image block's attachment (null while loading).
  final Uint8List? imageData;
  final VoidCallback? onPickImage;
  final VoidCallback? onRemoveImage;
  final VoidCallback? onMenu;
  final bool readOnly;
  final int reorderIndex;
  final Widget? below;
  final int? caret;

  @override
  State<BlockTile> createState() => _BlockTileState();
}

class _BlockTileState extends State<BlockTile> {
  late final AttributedController _ctl;
  late final TextEditingController _url;
  bool _hovered = false;
  bool _hasFocus = false;
  bool _copied = false;
  Timer? _copyTimer;

  EditorBlock get block => widget.block;

  @override
  void initState() {
    super.initState();
    _ctl = AttributedController(text: block.text);
    _url = TextEditingController(text: block.url);
    _hasFocus = widget.focusNode.hasFocus;
    _attachFocus(widget.focusNode);
  }

  @override
  void didUpdateWidget(BlockTile old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      _detachFocus(old.focusNode);
      _hasFocus = widget.focusNode.hasFocus;
      _attachFocus(widget.focusNode);
    }
    if (_url.text != block.url && !_url.selection.isValid) {
      _url.text = block.url;
    }
    if (widget.caret != null && widget.caret != old.caret) {
      final off = widget.caret!.clamp(0, _ctl.text.length);
      _ctl.selection = TextSelection.collapsed(offset: off);
    }
  }

  void _onFocusChange() {
    final now = widget.focusNode.hasFocus;
    if (now != _hasFocus && mounted) {
      setState(() => _hasFocus = now);
    }
  }

  void _attachFocus(FocusNode node) {
    node.onKeyEvent = (n, event) => _onKey(event);
    node.addListener(_onFocusChange);
  }

  void _detachFocus(FocusNode node) {
    node.onKeyEvent = null;
    node.removeListener(_onFocusChange);
  }

  @override
  void dispose() {
    _copyTimer?.cancel();
    _detachFocus(widget.focusNode);
    _ctl.dispose();
    _url.dispose();
    super.dispose();
  }

  TextStyle _base(AppColors colors) {
    final type = switch (block.type) {
      BlockType.heading1 => EditorType.h1,
      BlockType.heading2 => EditorType.h2,
      BlockType.heading3 => EditorType.h3,
      BlockType.code => EditorType.code,
      _ => EditorType.body,
    };
    var style = type.style.copyWith(color: colors.text);
    if (block.type == BlockType.code) {
      style = style.copyWith(
        fontFamily: FontTokens.mono,
        fontFamilyFallback: FontTokens.monoFallback,
      );
    }
    if (block.type == BlockType.todo && block.checked) {
      style = style.copyWith(
        color: colors.text3,
        decoration: TextDecoration.lineThrough,
        decorationColor: colors.text3,
      );
    }
    return style;
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final extra = widget.onKeyExtra(event, block, _ctl);
    if (extra != KeyEventResult.ignored) return extra;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    if (isMeta && event.logicalKey == LogicalKeyboardKey.keyB) {
      widget.onToggleMark('bold');
      return KeyEventResult.handled;
    }
    if (isMeta && event.logicalKey == LogicalKeyboardKey.keyI) {
      widget.onToggleMark('italic');
      return KeyEventResult.handled;
    }
    if (isMeta && event.logicalKey == LogicalKeyboardKey.keyE) {
      widget.onToggleMark('code');
      return KeyEventResult.handled;
    }
    if (isMeta && isShift && event.logicalKey == LogicalKeyboardKey.keyS) {
      widget.onToggleMark('strikethrough');
      return KeyEventResult.handled;
    }
    if (isMeta && isShift && event.logicalKey == LogicalKeyboardKey.keyK) {
      widget.onAskLink();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      widget.onIndent(isShift ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter && !isShift) {
      if (block.type == BlockType.code) return KeyEventResult.ignored;
      final caret = _ctl.selection.extentOffset.clamp(0, _ctl.text.length);
      widget.onSplit(caret);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      final sel = _ctl.selection;
      if (sel.isCollapsed && sel.extentOffset == 0) {
        widget.onMerge();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _onChanged(String text) {
    final prev = block.text;
    var start = 0;
    var endOld = prev.length;
    var endNew = text.length;
    while (start < prev.length &&
        start < text.length &&
        prev[start] == text[start]) {
      start++;
    }
    while (endOld > start &&
        endNew > start &&
        prev[endOld - 1] == text[endNew - 1]) {
      endOld--;
      endNew--;
    }
    widget.onText(text, start, endOld - start, endNew - start);
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: block.text));
    _copyTimer?.cancel();
    if (mounted) setState(() => _copied = true);
    _copyTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final desktop = m == Metrics.desktop;
    _ctl.bind(block, baseStyle: _base(colors), colors: colors);
    final indentPx = (desktop ? 24.0 : 20.0) * (widget.depth + block.indent);
    final showControls = widget.readOnly
        ? false
        : (desktop ? _hovered : (_hasFocus || widget.isFocused));

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        key: Key('block-${block.id}'),
        padding: EdgeInsets.only(
          left: indentPx + (desktop ? 0 : Space.xs),
          right: desktop ? Space.l : Space.m,
          top: _topGap(),
          bottom: _bottomGap(),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Notion-style hover-only left margin gutter (`[+][⋮⋮]`), keeping
            // every block's left edge aligned on one strict vertical axis.
            SizedBox(
              width: desktop ? EditorType.gutterWidth : 30,
              child: Padding(
                padding: EdgeInsets.only(top: _handleTopOffset()),
                child: AnimatedOpacity(
                  opacity: showControls ? 1.0 : 0.0,
                  duration: Motion.hover,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (desktop && widget.onInsertBelow != null)
                        _GutterIconButton(
                          tooltip: context.t('点击在下方插入块', 'Click to add below'),
                          icon: Icons.add_rounded,
                          onTap: widget.onInsertBelow,
                        ),
                      _Handle(
                        blockId: block.id,
                        index: widget.reorderIndex,
                        onMenu: widget.onMenu,
                      ),
                      SizedBox(width: desktop ? 4 : 2),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _alignedContent(context, colors),
                  if (widget.below != null) widget.below!,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _handleTopOffset() => switch (block.type) {
    BlockType.heading1 => 5,
    BlockType.heading2 => 3,
    BlockType.heading3 => 2,
    BlockType.callout || BlockType.code => 8,
    _ => 2,
  };

  double _topGap() => switch (block.type) {
    BlockType.heading1 => Space.l + 2,
    BlockType.heading2 => Space.m + 2,
    BlockType.heading3 => Space.s + 2,
    BlockType.callout || BlockType.code => Space.xs + 2,
    BlockType.divider => Space.s,
    _ => 2,
  };

  double _bottomGap() => switch (block.type) {
    BlockType.heading1 => Space.xs + 2,
    BlockType.heading2 => Space.xs,
    BlockType.callout || BlockType.code => Space.xs + 2,
    BlockType.divider => Space.s,
    _ => 2,
  };

  /// Renders the block content starting directly on the unified left text axis.
  Widget _alignedContent(BuildContext context, AppColors colors) {
    switch (block.type) {
      case BlockType.bulletedList:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _listMarker(colors, '•'),
            Expanded(
              child: _field(
                colors,
                hint: context.t('列表项', 'List'),
              ),
            ),
          ],
        );
      case BlockType.numberedList:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _listMarker(colors, '${widget.doc.numberFor(block)}.'),
            Expanded(
              child: _field(
                colors,
                hint: context.t('列表项', 'List'),
              ),
            ),
          ],
        );
      case BlockType.todo:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5, right: Space.s),
              child: SizedBox(
                width: 18,
                height: 18,
                child: Checkbox(
                  key: Key('blockTodo-${block.id}'),
                  value: block.checked,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: widget.onChecked == null
                      ? null
                      : (v) => widget.onChecked!(v == true),
                ),
              ),
            ),
            Expanded(
              child: _field(
                colors,
                hint: context.t('待办事项', 'To-do'),
              ),
            ),
          ],
        );
      case BlockType.toggle:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 4),
              child: SizedBox(
                width: 24,
                height: 24,
                child: IconButton(
                  key: Key('blockToggle-${block.id}'),
                  tooltip: block.collapsed
                      ? context.t('展开', 'Expand')
                      : context.t('折叠', 'Collapse'),
                  padding: EdgeInsets.zero,
                  iconSize: 17,
                  onPressed: widget.onCollapsed == null
                      ? null
                      : () => widget.onCollapsed!(!block.collapsed),
                  icon: Icon(
                    block.collapsed
                        ? Icons.arrow_right_rounded
                        : Icons.arrow_drop_down_rounded,
                    color: colors.text2,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _field(
                colors,
                hint: context.t('折叠列表', 'Toggle'),
              ),
            ),
          ],
        );
      case BlockType.quote:
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 3,
                margin: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(
                  color: colors.isDark
                      ? colors.text2.withValues(alpha: 0.7)
                      : colors.text.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: Space.m + 2),
              Expanded(
                child: _field(
                  colors,
                  hint: context.t('输入引文…', 'Empty quote'),
                ),
              ),
            ],
          ),
        );
      case BlockType.divider:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s + 2),
          child: Divider(height: 1, thickness: 1, color: colors.separator),
        );
      case BlockType.image:
        return _image(context, colors);
      case BlockType.childPage:
        return _childPage(context, colors);
      case BlockType.code:
        return _code(context, colors);
      case BlockType.callout:
        return _callout(context, colors);
      case BlockType.heading1:
        return _field(colors, hint: context.t('标题 1', 'Heading 1'));
      case BlockType.heading2:
        return _field(colors, hint: context.t('标题 2', 'Heading 2'));
      case BlockType.heading3:
        return _field(colors, hint: context.t('标题 3', 'Heading 3'));
      default:
        final showPlaceholder =
            _hasFocus || widget.isFocused || widget.isSoleEmptyBlock;
        return _field(
          colors,
          hint: showPlaceholder
              ? context.t("输入 '/' 唤出块命令…", "Type '/' for commands…")
              : '',
        );
    }
  }

  Widget _listMarker(AppColors colors, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 3, right: 6),
      child: SizedBox(
        width: 20,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: EditorType.body.style.copyWith(
            color: colors.text2,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _field(AppColors colors, {required String hint}) {
    final style = _base(colors);
    return TextField(
      key: widget.showNoteBodyKey
          ? const Key('noteBody')
          : Key('blockText-${block.id}'),
      controller: _ctl,
      focusNode: widget.focusNode,
      readOnly: widget.readOnly,
      style: style,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textInputAction: block.type == BlockType.code
          ? TextInputAction.newline
          : TextInputAction.none,
      cursorColor: colors.accent,
      decoration: InputDecoration(
        hintText: hint.isEmpty ? null : hint,
        hintStyle: style.copyWith(
          color: colors.text3.withValues(alpha: 0.75),
          fontWeight: style.fontWeight,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 3),
      ),
      onChanged: _onChanged,
    );
  }

  Widget _code(BuildContext context, AppColors colors) {
    final lang = block.language.trim().isEmpty ? 'plain' : block.language.trim();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.isDark ? const Color(0xFF1A1C22) : const Color(0xFFF7F7F9),
        borderRadius: BorderRadius.circular(Radii.medium),
        border: Border.all(color: cardStroke(colors.isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, 6, Space.s, 4),
            child: Row(
              children: [
                if (widget.onLanguageChanged != null && !widget.readOnly)
                  PopupMenuButton<String>(
                    tooltip: context.t('切换代码语言', 'Select language'),
                    onSelected: widget.onLanguageChanged,
                    itemBuilder: (context) => [
                      for (final l in _codeLanguages)
                        PopupMenuItem<String>(
                          value: l,
                          height: 32,
                          child: Text(
                            l,
                            style: AppText.caption.style.copyWith(
                              fontFamily: FontTokens.mono,
                              color: l == lang ? colors.accent : colors.text,
                              fontWeight: l == lang
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            lang,
                            style: AppText.caption.style.copyWith(
                              color: colors.text2,
                              fontFamily: FontTokens.mono,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 14,
                            color: colors.text3,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Text(
                    lang,
                    style: AppText.caption.style.copyWith(
                      color: colors.text3,
                      fontFamily: FontTokens.mono,
                    ),
                  ),
                const Spacer(),
                InkWell(
                  key: Key('codeCopy-${block.id}'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: _copyCode,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied
                              ? Icons.check_rounded
                              : Icons.content_copy_rounded,
                          size: 13,
                          color: _copied ? colors.success : colors.text3,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied
                              ? context.t('已复制', 'Copied')
                              : context.t('复制', 'Copy'),
                          style: AppText.caption.style.copyWith(
                            color: _copied ? colors.success : colors.text2,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.separator),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
            child: _field(
              colors,
              hint: context.t('输入代码…', 'Write code…'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _callout(BuildContext context, AppColors colors) {
    final tone = switch (block.tone) {
      'warning' => colors.warning,
      'danger' => colors.danger,
      'success' => colors.success,
      _ => colors.accent,
    };
    final bg = tone.withValues(alpha: colors.isDark ? 0.11 : 0.07);
    final border = tone.withValues(alpha: colors.isDark ? 0.28 : 0.18);
    final emojiText = block.emoji.trim().isEmpty ? '💡' : block.emoji.trim();
    final vectorIcon = switch (emojiText) {
      '💡' => Icons.lightbulb_outline_rounded,
      'ℹ️' || 'ℹ' => Icons.info_outline_rounded,
      '⚠️' || '⚠' => Icons.warning_amber_rounded,
      '✅' => Icons.check_circle_outline_rounded,
      '🔥' => Icons.local_fire_department_outlined,
      '📌' => Icons.push_pin_outlined,
      '🎯' => Icons.track_changes_rounded,
      '⭐' => Icons.star_border_rounded,
      '📝' || '📄' => Icons.sticky_note_2_outlined,
      _ => null,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Radii.medium),
        border: Border.all(color: border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.m, 10, Space.m, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              key: Key('calloutIcon-${block.id}'),
              onTap: widget.readOnly ? null : widget.onCalloutEmojiTap,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.only(top: 3, right: 10),
                child: vectorIcon != null
                    ? Icon(vectorIcon, size: 19, color: tone)
                    : Text(
                        emojiText,
                        style: AppText.body.style.copyWith(
                          fontSize: 17,
                          height: 1.25,
                          color: tone,
                        ),
                      ),
              ),
            ),
            Expanded(
              child: _field(
                colors,
                hint: context.t('输入重点提示…', 'Callout text…'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _image(BuildContext context, AppColors colors) {
    final blobId = block.imageBlobId;
    final data = widget.imageData;
    final canPick = widget.onPickImage != null && !widget.readOnly;
    final caption = AppText.caption.style.copyWith(color: colors.text2);
    if (blobId != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.medium),
            child: data == null || data.isEmpty
                ? Container(
                    key: Key('imageBlobPending-${block.id}'),
                    height: 96,
                    alignment: Alignment.center,
                    color: colors.fill,
                    child: Text(
                      data == null
                          ? context.t('正在载入图片…', 'Loading image…')
                          : context.t('图片暂时无法载入', 'Image unavailable'),
                      style: AppText.caption.style.copyWith(color: colors.text3),
                    ),
                  )
                : Image.memory(
                    data,
                    key: Key('imageBlob-${block.id}'),
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stack) => Container(
                      height: 80,
                      alignment: Alignment.center,
                      color: colors.fill,
                      child: Text(
                        context.t('这不是可显示的图片格式', 'Unsupported image format'),
                        style: AppText.caption.style.copyWith(color: colors.text3),
                      ),
                    ),
                  ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  (block.extra['filename'] ??
                          context.t('已存为附件', 'Saved attachment'))
                      .toString(),
                  style: caption,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (canPick)
                TextButton(
                  key: Key('imageReplace-${block.id}'),
                  onPressed: widget.onPickImage,
                  child: Text(context.t('更换图片', 'Replace')),
                ),
              if (widget.onRemoveImage != null && !widget.readOnly)
                TextButton(
                  key: Key('imageRemove-${block.id}'),
                  onPressed: widget.onRemoveImage,
                  child: Text(context.t('移除图片', 'Remove')),
                ),
            ],
          ),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(Radii.medium),
        border: Border.all(color: cardStroke(colors.isDark)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (block.url.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.small),
                  child: Image.network(
                    block.url,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => Container(
                      height: 80,
                      alignment: Alignment.center,
                      color: colors.canvas,
                      child: Text(
                        context.t('无法加载图片，请检查链接', 'Could not load image URL'),
                        style: AppText.caption.style.copyWith(color: colors.text3),
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                if (canPick)
                  OutlinedButton.icon(
                    key: Key('imagePick-${block.id}'),
                    onPressed: widget.onPickImage,
                    icon: const Icon(Icons.image_outlined, size: 17),
                    label: Text(context.t('选择图片', 'Upload image')),
                  ),
                if (canPick) const SizedBox(width: Space.s),
                Expanded(
                  child: TextField(
                    key: Key('imageUrl-${block.id}'),
                    controller: _url,
                    style: caption,
                    decoration: InputDecoration(
                      hintText: canPick
                          ? context.t(
                              '或粘贴图片链接（https://…）',
                              'Or paste image URL (https://…)',
                            )
                          : context.t('图片链接（https://…）', 'Image URL (https://…)'),
                      hintStyle: AppText.caption.style.copyWith(color: colors.text3),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                    ),
                    onChanged: widget.onUrl,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _childPage(BuildContext context, AppColors colors) {
    final title = widget.childTitle ?? context.t('未命名页面', 'Untitled page');
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.small),
      child: InkWell(
        key: Key('childPage-${block.id}'),
        borderRadius: BorderRadius.circular(Radii.small),
        hoverColor: colors.hover,
        onTap: widget.onOpenChild,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.small),
            border: Border.all(color: cardStroke(colors.isDark)),
          ),
          child: SizedBox(
            height: 38,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.m),
              child: Row(
                children: [
                  Icon(Icons.article_outlined, size: 17, color: colors.text2),
                  const SizedBox(width: Space.s),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.style.copyWith(
                        color: colors.text,
                        decoration: TextDecoration.underline,
                        decorationColor: colors.separator,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 17, color: colors.text3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GutterIconButton extends StatelessWidget {
  const _GutterIconButton({
    required this.tooltip,
    required this.icon,
    this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        hoverColor: colors.hover,
        child: SizedBox(
          width: 22,
          height: 24,
          child: Icon(icon, size: 15, color: colors.text3),
        ),
      ),
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle({required this.blockId, required this.index, this.onMenu});
  final String blockId;
  final int index;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return ReorderableDragStartListener(
      index: index,
      child: GestureDetector(
        onLongPress: onMenu,
        child: Tooltip(
          message: context.t('拖动排序，点击打开块菜单', 'Drag to move · Click for menu'),
          child: InkWell(
            key: Key('blockHandle-$blockId'),
            onTap: onMenu,
            borderRadius: BorderRadius.circular(5),
            hoverColor: colors.hover,
            child: SizedBox(
              width: 22,
              height: 24,
              child: Icon(
                Icons.drag_indicator_rounded,
                size: 15,
                color: colors.text3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
