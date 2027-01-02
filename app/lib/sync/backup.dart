import 'dart:convert';

import 'package:archive/archive.dart';

import 'models.dart';

const backupFormat = 'syncnotes-backup-9';
const backupFormatVersion = 1;
const backupPackDir = 'syncnotes-backup-9';

class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class BackupManifest {
  BackupManifest({
    required this.format,
    required this.formatVersion,
    required this.protocol,
    required this.exportedAt,
    this.userId,
    this.username,
    this.source,
    this.itemCount = 0,
    this.note,
  });

  final String format;
  final int formatVersion;
  final String protocol;
  final int exportedAt;
  final String? userId;
  final String? username;
  final String? source;
  final int itemCount;
  final String? note;

  factory BackupManifest.fromJson(Map<String, dynamic> j) => BackupManifest(
        format: (j['format'] ?? '') as String,
        formatVersion: (j['format_version'] as num?)?.toInt() ?? 0,
        protocol: (j['protocol'] ?? '') as String,
        exportedAt: (j['exported_at'] as num?)?.toInt() ?? 0,
        userId: j['user_id'] as String?,
        username: j['username'] as String?,
        source: j['source'] as String?,
        itemCount: (j['item_count'] as num?)?.toInt() ?? 0,
        note: j['note'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'format': format,
        'format_version': formatVersion,
        'protocol': protocol,
        'exported_at': exportedAt,
        'user_id': userId,
        'username': username,
        'source': source,
        'item_count': itemCount,
        if (note != null) 'note': note,
      };
}

class BackupPack {
  BackupPack({
    required this.manifest,
    required this.items,
    this.reads = const [],
    this.outbox = const [],
    this.files = const {},
    this.filesNote = 'files/{blob_id} 是附件原文（不加密）。文件名、MIME 与大小在 items.json。没有附件时这里只有本说明。\n',
  });

  final BackupManifest manifest;
  final List<Item> items;
  final List<dynamic> reads;
  final List<Change> outbox;
  final Map<String, List<int>> files;
  final String filesNote;

  static BackupPack build({
    required List<Item> items,
    List<Change> outbox = const [],
    String? userId,
    String? username,
    required String source,
    int? now,
    Map<String, List<int>> files = const {},
  }) {
    return BackupPack(
      manifest: BackupManifest(
        format: backupFormat,
        formatVersion: backupFormatVersion,
        protocol: 'syncnotes-9',
        exportedAt: now ?? DateTime.now().millisecondsSinceEpoch,
        userId: userId,
        username: username,
        source: source,
        itemCount: items.length,
        note: files.isEmpty ? '本备份没有附件字节。' : '含 ${files.length} 个附件。',
      ),
      items: List.of(items),
      outbox: List.of(outbox),
      files: Map.of(files),
    );
  }
}

String suggestedBackupName(String? username) {
  final who = (username == null || username.isEmpty) ? 'account' : username;
  return '$backupFormat-$who.zip';
}

List<int> encodeBackupZip(BackupPack pack) {
  final archive = Archive();
  void add(String name, List<int> bytes) {
    archive.addFile(ArchiveFile('$backupPackDir/$name', bytes.length, bytes));
  }

  add('manifest.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(pack.manifest.toJson())));
  add('items.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(pack.items.map((i) => i.toJson()).toList())));
  add('reads.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(pack.reads)));
  add('outbox.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(pack.outbox.map((c) => c.toJson()).toList())));
  add('files/README.txt', utf8.encode(pack.filesNote));
  for (final entry in pack.files.entries) {
    if (_safeBlobId(entry.key)) add('files/${entry.key}', entry.value);
  }
  return ZipEncoder().encode(archive);
}

bool _safeBlobId(String id) =>
    id.isNotEmpty && id.length <= 80 && RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id);

BackupPack decodeBackupZip(List<int> bytes) {
  late Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw BackupException('不是有效的备份压缩包（需要 $backupFormat）');
  }
  final normalized = <String, ArchiveFile>{
    for (final f in archive.files) f.name.replaceAll('\\', '/'): f,
  };
  final manifestName = normalized.keys.cast<String?>().firstWhere(
        (n) => n == 'manifest.json' || (n?.endsWith('/manifest.json') ?? false),
        orElse: () => null,
      );
  if (manifestName == null) {
    throw BackupException('备份缺少 manifest.json');
  }
  final prefix = manifestName.substring(0, manifestName.length - 'manifest.json'.length);
  final manifest = BackupManifest.fromJson(_jsonMap(_fileBytesFromMap(normalized, manifestName)));
  if (manifest.format != backupFormat) {
    throw BackupException('不支持的备份格式 ${manifest.format}（需要 $backupFormat）');
  }
  final itemsRaw = _jsonList(_fileBytesFromMap(normalized, '${prefix}items.json'));
  final items = [
    for (final e in itemsRaw)
      if (e is Map) Item.fromJson(Map<String, dynamic>.from(e)),
  ];
  final reads = _optionalListFromMap(normalized, '${prefix}reads.json');
  final outboxRaw = _optionalListFromMap(normalized, '${prefix}outbox.json');
  final outbox = [
    for (final e in outboxRaw)
      if (e is Map) Change.fromJson(Map<String, dynamic>.from(e)),
  ];
  final filesNote = _optionalStringFromMap(normalized, '${prefix}files/README.txt');
  final files = <String, List<int>>{};
  for (final entry in normalized.entries) {
    final name = entry.key;
    final marker = '${prefix}files/';
    if (!name.startsWith(marker)) continue;
    final rest = name.substring(marker.length);
    if (rest == 'README.txt' || rest.contains('/') || !_safeBlobId(rest)) continue;
    files[rest] = List<int>.from(entry.value.content);
  }
  return BackupPack(
    manifest: manifest,
    items: items,
    reads: reads,
    outbox: outbox,
    files: files,
    filesNote: filesNote ?? '',
  );
}

/// Prefer the server pack, then overlay any still-pending local mutations
/// and locally known items that the server snapshot does not yet contain.
BackupPack overlayLocal({
  required BackupPack server,
  required List<Item> localItems,
  required List<Change> outbox,
  Map<String, List<int>> localFiles = const {},
}) {
  final byId = {for (final item in server.items) item.id: item};
  for (final item in localItems) {
    final existing = byId[item.id];
    if (existing == null || item.pending || item.revision > existing.revision) {
      byId[item.id] = item;
    }
  }
  final items = byId.values.toList();
  return BackupPack(
    manifest: BackupManifest(
      format: backupFormat,
      formatVersion: backupFormatVersion,
      protocol: 'syncnotes-9',
      exportedAt: DateTime.now().millisecondsSinceEpoch,
      userId: server.manifest.userId,
      username: server.manifest.username,
      source: 'client',
      itemCount: items.length,
      note: server.manifest.note,
    ),
    items: items,
    reads: server.reads,
    outbox: List.of(outbox),
    files: {...server.files, ...localFiles},
    filesNote: server.filesNote,
  );
}

/// Manifest `format` of a zip, or null when it is not a SyncNotes backup.
String? zipManifestFormat(List<int> bytes) {
  try {
    final archive = ZipDecoder().decodeBytes(bytes);
    final hit = archive.files.cast<ArchiveFile?>().firstWhere(
          (f) {
            final n = f?.name.replaceAll('\\', '/');
            return n == 'manifest.json' || (n?.endsWith('/manifest.json') ?? false);
          },
          orElse: () => null,
        );
    final raw = hit?.content;
    if (raw == null) return null;
    final decoded = jsonDecode(utf8.decode(raw as List<int>));
    if (decoded is Map) return decoded['format'] as String?;
  } catch (_) {}
  return null;
}

Map<String, dynamic> _jsonMap(List<int> bytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {
    throw BackupException('备份清单内容已损坏');
  }
  throw BackupException('备份清单格式不正确');
}

List<dynamic> _jsonList(List<int> bytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is List) return decoded;
  } catch (_) {
    throw BackupException('备份 items.json 内容已损坏');
  }
  throw BackupException('备份 items.json 格式不正确');
}

List<int> _fileBytesFromMap(Map<String, ArchiveFile> files, String name) {
  final file = files[name];
  if (file == null) {
    throw BackupException('备份缺少 $name');
  }
  return file.content as List<int>;
}

List<dynamic> _optionalListFromMap(Map<String, ArchiveFile> files, String name) {
  final file = files[name];
  if (file == null) return const [];
  try {
    final decoded = jsonDecode(utf8.decode(file.content as List<int>));
    return decoded is List ? decoded : const [];
  } catch (_) {
    return const [];
  }
}

String? _optionalStringFromMap(Map<String, ArchiveFile> files, String name) {
  final file = files[name];
  if (file == null) return null;
  return utf8.decode(file.content as List<int>, allowMalformed: true);
}

List<Item> selectTrashItems({required Iterable<Item> items, String query = ''}) {
  final q = query.trim().toLowerCase();
  final list = items
      .where((i) => i.lifecycle == Lifecycle.trashed && i.type != 'profile' && i.type != 'block')
      .toList();
  final filtered = q.isEmpty
      ? list
      : list.where((i) {
          final title = i.title.toLowerCase();
          final body = (i.payload['body'] ?? i.payload['text'] ?? '').toString().toLowerCase();
          final file = (i.payload['filename'] ?? i.payload['name'] ?? '').toString().toLowerCase();
          final type = i.type.toLowerCase();
          return title.contains(q) ||
              body.contains(q) ||
              file.contains(q) ||
              type.contains(q) ||
              i.id.toLowerCase().contains(q);
        }).toList();
  filtered.sort((a, b) {
    final at = a.updatedAt != 0 ? a.updatedAt : a.createdAt;
    final bt = b.updatedAt != 0 ? b.updatedAt : b.createdAt;
    return bt.compareTo(at);
  });
  return filtered;
}
