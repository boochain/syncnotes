import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'open_path_hook.dart';
import 'support.dart';

final _winReservedNames = RegExp(
  r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)',
  caseSensitive: false,
);

String sanitizeOpenFileName(String raw) {
  var cleaned = raw
      .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), '_')
      .trim()
      .replaceAll(RegExp(r'^\.+'), '')
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (cleaned.isEmpty) return 'file';
  if (_winReservedNames.hasMatch(cleaned)) cleaned = '_$cleaned';
  return cleaned;
}

/// Copies a content-addressed blob file (`blobs/<uuid>`) to a cache file with
/// the real original filename & extension so Windows/macOS/Linux/Android pick
/// the right native application instead of failing on an extensionless UUID.
Future<String> prepareNamedOpenCopy({
  required String sourcePath,
  required String blobId,
  required String fileName,
}) async {
  try {
    final src = File(sourcePath);
    if (!await src.exists()) return sourcePath;
    Directory base;
    try {
      base = await getTemporaryDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final shortId = blobId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final bucket = shortId.length > 12 ? shortId.substring(0, 12) : (shortId.isEmpty ? 'blob' : shortId);
    final dir = Directory('${base.path}${Platform.pathSeparator}syncnotes-open${Platform.pathSeparator}$bucket');
    await dir.create(recursive: true);
    final safe = sanitizeOpenFileName(fileName);
    final dest = File('${dir.path}${Platform.pathSeparator}$safe');
    final srcStat = await src.stat();
    if (await dest.exists()) {
      final dstStat = await dest.stat();
      if (dstStat.size == srcStat.size && !dstStat.modified.isBefore(srcStat.modified)) {
        return dest.path;
      }
    }
    await src.copy(dest.path);
    return dest.path;
  } catch (_) {
    return sourcePath;
  }
}

Future<bool> openLocalPath(String path, {String? mime}) async {
  final hook = OpenPathHook.debugOpen;
  if (hook != null) return hook(path, mime: mime);
  if (path.isEmpty || inFlutterTest) return false;
  try {
    if (Platform.isAndroid) {
      const channel = MethodChannel('syncnotes/open');
      final ok = await channel.invokeMethod<bool>('open', {'path': path, 'mime': mime});
      return ok == true;
    }
    if (Platform.isMacOS) {
      final result = await Process.run('open', [path]);
      return result.exitCode == 0;
    }
    if (Platform.isWindows) {
      const channel = MethodChannel('syncnotes/win_shell');
      final ok = await channel.invokeMethod<bool>('openPath', {'path': path});
      return ok == true;
    }
    final result = await Process.run('xdg-open', [path]);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Opens the system file manager highlighting [path] (Desktop only).
Future<bool> revealLocalPath(String path) async {
  final hook = OpenPathHook.debugReveal;
  if (hook != null) return hook(path);
  if (path.isEmpty || inFlutterTest) return false;
  try {
    if (Platform.isWindows) {
      final winPath = path.replaceAll('/', '\\');
      await Process.start('explorer.exe', ['/select,$winPath'], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isMacOS) {
      final result = await Process.run('open', ['-R', path]);
      return result.exitCode == 0;
    }
    if (Platform.isLinux) {
      final parent = File(path).parent.path;
      final result = await Process.run('xdg-open', [parent]);
      return result.exitCode == 0;
    }
    return false;
  } catch (_) {
    return false;
  }
}

/// Streams [sourcePath] into Android's public `Download/SyncNotes/` collection
/// via MediaStore (API 29+, zero storage permissions). Returns display path or
/// null if unsupported so caller can fall back to the system share sheet.
Future<String?> saveToAndroidDownloads({
  required String sourcePath,
  required String fileName,
  required String mimeType,
}) async {
  if (!Platform.isAndroid || inFlutterTest) return null;
  try {
    const channel = MethodChannel('syncnotes/open');
    final saved = await channel.invokeMethod<String>('saveToDownloads', {
      'path': sourcePath,
      'name': sanitizeOpenFileName(fileName),
      'mime': mimeType,
    });
    return (saved != null && saved.isNotEmpty) ? saved : null;
  } catch (_) {
    return null;
  }
}
