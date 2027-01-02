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
  final visited = <String>{};
  void walk(String? parent) {
    for (final b in doc.childrenOf(parent)) {
      if (!visited.add(b.id)) continue;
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
  final pts = <int>{0, b.text.length};
  for (final s in b.spans) {
    pts.add(s.start.clamp(0, b.text.length));
    pts.add(s.end.clamp(0, b.text.length));
  }
  final sorted = pts.toList()..sort();
  final buf = StringBuffer();
  for (var i = 0; i < sorted.length - 1; i++) {
    final start = sorted[i];
    final end = sorted[i + 1];
    if (end <= start) continue;
    final marks = <String>{};
    String? href;
    for (final s in b.spans) {
      if (s.start <= start && s.end >= end) {
        marks.addAll(s.marks);
        if (s.href != null && s.href!.isNotEmpty) href = s.href;
      }
    }
    final rawSlice = b.text.substring(start, end);
    if (marks.isEmpty) {
      buf.write(_escapeMd(rawSlice));
      continue;
    }
    if (rawSlice.trim().isEmpty) {
      buf.write(_escapeMd(rawSlice));
      continue;
    }
    final lead = rawSlice.substring(0, rawSlice.length - rawSlice.trimLeft().length);
    final trail = rawSlice.substring(rawSlice.trimRight().length);
    final rawCore = rawSlice.trim();
    String core;
    if (marks.contains('code')) {
      var longestTicks = 0;
      for (final m in RegExp(r'`+').allMatches(rawCore)) {
        final len = m.end - m.start;
        if (len > longestTicks) longestTicks = len;
      }
      final fence = '`' * (longestTicks + 1);
      final needsSpace = rawCore.startsWith('`') || rawCore.endsWith('`');
      core = needsSpace ? '$fence $rawCore $fence' : '$fence$rawCore$fence';
    } else {
      core = _escapeMd(rawCore);
    }
    if (marks.contains('bold')) core = '**$core**';
    if (marks.contains('italic')) core = '*$core*';
    if (marks.contains('strikethrough')) core = '~~$core~~';
    if (marks.contains('link') && href != null) core = '[$core]($href)';
    buf.write('$lead$core$trail');
  }
  return buf.toString();
}

String _escapeMd(String s) => s.replaceAllMapped(RegExp(r'([\\`*_\[\]<>])'), (m) => '\\${m[1]}');
