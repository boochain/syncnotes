import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../platform/support.dart';
import 'blob_store.dart';

Future<BlobStore> openDefaultBlobStore() async {
  if (inFlutterTest || Platform.environment['FLUTTER_TEST'] == 'true') {
    final dir = Directory.systemTemp.createTempSync('syncnotes9-files-');
    return DiskBlobStore(dir);
  }
  Directory dir;
  try {
    final support = await getApplicationSupportDirectory();
    dir = Directory('${support.path}/blobs');
  } catch (_) {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    dir = Directory('$home/.local/share/syncnotes-9-client/blobs');
  }
  return DiskBlobStore(dir);
}

class DiskBlobStore implements BlobStore {
  DiskBlobStore(this.root);

  final Directory root;

  File _file(String id) {
    if (!_safe(id)) throw ArgumentError('blob id 无效');
    return File('${root.path}/$id');
  }

  bool _safe(String id) =>
      id.isNotEmpty &&
      id.length <= 80 &&
      !id.contains('/') &&
      !id.contains('\\') &&
      !id.contains('..');

  @override
  Future<int?> stage({
    required String id,
    String? path,
    List<int>? bytes,
    bool moveSource = false,
  }) async {
    await root.create(recursive: true);
    if (bytes != null) {
      await _file(id).writeAsBytes(bytes, flush: true);
      return bytes.length;
    }
    if (path == null || path.isEmpty) return null;
    final source = File(path);
    if (!await source.exists()) return null;
    final length = await source.length();
    final target = _file(id);
    if (moveSource) {
      try {
        await source.rename(target.path);
        return length;
      } catch (_) {
        // Cross-filesystem move: fall back to copy + cleanup.
      }
    }
    await source.copy(target.path);
    if (moveSource) {
      try {
        await source.delete();
      } catch (_) {}
    }
    return length;
  }

  @override
  Future<int?> stageStream({
    required String id,
    required Stream<List<int>> stream,
    int? maxBytes,
  }) async {
    await root.create(recursive: true);
    final target = _file(id);
    final sink = target.openWrite();
    var total = 0;
    try {
      await for (final chunk in stream) {
        total += chunk.length;
        if (maxBytes != null && total > maxBytes) {
          throw StateError('文件超过 4 GB 上限');
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      return total;
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      if (await target.exists()) {
        await target.delete();
      }
      rethrow;
    }
  }

  @override
  Future<List<int>> readRange(String id, int start, int endExclusive) async {
    final file = _file(id);
    final raf = await file.open();
    try {
      await raf.setPosition(start);
      final n = endExclusive - start;
      if (n <= 0) return const [];
      return await raf.read(n);
    } finally {
      await raf.close();
    }
  }

  @override
  Future<void> writeAt(String id, int offset, List<int> bytes) async {
    if (offset < 0) throw ArgumentError.value(offset, 'offset');
    await root.create(recursive: true);
    final file = _file(id);
    // Seek and write in place. Reading the whole file back to patch one
    // range made every resumed chunk of a large download cost O(file size).
    final raf = await file.open(mode: FileMode.append);
    try {
      await raf.setPosition(offset);
      await raf.writeFrom(bytes);
      await raf.flush();
    } finally {
      await raf.close();
    }
  }

  @override
  Future<int> lengthOf(String id) async {
    final file = _file(id);
    if (!await file.exists()) return 0;
    return file.length();
  }

  @override
  bool hasComplete(String id, int size) {
    final file = _file(id);
    return file.existsSync() && file.lengthSync() == size;
  }

  @override
  Future<void> delete(String id) async {
    final file = _file(id);
    if (await file.exists()) await file.delete();
  }

  @override
  String? filesystemPath(String id) {
    final file = _file(id);
    return file.existsSync() ? file.path : null;
  }
}
