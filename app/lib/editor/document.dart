import 'package:uuid/uuid.dart';

import '../sync/models.dart';
import 'block.dart';
import 'spans.dart';

class _Snap {
  _Snap(this.title, this.icon, this.coverColor, this.blocks);
  final String title;
  final String? icon;
  final String? coverColor;
  final List<EditorBlock> blocks;
}

/// In-memory page document. Structural edits go through this so undo works.
class EditorDocument {
  EditorDocument({
    required this.pageId,
    this.pageType = 'page',
    this.title = '',
    this.icon,
    this.coverColor,
    List<EditorBlock>? blocks,
  }) : blocks = blocks ?? [];

  final String pageId;
  String pageType;
  String title;
  String? icon;
  String? coverColor;
  final List<EditorBlock> blocks;
  final _undo = <_Snap>[];
  final _redo = <_Snap>[];
  final _uuid = const Uuid();
  String? _lastTextUndoBlockId;
  int _lastTextUndoMs = 0;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  List<EditorBlock> childrenOf(String? parentId) {
    final list = blocks.where((b) => b.parentBlockId == parentId).toList()
      ..sort((a, b) {
        final o = a.order.compareTo(b.order);
        return o != 0 ? o : a.id.compareTo(b.id);
      });
    return list;
  }

  /// Depth-first visible blocks, honoring collapsed toggles and guarding
  /// against cyclic parent links from malformed payloads.
  List<EditorBlock> visibleBlocks() {
    final out = <EditorBlock>[];
    final visited = <String>{};
    void walk(String? parent) {
      for (final b in childrenOf(parent)) {
        if (!visited.add(b.id)) continue;
        out.add(b);
        if (b.type == BlockType.toggle && b.collapsed) continue;
        walk(b.id);
      }
    }

    walk(null);
    return out;
  }

  bool _isDescendant(String candidateId, String ancestorId) {
    var cur = byId(candidateId)?.parentBlockId;
    final seen = <String>{};
    while (cur != null && seen.add(cur)) {
      if (cur == ancestorId) return true;
      cur = byId(cur)?.parentBlockId;
    }
    return false;
  }

  EditorBlock? byId(String id) {
    for (final b in blocks) {
      if (b.id == id) return b;
    }
    return null;
  }

  void _pushUndo({bool clearTypingCoalesce = true}) {
    _undo.add(
      _Snap(title, icon, coverColor, [for (final b in blocks) b.copy()]),
    );
    if (_undo.length > 80) _undo.removeAt(0);
    _redo.clear();
    if (clearTypingCoalesce) {
      _lastTextUndoBlockId = null;
      _lastTextUndoMs = 0;
    }
  }

  /// Records an undo point for a bulk change such as a Markdown import.
  void recordImportUndo() => _pushUndo();

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(
      _Snap(title, icon, coverColor, [for (final b in blocks) b.copy()]),
    );
    final s = _undo.removeLast();
    _restore(s);
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(
      _Snap(title, icon, coverColor, [for (final b in blocks) b.copy()]),
    );
    _restore(_redo.removeLast());
  }

  void _restore(_Snap s) {
    title = s.title;
    icon = s.icon;
    coverColor = s.coverColor;
    blocks
      ..clear()
      ..addAll([for (final b in s.blocks) b.copy()]);
  }

  EditorBlock insert({
    String? afterId,
    String? parentId,
    BlockType type = BlockType.paragraph,
    String text = '',
    int? indent,
    bool recordUndo = true,
  }) {
    if (recordUndo) _pushUndo();
    final after = afterId == null ? null : byId(afterId);
    final effectiveParent = parentId ?? after?.parentBlockId;
    final siblings = childrenOf(effectiveParent);
    var index = siblings.indexWhere((b) => b.id == afterId);
    if (afterId == null) index = siblings.length - 1;
    final prevOrder = index >= 0 ? siblings[index].order : 0;
    final nextOrder = index + 1 < siblings.length
        ? siblings[index + 1].order
        : prevOrder + 2000;
    var order = prevOrder + ((nextOrder - prevOrder) ~/ 2);
    if (order <= prevOrder ||
        (index + 1 < siblings.length && order >= nextOrder)) {
      _reindex(effectiveParent);
      return insert(
        afterId: afterId,
        parentId: effectiveParent,
        type: type,
        text: text,
        indent: indent,
        recordUndo: false,
      );
    }
    final block = EditorBlock(
      id: _uuid.v4(),
      type: type,
      text: text,
      order: order,
      indent: indent ?? after?.indent ?? 0,
      parentBlockId: effectiveParent,
    );
    blocks.add(block);
    return block;
  }

  void _reindex(String? parentId) {
    final siblings = childrenOf(parentId);
    for (var i = 0; i < siblings.length; i++) {
      siblings[i].order = (i + 1) * 1000;
    }
  }

  void ensureMinimum() {
    if (childrenOf(null).isEmpty) {
      blocks.add(
        EditorBlock(id: _uuid.v4(), type: BlockType.paragraph, order: 1000),
      );
    }
  }

  EditorBlock split(String id, int caret) {
    _pushUndo();
    final block = byId(id)!;
    final originalLength = block.text.length;
    final cut = caret.clamp(0, originalLength);
    final wasAtEnd = cut >= originalLength;
    final right = block.text.substring(cut);
    final left = block.text.substring(0, cut);
    final rightSpans = <InlineSpanMark>[];
    final leftSpans = <InlineSpanMark>[];
    for (final s in block.spans) {
      if (s.end <= cut) {
        leftSpans.add(s.copy());
      } else if (s.start >= cut) {
        rightSpans.add(
          InlineSpanMark(
            start: s.start - cut,
            end: s.end - cut,
            marks: {...s.marks},
            href: s.href,
          ),
        );
      } else {
        leftSpans.add(
          InlineSpanMark(
            start: s.start,
            end: cut,
            marks: {...s.marks},
            href: s.href,
          ),
        );
        rightSpans.add(
          InlineSpanMark(
            start: 0,
            end: s.end - cut,
            marks: {...s.marks},
            href: s.href,
          ),
        );
      }
    }
    block.text = left;
    block.spans = leftSpans;
    var newType = block.type;
    if (block.type == BlockType.heading1 ||
        block.type == BlockType.heading2 ||
        block.type == BlockType.heading3) {
      newType = BlockType.paragraph;
    }
    if (block.type == BlockType.todo && left.isEmpty) {
      newType = BlockType.todo;
    }
    String? parent = block.parentBlockId;
    String? after = block.id;
    var childIndent = block.indent;
    if (block.type == BlockType.toggle && wasAtEnd && !block.collapsed) {
      parent = block.id;
      after = childrenOf(block.id).isEmpty
          ? null
          : childrenOf(block.id).last.id;
      newType = BlockType.paragraph;
      childIndent = 0;
    }
    final created = insert(
      afterId: after,
      parentId: parent,
      type: newType,
      text: right,
      indent: childIndent,
      recordUndo: false,
    );
    created.spans = rightSpans;
    if (created.type == BlockType.todo) created.checked = false;
    return created;
  }

  /// Merge [id] into the previous visible block. Returns the block that now holds the caret, and the caret offset.
  (EditorBlock, int)? mergeWithPrevious(String id) {
    final visible = visibleBlocks();
    final index = visible.indexWhere((b) => b.id == id);
    if (index <= 0) {
      final block = byId(id);
      if (block != null &&
          block.type != BlockType.paragraph &&
          block.text.isEmpty) {
        _pushUndo();
        block.type = BlockType.paragraph;
        block.wireType = null;
        return (block, 0);
      }
      return null;
    }
    _pushUndo();
    final block = visible[index];
    final prev = visible[index - 1];
    if (!blockHasText(prev.type)) {
      if (block.text.isEmpty) {
        _remove(block);
        for (var k = index - 2; k >= 0; k--) {
          if (blockHasText(visible[k].type)) {
            return (visible[k], visible[k].text.length);
          }
        }
        final remaining = visibleBlocks();
        final fallback = remaining.cast<EditorBlock?>().firstWhere(
          (b) => b != null && blockHasText(b.type),
          orElse: () => null,
        );
        return fallback == null ? null : (fallback, 0);
      }
      // Never silently destroy an image or child-page block on Backspace;
      // only remove a pure divider line.
      if (prev.type == BlockType.divider) {
        _remove(prev);
        return (block, 0);
      }
      return null;
    }
    final caret = prev.text.length;
    prev.spans = [
      ...prev.spans,
      for (final s in block.spans)
        InlineSpanMark(
          start: s.start + caret,
          end: s.end + caret,
          marks: {...s.marks},
          href: s.href,
        ),
    ];
    prev.text = '${prev.text}${block.text}';
    // Adopt children of the merged block.
    final adopted = childrenOf(block.id);
    if (adopted.isNotEmpty) {
      final targetParent = prev.type == BlockType.toggle
          ? prev.id
          : block.parentBlockId;
      for (final child in adopted) {
        child.parentBlockId = targetParent;
      }
      _reindex(targetParent);
    }
    _remove(block);
    return (prev, caret);
  }

  void _remove(EditorBlock block) {
    final parent = block.parentBlockId;
    final kids = childrenOf(block.id);
    if (kids.isNotEmpty) {
      final siblings = childrenOf(parent);
      final idx = siblings.indexWhere((b) => b.id == block.id);
      siblings.removeWhere((b) => b.id == block.id);
      for (final k in kids) {
        k.parentBlockId = parent;
      }
      siblings.insertAll(idx < 0 ? siblings.length : idx, kids);
      for (var i = 0; i < siblings.length; i++) {
        siblings[i].order = (i + 1) * 1000;
      }
    }
    blocks.removeWhere((b) => b.id == block.id);
    ensureMinimum();
  }

  void deleteBlock(String id) {
    final block = byId(id);
    if (block == null) return;
    _pushUndo();
    _remove(block);
  }

  void setType(String id, BlockType type, {String? unknownWire}) {
    final block = byId(id);
    if (block == null || (block.type == type && type != BlockType.unknown)) {
      return;
    }
    _pushUndo();
    block.type = type;
    block.wireType = type == BlockType.unknown ? unknownWire : null;
    if (type != BlockType.todo) block.checked = false;
  }

  void setText(
    String id,
    String text, {
    int? replaceStart,
    int? deleted,
    int? inserted,
    bool recordUndo = true,
  }) {
    final block = byId(id);
    if (block == null) return;
    if (recordUndo && text != block.text) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final boundary = (inserted ?? 0) > 1 ||
          (deleted ?? 0) > 1 ||
          text.endsWith(' ') ||
          text.endsWith('\n');
      if (_lastTextUndoBlockId != id || nowMs - _lastTextUndoMs > 1200 || boundary) {
        _pushUndo(clearTypingCoalesce: false);
        _lastTextUndoBlockId = id;
        _lastTextUndoMs = nowMs;
      }
    }
    if (replaceStart != null && deleted != null && inserted != null) {
      block.spans = transformMarks(
        block.spans,
        offset: replaceStart,
        deleted: deleted,
        inserted: inserted,
      );
    }
    block.text = text;
  }

  /// Structural markdown shortcut at the start of a block. Records undo.
  EditorBlock? applyMarkdownShortcut(String id, String text) {
    final block = byId(id);
    if (block == null) return null;
    if (block.type != BlockType.paragraph) return null;
    final hit = markdownShortcut(text);
    if (hit == null) return null;
    final (type, rest) = hit;
    _pushUndo();
    block.type = type;
    block.wireType = null;
    block.text = rest;
    block.spans = [];
    return block;
  }

  void toggleMark(String id, String mark, int start, int end, {String? href}) {
    final block = byId(id);
    if (block == null) return;
    _pushUndo();
    block.spans = toggleMarks(
      block.spans,
      start: start,
      end: end,
      mark: mark,
      href: href,
    );
  }

  void setIndent(String id, int delta) {
    final block = byId(id);
    if (block == null) return;
    // Tab immediately after a toggle nests this block inside that toggle first.
    if (delta > 0) {
      final visible = visibleBlocks();
      final i = visible.indexWhere((b) => b.id == id);
      if (i > 0 &&
          visible[i - 1].type == BlockType.toggle &&
          block.parentBlockId != visible[i - 1].id &&
          !_isDescendant(visible[i - 1].id, block.id)) {
        _pushUndo();
        final toggle = visible[i - 1];
        final kids = childrenOf(toggle.id);
        block.parentBlockId = toggle.id;
        block.indent = 0;
        block.order = kids.isEmpty ? 1000 : kids.last.order + 1000;
        return;
      }
    }
    // Shift+Tab when indent == 0 lifts a nested child right below its old parent.
    if (delta < 0 && block.indent == 0 && block.parentBlockId != null) {
      _pushUndo();
      final oldParentId = block.parentBlockId!;
      final oldParent = byId(oldParentId);
      final grandParent = oldParent?.parentBlockId;
      final siblings = childrenOf(grandParent);
      final parentIdx = siblings.indexWhere((b) => b.id == oldParentId);
      block.parentBlockId = grandParent;
      siblings.insert(parentIdx < 0 ? siblings.length : parentIdx + 1, block);
      for (var k = 0; k < siblings.length; k++) {
        siblings[k].order = (k + 1) * 1000;
      }
      return;
    }
    final next = (block.indent + delta).clamp(0, 8);
    if (next == block.indent) return;
    _pushUndo();
    block.indent = next;
  }

  void move(String id, int direction) {
    final parent = byId(id)?.parentBlockId;
    final siblings = childrenOf(parent);
    final i = siblings.indexWhere((b) => b.id == id);
    final j = i + direction;
    if (i < 0 || j < 0 || j >= siblings.length) return;
    _pushUndo();
    final a = siblings[i].order;
    siblings[i].order = siblings[j].order;
    siblings[j].order = a;
  }

  /// Reorder [id] so it sits at [toIndex] among its current siblings.
  void reorderVisible(int fromIndex, int toIndex) {
    final visible = visibleBlocks();
    if (fromIndex < 0 ||
        toIndex < 0 ||
        fromIndex >= visible.length ||
        toIndex >= visible.length) {
      return;
    }
    final moving = visible[fromIndex];
    final target = visible[toIndex];
    if (moving.id == target.id) return;
    // Refuse to move a toggle block inside one of its own descendants (would create a cycle).
    if (_isDescendant(target.id, moving.id)) return;
    _pushUndo();
    moving.parentBlockId = target.parentBlockId;
    final siblings = childrenOf(moving.parentBlockId);
    siblings.removeWhere((b) => b.id == moving.id);
    final insertAt = siblings.indexWhere((b) => b.id == target.id);
    final idx = insertAt < 0
        ? siblings.length
        : (fromIndex < toIndex ? insertAt + 1 : insertAt);
    siblings.insert(idx.clamp(0, siblings.length), moving);
    for (var i = 0; i < siblings.length; i++) {
      siblings[i].order = (i + 1) * 1000;
    }
  }

  void setChecked(String id, bool value) {
    final block = byId(id);
    if (block == null) return;
    _pushUndo();
    block.checked = value;
  }

  void setCollapsed(String id, bool value) {
    final block = byId(id);
    if (block == null) return;
    block.collapsed = value;
  }

  int numberFor(EditorBlock block) {
    if (block.type != BlockType.numberedList) return 0;
    var n = 1;
    for (final b in childrenOf(block.parentBlockId)) {
      if (b.id == block.id) return n;
      if (b.type == BlockType.numberedList && b.indent == block.indent) {
        n++;
      } else if (b.indent <= block.indent) {
        n = 1;
      }
    }
    return n;
  }

  String plainExcerpt({int max = 200}) {
    final buf = StringBuffer();
    for (final b in visibleBlocks()) {
      if (!blockHasText(b.type) || b.text.isEmpty) continue;
      if (buf.isNotEmpty) buf.write('\n');
      buf.write(b.text);
      if (buf.length >= max) break;
    }
    final s = buf.toString();
    return clipGraphemes(s, max);
  }

  /// Build a document from a page item plus its child block items.
  factory EditorDocument.fromItems({
    required String pageId,
    required String pageType,
    required Map<String, dynamic> pagePayload,
    required List<
      (String id, String? parentId, int revision, Map<String, dynamic> payload)
    >
    blockItems,
  }) {
    final doc = EditorDocument(
      pageId: pageId,
      pageType: pageType,
      title: (pagePayload['title'] ?? pagePayload['name'] ?? '').toString(),
      icon: pagePayload['icon'] as String?,
      coverColor: pagePayload['cover_color'] as String?,
    );
    if (blockItems.isNotEmpty) {
      for (final (id, parentId, revision, payload) in blockItems) {
        final parentBlockId = parentId == pageId ? null : parentId;
        doc.blocks.add(
          EditorBlock.fromPayload(
            id,
            payload,
            parentBlockId: parentBlockId,
            revision: revision,
          ),
        );
      }
    } else if (pagePayload['blocks'] is List) {
      var order = 1000;
      for (final raw in pagePayload['blocks'] as List) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final id = (map['id'] ?? const Uuid().v4()).toString();
        map['order'] = map['order'] ?? order;
        order += 1000;
        doc.blocks.add(
          EditorBlock.fromPayload(
            id,
            map,
            parentBlockId: map['parent_block_id'] as String?,
          ),
        );
      }
    } else {
      final body = (pagePayload['body'] ?? '').toString();
      final text = body.isNotEmpty
          ? body
          : (pagePayload['text'] ?? '').toString();
      // Only treat leftover text as a body when it is not just the title.
      final title = doc.title;
      if (text.isNotEmpty && text != title) {
        doc.blocks.add(
          EditorBlock(
            id: const Uuid().v4(),
            type: BlockType.paragraph,
            text: text,
            order: 1000,
          ),
        );
      }
    }
    doc.ensureMinimum();
    return doc;
  }
}
