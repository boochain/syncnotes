import 'package:uuid/uuid.dart';

import 'block.dart';
import 'document.dart';
import 'spans.dart';

/// A block produced by [parseMarkdown]: the block itself plus the index of
/// its parent in the same list (null = top level of the page).
class ImportedBlock {
  ImportedBlock(this.block, this.parentIndex);
  final EditorBlock block;
  final int? parentIndex;
}

class ImportedMarkdown {
  ImportedMarkdown(this.title, this.blocks);
  final String? title;
  final List<ImportedBlock> blocks;
}

/// Parses common Markdown into blocks: ATX headings, bullet / numbered / task
/// lists (nested by indentation), quotes, fenced code, dividers, images on
/// their own line, and inline **bold**, *italic*, ~~strike~~, `code`, [links].
/// A leading `# Title` becomes the page title.
ImportedMarkdown parseMarkdown(String source) {
  final lines = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  String? title;
  final out = <ImportedBlock>[];
  // Stack of (indent width, index) for list nesting.
  final listStack = <(int, int)>[];
  var order = 0;
  var i = 0;
  final paragraph = <String>[];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final (text, spans) = parseInline(paragraph.join('\n'));
    out.add(ImportedBlock(EditorBlock(id: 'i${out.length}', type: BlockType.paragraph, text: text, spans: spans, order: order++), null));
    paragraph.clear();
  }

  while (i < lines.length) {
    final raw = lines[i];
    final line = raw.trimRight();
    final trimmed = line.trimLeft();
    final indentWidth = _indentWidth(line.substring(0, line.length - trimmed.length));

    final fence = RegExp(r'^(```|~~~)\s*([\w+#.-]*)\s*$').firstMatch(trimmed);
    if (fence != null) {
      flushParagraph();
      final marker = fence[1]!;
      final lang = fence[2] ?? '';
      final body = <String>[];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith(marker)) {
        body.add(lines[i]);
        i++;
      }
      i++;
      out.add(ImportedBlock(
        EditorBlock(id: 'i${out.length}', type: BlockType.code, text: body.join('\n'), language: lang.isEmpty ? 'plain' : lang, order: order++),
        null,
      ));
      listStack.clear();
      continue;
    }

    if (trimmed.isEmpty) {
      flushParagraph();
      i++;
      continue;
    }

    final heading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*$').firstMatch(trimmed);
    if (heading != null) {
      flushParagraph();
      final level = heading[1]!.length;
      final (text, spans) = parseInline(heading[2]!);
      if (title == null && out.isEmpty && level == 1) {
        title = text;
      } else {
        final type = level == 1 ? BlockType.heading1 : (level == 2 ? BlockType.heading2 : BlockType.heading3);
        out.add(ImportedBlock(EditorBlock(id: 'i${out.length}', type: type, text: text, spans: spans, order: order++), null));
      }
      listStack.clear();
      i++;
      continue;
    }

    if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
      flushParagraph();
      out.add(ImportedBlock(EditorBlock(id: 'i${out.length}', type: BlockType.divider, order: order++), null));
      listStack.clear();
      i++;
      continue;
    }

    final image = RegExp(r'^!\[([^\]]*)\]\(\s*<?([^\s)>]*)>?\s*(?:"[^"]*")?\)$').firstMatch(trimmed);
    if (image != null) {
      flushParagraph();
      final url = image[2]!;
      out.add(ImportedBlock(
        EditorBlock(
          id: 'i${out.length}',
          type: BlockType.image,
          text: image[1] ?? '',
          url: url.startsWith('http://') || url.startsWith('https://') ? url : '',
          order: order++,
        ),
        null,
      ));
      listStack.clear();
      i++;
      continue;
    }

    final quote = RegExp(r'^>\s?(.*)$').firstMatch(trimmed);
    if (quote != null) {
      flushParagraph();
      final (text, spans) = parseInline(quote[1]!);
      out.add(ImportedBlock(EditorBlock(id: 'i${out.length}', type: BlockType.quote, text: text, spans: spans, order: order++), null));
      listStack.clear();
      i++;
      continue;
    }

    final list = RegExp(r'^([-*+]|\d{1,9}[.)])\s+(.*)$').firstMatch(trimmed);
    if (list != null) {
      flushParagraph();
      var body = list[2]!;
      final ordered = RegExp(r'^\d').hasMatch(list[1]!);
      var type = ordered ? BlockType.numberedList : BlockType.bulletedList;
      var checked = false;
      final todo = RegExp(r'^\[([ xX])\]\s+(.*)$').firstMatch(body);
      if (todo != null) {
        type = BlockType.todo;
        checked = todo[1] != ' ';
        body = todo[2]!;
      }
      while (listStack.isNotEmpty && listStack.last.$1 >= indentWidth) {
        listStack.removeLast();
      }
      final parent = listStack.isEmpty ? null : listStack.last.$2;
      final (text, spans) = parseInline(body);
      final index = out.length;
      out.add(ImportedBlock(
        EditorBlock(
          id: 'i$index',
          type: type,
          text: text,
          spans: spans,
          checked: checked,
          indent: listStack.length,
          order: order++,
        ),
        parent,
      ));
      listStack.add((indentWidth, index));
      i++;
      continue;
    }

    paragraph.add(trimmed);
    listStack.clear();
    i++;
  }
  flushParagraph();
  return ImportedMarkdown(title, out);
}

int _indentWidth(String ws) {
  var w = 0;
  for (final c in ws.codeUnits) {
    w += c == 9 ? 4 : 1;
  }
  return w;
}

/// Inline Markdown → plain text + marks. Backslash escapes are honoured.
/// [offset] shifts mark positions (used when recursing into link labels).
(String, List<InlineSpanMark>) parseInline(String source) => _Inline().run(source);

class _Inline {
  final text = StringBuffer();
  final spans = <InlineSpanMark>[];
  // Open delimiters: (marker, mark name, text offset).
  final open = <(String, String, int)>[];

  int? _lastOpen(String marker) {
    for (var k = open.length - 1; k >= 0; k--) {
      if (open[k].$1 == marker) return k;
    }
    return null;
  }

  bool _close(String marker, int markerLength, String source, int i) {
    final k = _lastOpen(marker);
    if (k == null) return false;
    final (_, mark, start) = open.removeAt(k);
    if (text.length > start) spans.add(InlineSpanMark(start: start, end: text.length, marks: {mark}));
    return true;
  }

  (String, List<InlineSpanMark>) run(String source) {
    var i = 0;
    while (i < source.length) {
      final c = source[i];
      if (c == '\\' && i + 1 < source.length && r'\`*_[]()<>~!#+-.|'.contains(source[i + 1])) {
        text.write(source[i + 1]);
        i += 2;
        continue;
      }
      if (c == '`') {
        var tickLen = 1;
        while (i + tickLen < source.length && source[i + tickLen] == '`') {
          tickLen++;
        }
        final fence = '`' * tickLen;
        final close = source.indexOf(fence, i + tickLen);
        if (close > i + tickLen) {
          var codeText = source.substring(i + tickLen, close);
          if (codeText.length >= 2 && codeText.startsWith(' ') && codeText.endsWith(' ') && codeText.trim().isNotEmpty) {
            codeText = codeText.substring(1, codeText.length - 1);
          }
          final start = text.length;
          text.write(codeText);
          if (text.length > start) {
            spans.add(InlineSpanMark(start: start, end: text.length, marks: {'code'}));
          }
          i = close + tickLen;
          continue;
        }
      }
      var handled = false;
      for (final (marker, mark) in const [('**', 'bold'), ('__', 'bold'), ('~~', 'strikethrough')]) {
        if (!source.startsWith(marker, i)) continue;
        if (_lastOpen(marker) != null) {
          _close(marker, 2, source, i);
          i += 2;
          handled = true;
          break;
        }
        final close = source.indexOf(marker, i + 2);
        if (close > i + 2) {
          open.add((marker, mark, text.length));
          i += 2;
          handled = true;
          break;
        }
      }
      if (handled) continue;
      if ((c == '*' || c == '_') && !(i + 1 < source.length && source[i + 1] == c) && !(i > 0 && source[i - 1] == c)) {
        if (_lastOpen(c) != null) {
          _close(c, 1, source, i);
          i++;
          continue;
        }
        final close = source.indexOf(c, i + 1);
        final prevWord = i > 0 && RegExp(r'\w').hasMatch(source[i - 1]);
        if (close > i + 1 && !(c == '_' && prevWord)) {
          open.add((c, 'italic', text.length));
          i++;
          continue;
        }
      }
      if (c == '[' && !(i > 0 && source[i - 1] == '!')) {
        final m = RegExp(r'^\[([^\]]*)\]\(\s*<?([^\s)>]*)>?\s*(?:"[^"]*")?\)').firstMatch(source.substring(i));
        if (m != null) {
          final start = text.length;
          final inner = _Inline().run(m[1]!);
          text.write(inner.$1);
          for (final s in inner.$2) {
            spans.add(InlineSpanMark(start: s.start + start, end: s.end + start, marks: s.marks, href: s.href));
          }
          if (text.length > start) {
            spans.add(InlineSpanMark(start: start, end: text.length, marks: {'link'}, href: m[2]));
          }
          i += m[0]!.length;
          continue;
        }
      }
      text.write(c);
      i++;
    }
    // Delimiters that never closed are literal text: restore them in order.
    final unclosed = [...open]..sort((a, b) => a.$3.compareTo(b.$3));
    var result = text.toString();
    for (final (marker, _, start) in unclosed.reversed) {
      result = result.substring(0, start) + marker + result.substring(start);
      for (final s in spans) {
        if (s.start >= start) s.start += marker.length;
        if (s.end >= start) s.end += marker.length;
      }
    }
    return (result, spans.where((s) => !s.isEmpty).toList());
  }
}

/// Appends imported blocks to the end of [doc] as one undo step. A single
/// empty paragraph is replaced by the import. Returns the number of blocks.
int appendImportedBlocks(EditorDocument doc, List<ImportedBlock> imported) {
  if (imported.isEmpty) return 0;
  const uuid = Uuid();
  doc.recordImportUndo();
  final top = doc.childrenOf(null);
  if (top.length == 1 && top.first.type == BlockType.paragraph && top.first.text.isEmpty && doc.childrenOf(top.first.id).isEmpty) {
    doc.blocks.remove(top.first);
  }
  final ids = [for (final _ in imported) uuid.v4()];
  var topOrder = doc.childrenOf(null).fold<int>(0, (m, b) => b.order > m ? b.order : m);
  final childCount = <String, int>{};
  for (var i = 0; i < imported.length; i++) {
    final src = imported[i].block;
    final parentIndex = imported[i].parentIndex;
    final parentId = parentIndex == null ? null : ids[parentIndex];
    final int order;
    if (parentId == null) {
      topOrder += 1000;
      order = topOrder;
    } else {
      final n = (childCount[parentId] ?? 0) + 1;
      childCount[parentId] = n;
      order = n * 1000;
    }
    doc.blocks.add(EditorBlock(
      id: ids[i],
      type: src.type,
      text: src.text,
      spans: [for (final m in src.spans) m.copy()],
      order: order,
      indent: src.indent,
      checked: src.checked,
      language: src.language,
      url: src.url,
      parentBlockId: parentId,
    ));
  }
  return imported.length;
}
