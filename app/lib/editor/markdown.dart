import 'block.dart';
import 'document.dart';

/// Markdown for a page: title as an H1, then blocks in reading order with
/// two-space indents for nested lists, toggles and todos. Image blocks point
/// at their link; an attachment-only image becomes a placeholder with its
/// file name.
String exportPageMarkdown(EditorDocument doc) {
  final out = StringBuffer();
  final title = doc.title.trim();
  if (title.isNotEmpty) out.writeln('# $title\n');
  final visible = _allInOrder(doc);
  final depths = _depths(doc);
  final counters = <int, int>{};
  for (var i = 0; i < visible.length; i++) {
    final b = visible[i];
    final depth = depths[b.id] ?? b.indent;
    final pad = '  ' * depth;
    if (b.type == BlockType.numberedList) {
      counters[depth] = (counters[depth] ?? 0) + 1;
    } else {
      counters.remove(depth);
    }
    counters.removeWhere((d, _) => d > depth);
    final text = _inline(b);
    switch (b.type) {
      case BlockType.paragraph:
        out.writeln('$pad$text');
        if (i + 1 < visible.length) out.writeln();
      case BlockType.heading1:
        out.writeln('$pad# $text');
      case BlockType.heading2:
        out.writeln('$pad## $text');
      case BlockType.heading3:
        out.writeln('$pad### $text');
      case BlockType.bulletedList:
        out.writeln('$pad- $text');
      case BlockType.numberedList:
        out.writeln('$pad${counters[depth]}. $text');
      case BlockType.todo:
        out.writeln('$pad- [${b.checked ? 'x' : ' '}] $text');
      case BlockType.toggle:
        out.writeln('$pad- $text');
      case BlockType.quote:
        out.writeln('$pad> $text');
      case BlockType.callout:
        out.writeln('$pad> ${b.emoji} $text');
      case BlockType.code:
        final fence = b.text.contains('```') ? '~~~' : '```';
        final lang = b.language == 'plain' ? '' : b.language;
        out.writeln('$pad$fence$lang');
        for (final line in b.text.split('\n')) {
          out.writeln('$pad$line');
        }
        out.writeln('$pad$fence');
      case BlockType.divider:
        out.writeln('$pad---');
      case BlockType.image:
        final name = (b.extra['filename'] ?? '图片').toString();
        out.writeln('$pad![$name](${b.url})');
      case BlockType.childPage:
      case BlockType.unknown:
        if (b.text.isNotEmpty) out.writeln('$pad$text');
    }
  }
  final body = out.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trimRight();
  return '$body\n';
}

List<EditorBlock> _allInOrder(EditorDocument doc) {
  final out = <EditorBlock>[];
  void walk(String? parent) {
    for (final b in doc.childrenOf(parent)) {
      out.add(b);
      walk(b.id);
    }
  }

  walk(null);
  return out;
}

Map<String, int> _depths(EditorDocument doc) {
  final out = <String, int>{};
  for (final b in doc.blocks) {
    var depth = 0;
    var parent = b.parentBlockId;
    final guard = <String>{};
    while (parent != null && guard.add(parent)) {
      depth++;
      parent = doc.byId(parent)?.parentBlockId;
    }
    out[b.id] = depth > b.indent ? depth : b.indent;
  }
  return out;
}

String _inline(EditorBlock b) {
  if (b.spans.isEmpty) return _escapeMd(b.text);
  final spans = [...b.spans]..sort((a, c) => a.start.compareTo(c.start));
  final buf = StringBuffer();
  var cursor = 0;
  for (final span in spans) {
    final start = span.start.clamp(0, b.text.length);
    final end = span.end.clamp(start, b.text.length);
    if (start < cursor) continue;
    if (start > cursor) buf.write(_escapeMd(b.text.substring(cursor, start)));
    var piece = _escapeMd(b.text.substring(start, end));
    final marks = span.marks;
    if (piece.trim().isNotEmpty) {
      final lead = piece.substring(0, piece.length - piece.trimLeft().length);
      final trail = piece.substring(piece.trimRight().length);
      var core = piece.trim();
      if (marks.contains('code')) core = '`$core`';
      if (marks.contains('bold')) core = '**$core**';
      if (marks.contains('italic')) core = '*$core*';
      if (marks.contains('strikethrough')) core = '~~$core~~';
      if (marks.contains('link') && span.href != null) core = '[$core](${span.href})';
      piece = '$lead$core$trail';
    }
    buf.write(piece);
    cursor = end;
  }
  if (cursor < b.text.length) buf.write(_escapeMd(b.text.substring(cursor)));
  return buf.toString();
}

String _escapeMd(String s) => s.replaceAllMapped(RegExp(r'([\\`*_\[\]<>])'), (m) => '\\${m[1]}');
