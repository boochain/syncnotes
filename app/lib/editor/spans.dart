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
  final allHave = marks.any((m) => m.start <= start && m.end >= end && m.marks.contains(mark)) &&
      _coverage(marks, start, end, mark);
  final next = <InlineSpanMark>[];
  // Subtract the range from existing marks, then add the toggled range if turning on.
  for (final m in marks) {
    if (m.end <= start || m.start >= end) {
      next.add(m.copy());
      continue;
    }
    if (m.start < start) {
      next.add(InlineSpanMark(start: m.start, end: start, marks: {...m.marks}, href: m.href));
    }
    if (m.end > end) {
      next.add(InlineSpanMark(start: end, end: m.end, marks: {...m.marks}, href: m.href));
    }
    final midStart = m.start < start ? start : m.start;
    final midEnd = m.end > end ? end : m.end;
    if (midEnd > midStart) {
      final midMarks = {...m.marks};
      if (allHave) {
        midMarks.remove(mark);
      } else {
        midMarks.add(mark);
      }
      final midHref = mark == 'link' ? (allHave ? null : (href ?? m.href)) : m.href;
      if (midMarks.isNotEmpty) {
        next.add(InlineSpanMark(start: midStart, end: midEnd, marks: midMarks, href: midHref));
      }
    }
  }
  if (!allHave) {
    next.add(InlineSpanMark(
      start: start,
      end: end,
      marks: {mark},
      href: mark == 'link' ? href : null,
    ));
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
    ..sort((a, b) => a.start.compareTo(b.start));
  // Do not merge different href/marks; split is fine for rendering.
  return clean;
}

Set<String> marksAt(List<InlineSpanMark> marks, int offset) {
  final out = <String>{};
  for (final m in marks) {
    if (offset >= m.start && offset < m.end) out.addAll(m.marks);
  }
  return out;
}
