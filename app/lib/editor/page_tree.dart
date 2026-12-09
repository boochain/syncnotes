import '../sync/inbox.dart';
import '../sync/models.dart';

/// A row in the collapsible sidebar page tree.
class PageTreeEntry {
  const PageTreeEntry({
    required this.item,
    required this.depth,
    required this.hasChildren,
  });

  final Item item;
  final int depth;
  final bool hasChildren;
}

bool isPageItem(Item item) =>
    item.lifecycle == Lifecycle.active && (item.type == 'page' || item.type == 'note') && !isTemplate(item);

/// Child pages nest under a parent page; a page whose parent is a folder or missing sits at the root.
List<PageTreeEntry> buildPageTree(Map<String, Item> items, {required Set<String> expanded}) {
  final pages = [for (final i in items.values) if (isPageItem(i)) i];
  final byParent = <String?, List<Item>>{};
  for (final p in pages) {
    final parent = items[p.parentId ?? ''];
    final key = (parent != null && isPageItem(parent)) ? parent.id : null;
    byParent.putIfAbsent(key, () => []).add(p);
  }
  for (final list in byParent.values) {
    list.sort((a, b) {
      final t = a.displayTitle.compareTo(b.displayTitle);
      return t != 0 ? t : a.id.compareTo(b.id);
    });
  }
  final out = <PageTreeEntry>[];
  void walk(String? parent, int depth) {
    for (final p in byParent[parent] ?? const <Item>[]) {
      final kids = byParent[p.id] ?? const <Item>[];
      out.add(PageTreeEntry(item: p, depth: depth, hasChildren: kids.isNotEmpty));
      if (kids.isNotEmpty && expanded.contains(p.id)) {
        walk(p.id, depth + 1);
      }
    }
  }

  walk(null, 0);
  return out;
}

/// Ancestor pages/notes (and folders) from the root down to [id], inclusive.
List<Item> pageAncestors(String id, Map<String, Item> all) {
  final out = <Item>[];
  var cur = id;
  final seen = <String>{};
  while (seen.add(cur)) {
    final item = all[cur];
    if (item == null) break;
    out.add(item);
    final pid = item.parentId;
    if (pid == null || pid.isEmpty) break;
    cur = pid;
  }
  return out.reversed.toList();
}

List<Item> searchablePages(Map<String, Item> items) {
  final list = [for (final i in items.values) if (isPageItem(i)) i];
  list.sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
  return list;
}
