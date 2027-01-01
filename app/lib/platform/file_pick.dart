import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'file_pick_stub.dart' if (dart.library.io) 'file_pick_io.dart' as impl;

/// User-facing error when native file selection fails.
class FilePickException implements Exception {
  FilePickException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Platform-safe file pick result.
///
/// On Android, [path] points to a background-streamed file in `cacheDir/picked`
/// produced by `MainActivity`'s `syncnotes/picker` channel (bypassing
/// `file_selector_android`'s main-thread `new byte[size]` OOM and double-reply
/// `IllegalStateException` crash). Set [temporaryCopy] = true so staging can
/// move or delete it immediately after persisting into `BlobStore`.
class PickedFile {
  const PickedFile({
    required this.name,
    this.path,
    this.xfile,
    this.size,
    this.mime,
    this.temporaryCopy = false,
  });

  final String name;
  final String? path;
  final XFile? xfile;
  final int? size;
  final String? mime;
  final bool temporaryCopy;

  Future<int> length() => impl.pickedFileLength(this);

  Future<Uint8List> readAsBytes() => impl.pickedFileBytes(this);

  Stream<List<int>>? openRead() => impl.pickedFileStream(this);

  Future<void> cleanupTemporary() => impl.cleanupPickedFile(this);

  /// Persists a temporary picked copy (e.g. Android `cacheDir/picked`) into
  /// app support storage so long-lived references such as wallpaper survive
  /// cache eviction. Returns the durable path (or [path] as-is on Desktop).
  Future<String?> persistForApp(String subdir) => impl.persistPickedFile(this, subdir);
}

/// Builds a [XTypeGroup] safe across Windows (`file_selector_windows` throws
/// `ArgumentError` if `mimeTypes` is set without `extensions`), Android, macOS,
/// Linux, and Web.
XTypeGroup buildPlatformSafeTypeGroup({
  required String label,
  List<String>? extensions,
  List<String>? mimeTypes,
  String? suggestedFileName,
}) => impl.buildPlatformSafeTypeGroupImpl(
  label: label,
  extensions: extensions,
  mimeTypes: mimeTypes,
  suggestedFileName: suggestedFileName,
);

/// Picks one or more files safely across Android, Windows, Linux, macOS, and Web.
Future<List<PickedFile>> pickPlatformFiles({
  bool allowMultiple = true,
  List<XTypeGroup> acceptedTypeGroups = const [],
}) => impl.pickPlatformFilesImpl(
  allowMultiple: allowMultiple,
  acceptedTypeGroups: acceptedTypeGroups,
);

/// Picks a single file safely across all platforms.
Future<PickedFile?> pickSinglePlatformFile({
  List<XTypeGroup> acceptedTypeGroups = const [],
}) async {
  final list = await pickPlatformFiles(
    allowMultiple: false,
    acceptedTypeGroups: acceptedTypeGroups,
  );
  return list.isEmpty ? null : list.first;
}
