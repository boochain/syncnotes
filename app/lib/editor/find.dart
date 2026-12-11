import 'block.dart';

class FindHit {
  const FindHit(this.blockId, this.start, this.end);
  final String blockId;
  final int start;
  final int end;
}

/// Case-insensitive, non-overlapping matches across text blocks, in reading
/// order. The page title is not searched.
List<FindHit> findInBlocks(List<EditorBlock> blocks, String query) {
  final q = query.toLowerCase();
  if (q.isEmpty) return const [];
  final out = <FindHit>[];
  for (final b in blocks) {
    if (!blockHasText(b.type)) continue;
    final text = b.text.toLowerCase();
    var from = 0;
    while (true) {
      final at = text.indexOf(q, from);
      if (at < 0) break;
      out.add(FindHit(b.id, at, at + q.length));
      from = at + q.length;
    }
  }
  return out;
}

/// Apply a literal replacement to the given hits. Hits in the same block are
/// applied from the end so earlier offsets stay valid.
Map<String, String> replaceHits(List<EditorBlock> blocks, List<FindHit> hits, String replacement) {
  final byBlock = <String, List<FindHit>>{};
  for (final h in hits) {
    byBlock.putIfAbsent(h.blockId, () => []).add(h);
  }
  final out = <String, String>{};
  for (final b in blocks) {
    final list = byBlock[b.id];
    if (list == null) continue;
    list.sort((a, c) => c.start.compareTo(a.start));
    var text = b.text;
    for (final h in list) {
      text = text.replaceRange(h.start, h.end, replacement);
    }
    out[b.id] = text;
  }
  return out;
}

class TextStats {
  const TextStats(this.chars, this.words);
  final int chars;
  final int words;
}

/// Characters without whitespace, and words where a run of Latin letters or
/// digits counts as one word and each CJK character counts as one.
TextStats textStats(Iterable<EditorBlock> blocks, {String title = ''}) {
  var chars = 0;
  var words = 0;
  final latin = RegExp(r'[A-Za-z0-9]+(?:[.\-][A-Za-z0-9]+)*');
  final cjk = RegExp(r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF]');
  for (final text in [title, for (final b in blocks) if (blockHasText(b.type)) b.text]) {
    chars += text.replaceAll(RegExp(r'\s'), '').runes.length;
    words += latin.allMatches(text).length + cjk.allMatches(text).length;
  }
  return TextStats(chars, words);
}
