/// Inline marks on a plain-text range. Unknown mark names are preserved.
class InlineSpanMark {
  InlineSpanMark({
    required this.start,
    required this.end,
    required this.marks,
    this.href,
  });

  int start;
  int end;
  final Set<String> marks;
  String? href;

  bool get isEmpty => start >= end || marks.isEmpty;

  InlineSpanMark copy() => InlineSpanMark(
        start: start,
        end: end,
        marks: {...marks},
        href: href,
      );

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'marks': marks.toList()..sort(),
        if (href != null) 'href': href,
      };

  factory InlineSpanMark.fromJson(Map<String, dynamic> j) => InlineSpanMark(
        start: (j['start'] as num?)?.toInt() ?? 0,
        end: (j['end'] as num?)?.toInt() ?? 0,
        marks: {
          for (final m in (j['marks'] as List? ?? const [])) m.toString(),
        },
        href: j['href'] as String?,
      );
}

/// Shift or shrink marks after a replace starting at [offset].
List<InlineSpanMark> transformMarks(
  List<InlineSpanMark> marks, {
  required int offset,
  required int deleted,
  required int inserted,
}) {
  final delta = inserted - deleted;
  final deleteEnd = offset + deleted;
  final out = <InlineSpanMark>[];
  for (final raw in marks) {
    final m = raw.copy();
    if (m.end <= offset) {
      out.add(m);
      continue;
    }
    if (m.start >= deleteEnd) {
      m.start += delta;
      m.end += delta;
      if (!m.isEmpty) out.add(m);
      continue;
    }
    // Overlaps the edited region.
    if (m.start >= offset && m.end <= deleteEnd) {
      // Fully deleted. If we inserted, drop the mark (selection was replaced).
      continue;
    }
    if (m.start < offset && m.end > deleteEnd) {
      m.end += delta;
      if (!m.isEmpty) out.add(m);
      continue;
    }
    if (m.start < offset) {
      m.end = offset;
      if (!m.isEmpty) out.add(m);
      continue;
    }
    m.start = offset + inserted;
    m.end = m.end + delta;
    if (!m.isEmpty) out.add(m);
  }
  return _coalesce(out);
}

List<InlineSpanMark> toggleMarks(
  List<InlineSpanMark> marks, {
  required int start,
  required int end,
  required String mark,
  String? href,
}) {
  if (end <= start) return marks;
  final allHave = _coverage(marks, start, end, mark);
  final points = <int>{start, end};
  for (final m in marks) {
    if (!m.isEmpty) {
      points.add(m.start);
      points.add(m.end);
    }
  }
  final sorted = points.toList()..sort();
  final next = <InlineSpanMark>[];
  for (var i = 0; i < sorted.length - 1; i++) {
    final a = sorted[i];
    final b = sorted[i + 1];
    if (b <= a) continue;
    final segMarks = <String>{};
    String? segHref;
    for (final m in marks) {
      if (m.start <= a && m.end >= b) {
        segMarks.addAll(m.marks);
        if (m.href != null && m.href!.isNotEmpty) segHref = m.href;
      }
    }
    final inRange = a >= start && b <= end;
    if (inRange) {
      if (allHave) {
        segMarks.remove(mark);
        if (mark == 'link') segHref = null;
      } else {
        segMarks.add(mark);
        if (mark == 'link') segHref = href ?? segHref;
      }
    }
    if (segMarks.isEmpty) continue;
    if (next.isNotEmpty) {
      final prev = next.last;
      if (prev.end == a &&
          prev.href == segHref &&
          prev.marks.length == segMarks.length &&
          prev.marks.containsAll(segMarks)) {
        prev.end = b;
        continue;
      }
    }
    next.add(InlineSpanMark(start: a, end: b, marks: segMarks, href: segHref));
  }
  return _coalesce(next);
}

bool _coverage(List<InlineSpanMark> marks, int start, int end, String mark) {
  var pos = start;
  final covered = marks.where((m) => m.marks.contains(mark)).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  for (final m in covered) {
    if (m.end <= pos) continue;
    if (m.start > pos) return false;
    if (m.end > pos) pos = m.end;
    if (pos >= end) return true;
  }
  return pos >= end;
}

List<InlineSpanMark> _coalesce(List<InlineSpanMark> marks) {
  final clean = marks.where((m) => !m.isEmpty).toList()
    ..sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : a.end.compareTo(b.end);
    });
  final merged = <InlineSpanMark>[];
  for (final m in clean) {
    if (merged.isNotEmpty) {
      final prev = merged.last;
      if (prev.end == m.start &&
          prev.href == m.href &&
          prev.marks.length == m.marks.length &&
          prev.marks.containsAll(m.marks)) {
        prev.end = m.end;
        continue;
      }
    }
    merged.add(m.copy());
  }
  return merged;
}

Set<String> marksAt(List<InlineSpanMark> marks, int offset) {
  final out = <String>{};
  for (final m in marks) {
    if (offset >= m.start && offset < m.end) out.addAll(m.marks);
  }
  return out;
}
