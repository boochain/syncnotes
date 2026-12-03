import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Local item cache + offline outbox, keyed per user+server.
class LocalStore {
  LocalStore(this.prefs, {required this.namespace});

  final SharedPreferences prefs;
  final String namespace;

  String get _itemsKey => 'syncnotes9.$namespace.items';
  String get _outboxKey => 'syncnotes9.$namespace.outbox';
  String get _cursorKey => 'syncnotes9.$namespace.cursor';

  Map<String, Item> loadItems() {
    final raw = prefs.getString(_itemsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final list = jsonDecode(raw) as List;
      final out = <String, Item>{};
      for (final e in list) {
        if (e is Map) {
          final item = Item.fromJson(Map<String, dynamic>.from(e));
          out[item.id] = item;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  List<Change> loadOutbox() {
    final raw = prefs.getString(_outboxKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return [
        for (final e in list)
          if (e is Map) Change.fromJson(Map<String, dynamic>.from(e)),
      ];
    } catch (_) {
      return [];
    }
  }

  String? loadCursor() => prefs.getString(_cursorKey);

  Future<void> save({
    required Map<String, Item> items,
    required List<Change> outbox,
    String? cursor,
  }) async {
    await prefs.setString(
      _itemsKey,
      jsonEncode(items.values.map((i) => i.toJson()).toList()),
    );
    await prefs.setString(
      _outboxKey,
      jsonEncode(outbox.map((c) => c.toJson()).toList()),
    );
    if (cursor != null) {
      await prefs.setString(_cursorKey, cursor);
    }
  }

  Future<void> clear() async {
    await prefs.remove(_itemsKey);
    await prefs.remove(_outboxKey);
    await prefs.remove(_cursorKey);
  }

  static String namespaceFor({required String serverUrl, required String userId}) =>
      '${Uri.encodeComponent(serverUrl)}.$userId';
}
