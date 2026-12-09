
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'attributed.dart';
import 'block.dart';
import 'document.dart';

typedef BlockKeyHandler = KeyEventResult Function(KeyEvent event, EditorBlock block, TextEditingController ctl);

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
    this.childTitle,
    this.onChecked,
    this.onCollapsed,
    this.onOpenChild,
    this.onUrl,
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
  final void Function(String text, int replaceStart, int deleted, int inserted) onText;
  final void Function(int caret) onSplit;
  final VoidCallback onMerge;
  final void Function(int delta) onIndent;
  final void Function(String mark) onToggleMark;
  final VoidCallback onAskLink;
  final BlockKeyHandler onKeyExtra;
  final bool showNoteBodyKey;
  final String? childTitle;
  final ValueChanged<bool>? onChecked;
  final ValueChanged<bool>? onCollapsed;
  final VoidCallback? onOpenChild;
  final ValueChanged<String>? onUrl;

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

  EditorBlock get block => widget.block;

  @override
  void initState() {
    super.initState();
    _ctl = AttributedController(text: block.text);
    _url = TextEditingController(text: block.url);
    _attachKeys(widget.focusNode);
  }

  @override
  void didUpdateWidget(BlockTile old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.onKeyEvent = null;
      _attachKeys(widget.focusNode);
    }
    if (_url.text != block.url && !_url.selection.isValid) {
      _url.text = block.url;
    }
    if (widget.caret != null && widget.caret != old.caret) {
      final off = widget.caret!.clamp(0, _ctl.text.length);
      _ctl.selection = TextSelection.collapsed(offset: off);
    }
  }

  void _attachKeys(FocusNode node) {
    node.onKeyEvent = (n, event) => _onKey(event);
  }

  @override
  void dispose() {
    widget.focusNode.onKeyEvent = null;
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
      );
    }
    return style;
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final extra = widget.onKeyExtra(event, block, _ctl);
    if (extra != KeyEventResult.ignored) return extra;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isMeta = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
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
    while (start < prev.length && start < text.length && prev[start] == text[start]) {
      start++;
    }
    while (endOld > start && endNew > start && prev[endOld - 1] == text[endNew - 1]) {
      endOld--;
      endNew--;
    }
    widget.onText(text, start, endOld - start, endNew - start);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    _ctl.bind(block, baseStyle: _base(colors), colors: colors);
    final leftPad = Space.xxl * (widget.depth + block.indent);
    return Padding(
      key: Key('block-${block.id}'),
      padding: EdgeInsets.only(left: leftPad, top: _topGap(), bottom: _bottomGap()),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Handle(blockId: block.id, index: widget.reorderIndex, onMenu: widget.onMenu),
          _gutter(colors),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _body(colors),
                if (widget.below != null) widget.below!,
              ],
            ),
          ),
        ],
      ),
    );
  }

  double _topGap() => switch (block.type) {
        BlockType.heading1 => Space.l,
        BlockType.heading2 => Space.m,
        BlockType.heading3 => Space.s,
        BlockType.divider => Space.s,
        _ => 2,
      };

  double _bottomGap() => switch (block.type) {
        BlockType.heading1 => Space.s,
        BlockType.divider => Space.s,
        _ => 2,
      };

  Widget _gutter(AppColors colors) {
    final type = block.type;
    if (type == BlockType.bulletedList) {
      return _prefix(colors, '•');
    }
    if (type == BlockType.numberedList) {
      return _prefix(colors, '${widget.doc.numberFor(block)}.');
    }
    if (type == BlockType.todo) {
      return Padding(
        padding: const EdgeInsets.only(top: 2, right: Space.s),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Checkbox(
            key: Key('blockTodo-${block.id}'),
            value: block.checked,
            visualDensity: VisualDensity.compact,
            onChanged: widget.onChecked == null ? null : (v) => widget.onChecked!(v == true),
          ),
        ),
      );
    }
    if (type == BlockType.toggle) {
      return IconButton(
        key: Key('blockToggle-${block.id}'),
        tooltip: block.collapsed ? '展开' : '折叠',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        iconSize: 16,
        onPressed: widget.onCollapsed == null ? null : () => widget.onCollapsed!(!block.collapsed),
        icon: Icon(block.collapsed ? Icons.chevron_right : Icons.expand_more, color: colors.text2),
      );
    }
    if (type == BlockType.quote) {
      return Container(
        width: 3,
        height: 24,
        margin: const EdgeInsets.only(top: 4, right: Space.s),
        color: colors.text3,
      );
    }
    if (type == BlockType.callout) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, right: Space.s),
        child: Text(block.emoji, style: const TextStyle(fontSize: 18)),
      );
    }
    return const SizedBox(width: 4);
  }

  Widget _prefix(AppColors colors, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, right: Space.s),
      child: SizedBox(
        width: 28,
        child: Text(label, style: EditorType.body.style.copyWith(color: colors.text2)),
      ),
    );
  }

  Widget _body(AppColors colors) {
    switch (block.type) {
      case BlockType.divider:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s),
          child: Divider(height: 1, color: colors.separator),
        );
      case BlockType.image:
        return _image(colors);
      case BlockType.childPage:
        return _childPage(colors);
      case BlockType.code:
        return _code(colors);
      case BlockType.callout:
        return _callout(colors);
      case BlockType.quote:
        return _field(colors, hint: '引用');
      case BlockType.heading1:
        return _field(colors, hint: '标题 1');
      case BlockType.heading2:
        return _field(colors, hint: '标题 2');
      case BlockType.heading3:
        return _field(colors, hint: '标题 3');
      case BlockType.todo:
        return _field(colors, hint: '待办');
      case BlockType.toggle:
        return _field(colors, hint: '折叠块');
      default:
        return _field(colors, hint: '输入 / 插入块，或直接写正文');
    }
  }

  Widget _field(AppColors colors, {required String hint}) {
    final style = _base(colors);
    return TextField(
        key: widget.showNoteBodyKey ? const Key('noteBody') : Key('blockText-${block.id}'),
        controller: _ctl,
        focusNode: widget.focusNode,
        readOnly: widget.readOnly,
        style: style,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        textInputAction: block.type == BlockType.code ? TextInputAction.newline : TextInputAction.none,
        cursorColor: colors.accent,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: style.copyWith(color: colors.text3, fontWeight: FontWeight.w400),
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
        ),
        onChanged: _onChanged,
    );
  }

  Widget _code(AppColors colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(Radii.small),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                block.language,
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
            ),
            _field(colors, hint: '代码'),
          ],
        ),
      ),
    );
  }

  Widget _callout(AppColors colors) {
    final tone = switch (block.tone) {
      'warning' => colors.warning,
      'danger' => colors.danger,
      'success' => colors.success,
      _ => colors.accent,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(Radii.small),
        border: Border(left: BorderSide(color: tone, width: 3)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
        child: _field(colors, hint: '提示'),
      ),
    );
  }

  Widget _image(AppColors colors) {
    final blobId = block.imageBlobId;
    final data = widget.imageData;
    final canPick = widget.onPickImage != null && !widget.readOnly;
    final caption = AppText.caption.style.copyWith(color: colors.text2);
    if (blobId != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.small),
            child: data == null || data.isEmpty
                ? Container(
                    key: Key('imageBlobPending-${block.id}'),
                    height: 96,
                    alignment: Alignment.center,
                    color: colors.fill,
                    child: Text(
                      data == null ? '正在载入图片…' : '图片暂时无法载入',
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
                      child: Text('这不是可显示的图片格式', style: AppText.caption.style.copyWith(color: colors.text3)),
                    ),
                  ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  (block.extra['filename'] ?? '已存为附件').toString(),
                  style: caption,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (canPick)
                TextButton(
                  key: Key('imageReplace-${block.id}'),
                  onPressed: widget.onPickImage,
                  child: const Text('更换图片'),
                ),
              if (widget.onRemoveImage != null && !widget.readOnly)
                TextButton(
                  key: Key('imageRemove-${block.id}'),
                  onPressed: widget.onRemoveImage,
                  child: const Text('移除图片'),
                ),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (block.url.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.small),
            child: Image.network(
              block.url,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => Container(
                height: 80,
                alignment: Alignment.center,
                color: colors.fill,
                child: Text('无法加载图片，请检查链接', style: AppText.caption.style.copyWith(color: colors.text3)),
              ),
            ),
          ),
        Row(
          children: [
            if (canPick)
              OutlinedButton.icon(
                key: Key('imagePick-${block.id}'),
                onPressed: widget.onPickImage,
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('选择图片'),
              ),
            if (canPick) const SizedBox(width: Space.s),
            Expanded(
              child: TextField(
                key: Key('imageUrl-${block.id}'),
                controller: _url,
                style: caption,
                decoration: InputDecoration(
                  hintText: canPick ? '或粘贴图片链接（https://…）' : '图片链接（https://…）',
                  hintStyle: AppText.caption.style.copyWith(color: colors.text3),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onChanged: widget.onUrl,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _childPage(AppColors colors) {
    final title = widget.childTitle ?? '未命名页面';
    return Material(
      color: colors.fill,
      borderRadius: BorderRadius.circular(Radii.small),
      child: InkWell(
        key: Key('childPage-${block.id}'),
        borderRadius: BorderRadius.circular(Radii.small),
        onTap: widget.onOpenChild,
        child: SizedBox(
          height: Sizes.input,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            child: Row(
              children: [
                Icon(Icons.description_outlined, size: 16, color: colors.text2),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.style.copyWith(color: colors.text),
                  ),
                ),
                Icon(Icons.chevron_right, size: 16, color: colors.text3),
              ],
            ),
          ),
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
        child: IconButton(
          key: Key('blockHandle-$blockId'),
          tooltip: '拖动排序，长按打开菜单',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          iconSize: 16,
          onPressed: onMenu,
          icon: Icon(Icons.drag_indicator, color: colors.text3),
        ),
      ),
    );
  }
}
