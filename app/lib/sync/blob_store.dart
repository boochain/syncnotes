import 'dart:typed_data';

/// Local copy of a blob. Paths stay on this device and are not synced.
abstract class BlobStore {
  /// Copy (or move when [moveSource] is true) [path] or [bytes] into the store.
  /// Returns the byte length, or null when the source path is missing and no
  /// bytes were given.
  Future<int?> stage({
    required String id,
    String? path,
    List<int>? bytes,
    bool moveSource = false,
  });

  /// Stream chunks directly into the store without loading the full file into
  /// memory (essential for Android `content://` URIs and large files).
  Future<int?> stageStream({
    required String id,
    required Stream<List<int>> stream,
    int? maxBytes,
  });

  Future<List<int>> readRange(String id, int start, int endExclusive);

  Future<void> writeAt(String id, int offset, List<int> bytes);

  Future<int> lengthOf(String id);

  bool hasComplete(String id, int size);

  Future<void> delete(String id);

  /// Absolute path for a system handler. Null when the platform has no files.
  String? filesystemPath(String id);
}

class MemoryBlobStore implements BlobStore {
  final Map<String, Uint8List> _files = {};

  @override
  Future<int?> stage({
    required String id,
    String? path,
    List<int>? bytes,
    bool moveSource = false,
  }) async {
    if (bytes == null) return null;
    _files[id] = Uint8List.fromList(bytes);
    return bytes.length;
  }

  @override
  Future<int?> stageStream({
    required String id,
    required Stream<List<int>> stream,
    int? maxBytes,
  }) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in stream) {
      total += chunk.length;
      if (maxBytes != null && total > maxBytes) {
        throw StateError('文件超过 4 GB 上限');
      }
      builder.add(chunk);
    }
    final data = builder.takeBytes();
    _files[id] = data;
    return data.length;
  }

  @override
  Future<List<int>> readRange(String id, int start, int endExclusive) async {
    final data = _files[id];
    if (data == null) throw StateError('本地没有这个文件');
    final from = start.clamp(0, data.length);
    final to = endExclusive.clamp(from, data.length);
    return data.sublist(from, to);
  }

  @override
  Future<void> writeAt(String id, int offset, List<int> bytes) async {
    final existing = _files[id];
    final need = offset + bytes.length;
    final next = Uint8List(existing == null ? need : (existing.length > need ? existing.length : need));
    if (existing != null) next.setRange(0, existing.length, existing);
    next.setRange(offset, offset + bytes.length, bytes);
    _files[id] = next;
  }

  @override
  Future<int> lengthOf(String id) async => _files[id]?.length ?? 0;

  @override
  bool hasComplete(String id, int size) => _files[id]?.length == size;

  @override
  Future<void> delete(String id) async {
    _files.remove(id);
  }

  @override
  String? filesystemPath(String id) => null;
}
