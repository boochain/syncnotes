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
  Future<int?> stage({required String id, String? path, List<int>? bytes}) async {
    await root.create(recursive: true);
    if (bytes != null) {
      await _file(id).writeAsBytes(bytes, flush: true);
      return bytes.length;
    }
    if (path == null || path.isEmpty) return null;
    final source = File(path);
    if (!await source.exists()) return null;
    final length = await source.length();
    await source.copy(_file(id).path);
    return length;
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
    await root.create(recursive: true);
    final file = _file(id);
    final length = await file.exists() ? await file.length() : 0;
    if (offset == length) {
      final raf = await file.open(mode: FileMode.append);
      try {
        await raf.writeFrom(bytes);
      } finally {
        await raf.close();
      }
      return;
    }
    final existing = length == 0 ? const <int>[] : await file.readAsBytes();
    final next = List<int>.filled(offset + bytes.length > existing.length ? offset + bytes.length : existing.length, 0);
    for (var i = 0; i < existing.length && i < next.length; i++) {
      next[i] = existing[i];
    }
    for (var i = 0; i < bytes.length; i++) {
      next[offset + i] = bytes[i];
    }
    await file.writeAsBytes(next, flush: true);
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
