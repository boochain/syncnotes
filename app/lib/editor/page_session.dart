import 'dart:async';

import 'package:flutter/foundation.dart';

import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import 'block.dart';
import 'document.dart';

/// Loads a page and its blocks from [SyncController], and flushes edits
/// through the syncnotes-9 queue.
class PageSession extends ChangeNotifier {
  PageSession({required this.sync, required this.pageId});

  final SyncController sync;
  final String pageId;
  late EditorDocument doc;
  final _dirty = <String>{};
  /// Image references the user removed here; do not copy them back from the
  /// item until the removal has been saved.
  final _imageCleared = <String>{};
  bool _pageDirty = false;
  final _removed = <String>{};
  Timer? _debounce;
  bool _closed = false;
  bool _flushAgain = false;
  bool saving = false;
  String? lastError;

  static bool isPageLike(Item item) => isNoteType(item.type);

  Future<void> load() async {
    final page = sync.items[pageId];
    if (page == null) throw StateError('找不到页面');
    final blockItems = <(String, String?, int, Map<String, dynamic>)>[];
    final belonging = _blockIdsBelongingTo(pageId, sync.items);
    for (final item in sync.items.values) {
      if (item.type != 'block') continue;
      if (!belonging.contains(item.id)) continue;
      blockItems.add((item.id, item.parentId, item.revision, item.payload));
    }
    doc = EditorDocument.fromItems(
      pageId: pageId,
      pageType: page.type,
      pagePayload: page.payload,
      blockItems: blockItems,
    );
    // New empty paragraph (or migrated body) may not exist on the server yet.
    for (final block in doc.blocks) {
      if (sync.items[block.id] == null) _dirty.add(block.id);
    }
    if (blockItems.isEmpty) _pageDirty = true;
    if (!_listening) {
      sync.addListener(_onSyncChanged);
      _listening = true;
    }
    _refreshImageBlobs();
    _lastUpload = _uploadSignature();
    notifyListeners();
    if (_dirty.isNotEmpty || _pageDirty) {
      await flush();
    }
  }

  static Set<String> _blockIdsBelongingTo(String pageId, Map<String, Item> items) {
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

  void markPageDirty() {
    _pageDirty = true;
    scheduleFlush();
    notifyListeners();
  }

  void markBlockDirty(String id) {
    _dirty.add(id);
    scheduleFlush();
  }

  void markRemoved(String id) {
    _removed.add(id);
    _dirty.remove(id);
    scheduleFlush();
  }

  void scheduleFlush() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _debounce?.cancel();
    if (_closed) return;
    if (saving) {
      _flushAgain = true;
      return;
    }
    saving = true;
    lastError = null;
    notifyListeners();
    try {
      final page = sync.items[pageId];
      if (page != null && _pageDirty) {
        await sync.enqueueUpdate(
          pageId,
          payload: {
            'title': doc.title,
            'text': doc.title.isNotEmpty ? doc.title : doc.plainExcerpt(),
            'icon': doc.icon,
            'cover_color': doc.coverColor,
            'body': doc.plainExcerpt(),
          },
          flush: false,
        );
        _pageDirty = false;
      }
      final removed = _removed.toList();
      _removed.clear();
      for (var i = 0; i < removed.length; i++) {
        final id = removed[i];
        if (sync.items[id] != null) {
          await sync.enqueueUpdate(id, lifecycle: Lifecycle.trashed, flush: false);
        }
      }
      final dirty = _dirty.toList();
      _dirty.clear();
      for (final id in dirty) {
        final block = doc.byId(id);
        if (block == null) continue;
        final parentId = block.parentBlockId ?? pageId;
        final existing = sync.items[id];
        final payload = block.toPayload();
        if (block.type == BlockType.image && block.imageBlobId == null && existing != null) {
          // Removed images: drop the stored reference explicitly, because the
          // save merges into the item and would otherwise keep the old one.
          for (final key in const ['blob_id', 'size', 'mime', 'filename']) {
            if (existing.payload.containsKey(key)) payload.remove(key);
          }
        }
        if (existing == null) {
          payload.removeWhere((_, v) => v == null);
          await sync.enqueueRecord(
            id: block.id,
            type: 'block',
            parentId: parentId,
            payload: payload,
            flush: false,
          );
        } else {
          await sync.enqueueUpdate(
            id,
            payload: payload,
            mergePayload: false,
            parentId: parentId,
            flush: false,
          );
          block.revision = sync.items[id]?.revision ?? block.revision;
        }
      }
      // If we created blocks with enqueueRecord, ids diverged. Use a dedicated API.
      await sync.syncNow();
    } catch (e) {
      lastError = e.toString();
    } finally {
      saving = false;
      notifyListeners();
      if (_flushAgain && !_closed) {
        _flushAgain = false;
        unawaited(flush());
      }
    }
  }

  String? _lastUpload;
  bool _listening = false;

  void clearImageBlob(String blockId) {
    final block = doc.byId(blockId);
    if (block == null) return;
    block.setImageBlob(null);
    _imageCleared.add(blockId);
    _dirty.add(blockId);
    scheduleFlush();
    notifyListeners();
  }

  String? imageBlobOf(String blockId) => doc.byId(blockId)?.imageBlobId;

  /// Store [bytes] as an attachment and point the image block at it. The
  /// upload is queued like a file, so it survives a restart and resumes.
  Future<bool> attachImageBytes(String blockId, List<int> bytes, {required String name, String? mime}) async {
    final block = doc.byId(blockId);
    if (block == null || _closed) return false;
    _imageCleared.remove(blockId);
    if (sync.items[blockId] == null) _dirty.add(blockId);
    await flush();
    if (sync.items[blockId] == null) return false;
    final ok = await sync.attachBlobToItem(itemId: blockId, bytes: bytes, name: name, mime: mime);
    if (!ok) return false;
    final item = sync.items[blockId];
    final blobId = item?.payload['blob_id'];
    if (blobId is String) {
      block.setImageBlob(blobId, size: (item?.payload['size'] as num?)?.toInt() ?? bytes.length, mime: mime, name: name);
    }
    _lastUpload = _uploadSignature();
    notifyListeners();
    return true;
  }

  Future<Uint8List?> imageBytes(String blockId) {
    final blobId = imageBlobOf(blockId);
    if (blobId == null) return Future.value(null);
    return sync.blobBytes(blobId);
  }

  /// An upload finished (or another device attached one): copy the item's
  /// blob reference into the in-memory block.
  void _refreshImageBlobs() {
    for (final block in doc.blocks) {
      if (block.type != BlockType.image || _dirty.contains(block.id)) continue;
      final payload = sync.items[block.id]?.payload;
      final blobId = payload?['blob_id'];
      if (_imageCleared.contains(block.id) && !(blobId is String && blobId.isNotEmpty)) {
        _imageCleared.remove(block.id);
      }
      if (_imageCleared.contains(block.id)) continue;
      if (blobId is String && blobId.isNotEmpty && blobId != block.imageBlobId) {
        block.setImageBlob(blobId,
            size: (payload?['size'] as num?)?.toInt() ?? 0,
            mime: payload?['mime'] as String?,
            name: payload?['filename'] as String?);
      }
    }
  }

  String _uploadSignature() => [
        for (final b in doc.blocks)
          if (b.imageBlobId != null) '${b.id}:${b.imageBlobId}',
      ].join(',');

  void _onSyncChanged() {
    if (_closed) return;
    _refreshImageBlobs();
    final sig = _uploadSignature();
    if (sig != _lastUpload) {
      _lastUpload = sig;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_listening) {
      sync.removeListener(_onSyncChanged);
      _listening = false;
    }
    _debounce?.cancel();
    super.dispose();
  }

  Future<Item> createChildPage({required String blockId, String title = '未命名页面'}) async {
    final page = await sync.createNote(title: title, parentId: pageId);
    final block = doc.byId(blockId);
    if (block != null) {
      block.type = BlockType.childPage;
      block.wireType = null;
      block.childPageId = page.id;
      block.text = '';
      block.spans = [];
      _dirty.add(blockId);
    }
    return page;
  }

  Future<void> close() async {
    _debounce?.cancel();
    await flush();
    var guard = 0;
    while (guard++ < 5 && (_dirty.isNotEmpty || _pageDirty || _removed.isNotEmpty)) {
      await flush();
    }
    _closed = true;
    if (_listening) {
      sync.removeListener(_onSyncChanged);
      _listening = false;
    }
  }
}

/// True when a block item is part of [pageId]'s tree (exported for tests).
Set<String> blockIdsBelongingTo(String pageId, Map<String, Item> items) =>
    PageSession._blockIdsBelongingTo(pageId, items);
