import '../sync/models.dart';

/// True when a block item is part of [pageId]'s tree (exported for tests).
Set<String> blockIdsBelongingTo(String pageId, Map<String, Item> items) {
    final ids = <String>{};
    var changed = true;
    while (changed) {
      changed = false;
      for (final item in items.values) {
        if (item.type != 'block' || item.lifecycle != Lifecycle.active) continue;
        if (ids.contains(item.id)) continue;
        final parent = item.parentId;
        if (parent == pageId || (parent != null && ids.contains(parent))) {
          ids.add(item.id);
          changed = true;
        }
      }
    }
    return ids;
  }
