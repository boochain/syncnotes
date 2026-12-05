import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';

/// Where a backup zip is saved or opened. Tests inject [MemoryBackupIo].
abstract class BackupIo {
  Future<String?> saveZip({required String suggestedName, required List<int> bytes});
  Future<({String name, List<int> bytes})?> pickZip();
}

class MemoryBackupIo implements BackupIo {
  MemoryBackupIo({this.nextPick, this.savePath = 'memory/backup.zip'});

  ({String name, List<int> bytes})? nextPick;
  String? savePath;
  List<int>? lastSaved;
  String? lastName;
  int saves = 0;

  @override
  Future<String?> saveZip({required String suggestedName, required List<int> bytes}) async {
    if (savePath == null) return null;
    lastName = suggestedName;
    lastSaved = List<int>.from(bytes);
    saves += 1;
    return savePath;
  }

  @override
  Future<({String name, List<int> bytes})?> pickZip() async => nextPick;
}

/// File-picker backed I/O for the running app (desktop, Android, web).
class FileBackupIo implements BackupIo {
  const FileBackupIo();

  static const _zipType = XTypeGroup(
    label: 'SyncNotes 备份',
    extensions: ['zip'],
    mimeTypes: ['application/zip'],
  );

  @override
  Future<String?> saveZip({required String suggestedName, required List<int> bytes}) async {
    final location = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: const [_zipType],
    );
    if (location == null) return null;
    final file = XFile.fromData(
      Uint8List.fromList(bytes),
      name: suggestedName,
      mimeType: 'application/zip',
    );
    await file.saveTo(location.path);
    return location.path;
  }

  @override
  Future<({String name, List<int> bytes})?> pickZip() async {
    final file = await openFile(acceptedTypeGroups: const [_zipType]);
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return (name: file.name, bytes: bytes);
  }
}
