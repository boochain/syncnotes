import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sync/controller.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

/// Simple title + body editor. The full block editor is a later milestone.
class InboxNotePage extends StatefulWidget {
  const InboxNotePage({super.key, required this.sync, required this.item, required this.onClose});

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;

  @override
  State<InboxNotePage> createState() => InboxNotePageState();
}

class InboxNotePageState extends State<InboxNotePage> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  bool _preview = false;
  bool _saving = false;
  bool _dirty = false;

  bool get _wide => MediaQuery.sizeOf(context).width >= kWideBreakpoint;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _title = TextEditingController(text: (item.payload['title'] ?? item.payload['name'] ?? '').toString());
    _body = TextEditingController(text: (item.payload['body'] ?? item.payload['text'] ?? '').toString());
    _title.addListener(_markDirty);
    _body.addListener(_markDirty);
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final title = _title.text.trim();
      final body = _body.text;
      await widget.sync.enqueueUpdate(widget.item.id, payload: {
        'title': title,
        'body': body,
        'text': title.isNotEmpty ? title : body,
      });
      if (mounted) setState(() => _dirty = false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> close() async {
    await _close();
  }

  Future<void> _close() async {
    if (_dirty) await _save();
    widget.onClose();
  }

  void _wrapSelection(String left, [String? right]) {
    final end = right ?? left;
    final ctl = _body;
    final sel = ctl.selection;
    final text = ctl.text;
    if (!sel.isValid) return;
    final start = sel.start;
    final stop = sel.end;
    final mid = text.substring(start, stop);
    final next = text.replaceRange(start, stop, '$left$mid$end');
    ctl.value = TextEditingValue(
      text: next,
      selection: TextSelection(baseOffset: start + left.length, extentOffset: stop + left.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final showSplit = _wide;
    final showEditor = showSplit || !_preview;
    final showPreview = showSplit || _preview;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () => _wrapSelection('**'),
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () => _wrapSelection('**'),
        const SingleActivator(LogicalKeyboardKey.keyI, control: true): () => _wrapSelection('*'),
        const SingleActivator(LogicalKeyboardKey.keyI, meta: true): () => _wrapSelection('*'),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          key: const Key('pageNoteEditor'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('noteBack'),
                  tooltip: '返回',
                  onPressed: _close,
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: TextField(
                    key: const Key('noteTitle'),
                    controller: _title,
                    style: AppText.title.style.copyWith(color: colors.text),
                    decoration: const InputDecoration(
                      hintText: '无标题',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                if (!showSplit)
                  TextButton(
                    key: const Key('noteTogglePreview'),
                    onPressed: () => setState(() => _preview = !_preview),
                    child: Text(_preview ? '编辑' : '预览'),
                  ),
                TextButton(
                  key: const Key('noteSave'),
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? '保存中…' : (_dirty ? '保存' : '已保存')),
                ),
              ],
            ),
            Text(
              '这是简易正文，完整块编辑器将在后续里程碑提供。宽屏左侧编辑、右侧预览；快捷键 Ctrl+B / Ctrl+I / Ctrl+S。',
              style: AppText.caption.style.copyWith(color: colors.text3),
            ),
            const SizedBox(height: Space.s),
            if (showEditor && !showSplit)
              _toolbar(colors),
            Expanded(
              child: showSplit
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: Column(
                          children: [
                            _toolbar(colors),
                            Expanded(child: _editor(colors)),
                          ],
                        )),
                        VerticalDivider(width: 1, color: colors.separator),
                        Expanded(child: _previewPane(colors)),
                      ],
                    )
                  : (showPreview ? _previewPane(colors) : _editor(colors)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(AppColors colors) {
    return Row(
      children: [
        IconButton(
          tooltip: '粗体',
          onPressed: () => _wrapSelection('**'),
          icon: const Icon(Icons.format_bold, size: 20),
        ),
        IconButton(
          tooltip: '斜体',
          onPressed: () => _wrapSelection('*'),
          icon: const Icon(Icons.format_italic, size: 20),
        ),
        IconButton(
          tooltip: '行内代码',
          onPressed: () => _wrapSelection('`'),
          icon: const Icon(Icons.code, size: 20),
        ),
      ],
    );
  }

  Widget _editor(AppColors colors) {
    return TextField(
      key: const Key('noteBody'),
      controller: _body,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: AppText.body.style.copyWith(color: colors.text, height: 1.55),
      decoration: const InputDecoration(
        hintText: '写点什么…',
        border: InputBorder.none,
      ),
    );
  }

  Widget _previewPane(AppColors colors) {
    return SingleChildScrollView(
      key: const Key('notePreview'),
      padding: const EdgeInsets.all(Space.m),
      child: _SimpleMarkdown(source: _body.text, colors: colors),
    );
  }
}

/// Very small preview: headings, lists, and inline ** * ` **. Not a block editor.
class _SimpleMarkdown extends StatelessWidget {
  const _SimpleMarkdown({required this.source, required this.colors});
  final String source;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    if (source.trim().isEmpty) {
      return Text('（空）', style: AppText.body.style.copyWith(color: colors.text3));
    }
    final children = <Widget>[];
    for (final raw in source.split('\n')) {
      final line = raw;
      TextStyle style = AppText.body.style.copyWith(color: colors.text, height: 1.55);
      var text = line;
      if (line.startsWith('### ')) {
        style = AppText.title.style.copyWith(color: colors.text);
        text = line.substring(4);
      } else if (line.startsWith('## ')) {
        style = AppText.headline.style.copyWith(color: colors.text);
        text = line.substring(3);
      } else if (line.startsWith('# ')) {
        style = AppText.headline.style.copyWith(color: colors.text, fontSize: 28);
        text = line.substring(2);
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        text = '• ${line.substring(2)}';
      }
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: Space.s),
        child: Text.rich(_inline(text, style, colors)),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}

TextSpan _inline(String text, TextStyle base, AppColors colors) {
  final spans = <TextSpan>[];
  final pattern = RegExp(r'(\*\*[^*]+\*\*|\*[^*]+\*|`[^`]+`)');
  var cursor = 0;
  for (final m in pattern.allMatches(text)) {
    if (m.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, m.start), style: base));
    }
    final raw = m.group(0)!;
    if (raw.startsWith('**')) {
      spans.add(TextSpan(text: raw.substring(2, raw.length - 2), style: base.copyWith(fontWeight: FontWeight.w600)));
    } else if (raw.startsWith('`')) {
      spans.add(TextSpan(
        text: raw.substring(1, raw.length - 1),
        style: base.copyWith(fontFamily: FontTokens.mono, backgroundColor: colors.fill),
      ));
    } else {
      spans.add(TextSpan(text: raw.substring(1, raw.length - 1), style: base.copyWith(fontStyle: FontStyle.italic)));
    }
    cursor = m.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor), style: base));
  }
  return TextSpan(style: base, children: spans);
}
