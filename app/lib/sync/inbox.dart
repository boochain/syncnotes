import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import 'models.dart';

/// Six inbox priority bands, mapped to a tint (not used as a type icon color).
enum ItemPriority { urgent, important, todo, idea, memo, standard }

ItemPriority priorityFrom(Object? raw) {
  if (raw is num) {
    return switch (raw.toInt()) {
      4 => ItemPriority.urgent,
      3 => ItemPriority.important,
      2 => ItemPriority.todo,
      1 => ItemPriority.memo,
      _ => ItemPriority.standard,
    };
  }
  final s = (raw ?? '').toString();
  return switch (s) {
    'urgent' || '4' => ItemPriority.urgent,
    'important' || 'high' || '3' => ItemPriority.important,
    'todo' || '2' => ItemPriority.todo,
    'idea' => ItemPriority.idea,
    'memo' || 'low' || '1' => ItemPriority.memo,
    _ => ItemPriority.standard,
  };
}

String priorityWire(ItemPriority p) => switch (p) {
  ItemPriority.urgent => 'urgent',
  ItemPriority.important => 'important',
  ItemPriority.todo => 'todo',
  ItemPriority.idea => 'idea',
  ItemPriority.memo => 'memo',
  ItemPriority.standard => 'default',
};

String priorityLabel(ItemPriority p) => switch (p) {
  ItemPriority.urgent => tr('紧急', 'Urgent'),
  ItemPriority.important => tr('重要', 'Important'),
  ItemPriority.todo => tr('待办', 'To-do'),
  ItemPriority.idea => tr('灵感', 'Idea'),
  ItemPriority.memo => tr('备忘', 'Memo'),
  ItemPriority.standard => tr('默认', 'Default'),
};

Color priorityColor(ItemPriority p, AppColors colors) => switch (p) {
  ItemPriority.urgent => colors.danger,
  ItemPriority.important => colors.warning,
  ItemPriority.todo => colors.accent,
  ItemPriority.idea =>
    colors.isDark ? const Color(0xFFBF5AF2) : const Color(0xFFAF52DE),
  ItemPriority.memo => colors.success,
  ItemPriority.standard => colors.text3,
};

bool isCalendarType(String type) => type == 'calendar' || type == 'event';

bool isNoteType(String type) => type == 'note' || type == 'page';

/// Pages kept as templates: hidden from the inbox list and the page tree,
/// offered under "从模板新建".
bool isTemplate(Item item) => item.payload['template'] == true;

bool isFileType(String type) => type == 'file' || type == 'folder';

String typeLabel(String type) => switch (type) {
  'message' => tr('消息', 'Message'),
  'note' => tr('笔记', 'Note'),
  'page' => tr('页面', 'Page'),
  'block' => tr('内容块', 'Block'),
  'file' => tr('文件', 'File'),
  'folder' => tr('文件夹', 'Folder'),
  'task' => tr('任务', 'Task'),
  'calendar' || 'event' => tr('日程', 'Schedule'),
  _ => type,
};

IconData typeIcon(String type) => switch (type) {
  'message' => AppIcons.message,
  'note' => AppIcons.note,
  'page' => AppIcons.page,
  'block' => AppIcons.note,
  'file' => AppIcons.file,
  'folder' => AppIcons.folder,
  'task' => AppIcons.task,
  'calendar' || 'event' => AppIcons.calendar(),
  _ => AppIcons.box,
};

extension InboxItem on Item {
  ItemPriority get priority => priorityFrom(payload['priority']);

  bool get done => payload['done'] == true;

  bool get markedUnread => payload['unread'] == true;

  String get displayTitle {
    final title = payload['title'] ?? payload['name'] ?? payload['filename'];
    if (title is String && title.trim().isNotEmpty) return title.trim();
    final text = payload['text'];
    if (text is String && text.trim().isNotEmpty) {
      final line = text.trim().split('\n').first;
      final clipped = clipGraphemes(line, 80);
      return clipped == line ? line : '$clipped…';
    }
    return tr('（无标题）', '(Untitled)');
  }

  String get bodyText {
    final body = payload['body'] ?? payload['text'] ?? '';
    return body.toString();
  }

  String? get fileName {
    final n = payload['filename'] ?? payload['name'] ?? payload['title'];
    return n is String && n.isNotEmpty ? n : null;
  }

  int? get fileSize {
    final n = payload['size'];
    if (n is num) return n.toInt();
    return int.tryParse('$n');
  }

  double? get canvasX => _coord(
    payload['canvas_x'] ??
        (payload['canvas'] is Map ? (payload['canvas'] as Map)['x'] : null),
  );

  double? get canvasY => _coord(
    payload['canvas_y'] ??
        (payload['canvas'] is Map ? (payload['canvas'] as Map)['y'] : null),
  );

  bool get isFolder => type == 'folder';
  bool get isFile => type == 'file';
  bool get isNoteLike => isNoteType(type);
  bool get isMessage => type == 'message';
}

double? _coord(Object? raw) {
  if (raw is num) return raw.toDouble();
  return null;
}

/// An item sits at the inbox root when it has no parent, or its parent is missing / not active.
bool isInboxRoot(Item item, Map<String, Item> all) {
  final pid = item.parentId;
  if (pid == null || pid.isEmpty) return true;
  final parent = all[pid];
  if (parent == null || parent.lifecycle != Lifecycle.active) return true;
  return false;
}

List<String> descendantIds(
  String id,
  Map<String, Item> all, {
  Set<Lifecycle> lifecycles = const {Lifecycle.active},
}) {
  final children = <String, List<String>>{};
  for (final item in all.values) {
    final parent = item.parentId;
    if (parent != null && parent.isNotEmpty && lifecycles.contains(item.lifecycle)) {
      children.putIfAbsent(parent, () => []).add(item.id);
    }
  }
  final out = <String>[];
  final seen = <String>{id};
  void walk(String parent) {
    for (final childId in children[parent] ?? const <String>[]) {
      if (!seen.add(childId)) continue;
      out.add(childId);
      walk(childId);
    }
  }

  walk(id);
  return out;
}

bool wouldCycle({
  required String id,
  required String? newParent,
  required Map<String, Item> all,
}) {
  if (newParent == null || newParent.isEmpty) return false;
  if (newParent == id) return true;
  var cur = newParent;
  final seen = <String>{};
  while (true) {
    if (cur == id) return true;
    if (!seen.add(cur)) return true;
    final parent = all[cur]?.parentId;
    if (parent == null || parent.isEmpty) return false;
    cur = parent;
  }
}

/// Pinned first, then unfinished, then priority (urgent → default), then older created_at first.
int compareInboxItems(Item a, Item b) {
  final pinned = (isPinned(b) ? 1 : 0).compareTo(isPinned(a) ? 1 : 0);
  if (pinned != 0) return pinned;
  final done = (a.done ? 1 : 0).compareTo(b.done ? 1 : 0);
  if (done != 0) return done;
  final p = a.priority.index.compareTo(b.priority.index);
  if (p != 0) return p;
  if (a.createdAt != b.createdAt) return a.createdAt.compareTo(b.createdAt);
  return a.id.compareTo(b.id);
}

bool matchesQuery(Item item, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  bool has(Object? v) => v != null && v.toString().toLowerCase().contains(q);
  if (has(item.displayTitle) ||
      has(item.bodyText) ||
      has(item.type) ||
      has(item.fileName)) {
    return true;
  }
  for (final entry in item.payload.entries) {
    if (entry.key == 'conflict_of' ||
        entry.key == 'canvas_x' ||
        entry.key == 'canvas_y') {
      continue;
    }
    if (has(entry.value)) return true;
  }
  return false;
}

/// Page bodies live in separate `block` items, so a page only matched on its
/// title. Walk the page's blocks (and nested blocks) for the query.
bool blockTextMatches(Item page, Map<String, Item> items, String query) {
  if (!isNoteType(page.type)) return false;
  final q = query.trim().toLowerCase();
  final children = <String, List<Item>>{};
  for (final item in items.values) {
    if (item.type != 'block' || item.lifecycle != Lifecycle.active) continue;
    final parent = item.parentId;
    if (parent != null) children.putIfAbsent(parent, () => []).add(item);
  }
  final stack = <String>[page.id];
  final seen = <String>{page.id};
  while (stack.isNotEmpty) {
    final id = stack.removeLast();
    for (final block in children[id] ?? const <Item>[]) {
      if (!seen.add(block.id)) continue;
      final text = block.payload['text'];
      if (text is String && text.toLowerCase().contains(q)) return true;
      final url = block.payload['url'];
      if (url is String && url.toLowerCase().contains(q)) return true;
      stack.add(block.id);
    }
  }
  return false;
}

/// Active inbox rows for a filter / folder / search, calendar excluded.
List<Item> selectInboxItems({
  required Map<String, Item> items,
  required bool Function(String type) kindMatches,
  String? folderId,
  String query = '',
  String? tag,
}) {
  final searching = query.trim().isNotEmpty;
  final tagKey = tag?.trim().toLowerCase();
  final list = items.values.where((item) {
    if (item.lifecycle != Lifecycle.active) return false;
    if (item.type == 'block' || item.type == 'profile' || isTemplate(item)) return false;
    if (isCalendarType(item.type)) return false;
    if (!kindMatches(item.type)) return false;
    if (tagKey != null && tagKey.isNotEmpty && !itemTags(item).any((t) => t.toLowerCase() == tagKey)) {
      return false;
    }
    if (searching) return matchesQuery(item, query) || blockTextMatches(item, items, query);
    if (folderId == null) return isInboxRoot(item, items);
    return item.parentId == folderId;
  }).toList()..sort(compareInboxItems);
  return list;
}

String formatFileSize(int? bytes) {
  if (bytes == null) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

/// Breadcrumb labels from a folder up to the inbox root (root last).
List<Item> folderAncestors(String? folderId, Map<String, Item> all) {
  final out = <Item>[];
  var id = folderId;
  final seen = <String>{};
  while (id != null && id.isNotEmpty && seen.add(id)) {
    final item = all[id];
    if (item == null) break;
    out.add(item);
    id = item.parentId;
  }
  return out.reversed.toList();
}

/// `payload.pinned` on notes, pages, folders and files.
bool isPinned(Item item) => item.payload['pinned'] == true;

/// `payload.tags`: a list of short labels, unique case-insensitively.
List<String> itemTags(Item item) {
  final raw = item.payload['tags'];
  if (raw is! List) return const [];
  final out = <String>[];
  for (final t in raw) {
    if (t is! String) continue;
    final tag = t.trim().replaceFirst(RegExp(r'^#'), '');
    if (tag.isEmpty) continue;
    if (out.any((o) => o.toLowerCase() == tag.toLowerCase())) continue;
    out.add(tag);
  }
  return out;
}

List<String> normalizeTags(Iterable<String> tags) {
  final out = <String>[];
  for (final t in tags) {
    for (final piece in t.split(RegExp(r'[,，\s]+'))) {
      final tag = piece.trim().replaceFirst(RegExp(r'^#'), '');
      if (tag.isEmpty) continue;
      if (out.any((o) => o.toLowerCase() == tag.toLowerCase())) continue;
      out.add(tag);
    }
  }
  return out;
}

/// Tags in use across the account, most used first.
List<(String, int)> allTags(Iterable<Item> items) {
  final counts = <String, int>{};
  final names = <String, String>{};
  for (final item in items) {
    if (item.lifecycle != Lifecycle.active || item.type == 'profile') continue;
    for (final tag in itemTags(item)) {
      final key = tag.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
      names.putIfAbsent(key, () => tag);
    }
  }
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : names[a]!.compareTo(names[b]!);
    });
  return [for (final k in keys) (names[k]!, counts[k]!)];
}
