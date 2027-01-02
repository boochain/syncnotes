import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'file_pick.dart';
import 'open_path.dart';
import 'save_file.dart';

final _winReservedFileNames = RegExp(
  r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)',
  caseSensitive: false,
);

String sanitizeFileName(String name) {
  var cleaned = name
      .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), '_')
      .trim()
      .replaceAll(RegExp(r'^\.+'), '')
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (cleaned.isEmpty) return 'file';
  if (_winReservedFileNames.hasMatch(cleaned)) cleaned = '_$cleaned';
  return cleaned;
}

bool get isDesktopNative =>
    !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

Future<String?> pickDesktopSavePath({
  required String suggestedName,
  required XTypeGroup typeGroup,
}) async {
  if (!isDesktopNative || SaveFileHook.debugSave != null) return null;
  final safeName = sanitizeFileName(suggestedName);
  final safeGroup = buildPlatformSafeTypeGroup(
    label: typeGroup.label ?? 'All files',
    extensions: typeGroup.extensions,
    mimeTypes: typeGroup.mimeTypes,
    suggestedFileName: safeName,
  );
  final location = await getSaveLocation(
    suggestedName: safeName,
    acceptedTypeGroups: [safeGroup],
  );
  return location?.path;
}

Future<Directory> _resolveDownloadsDir() async {
  try {
    final d = await getDownloadsDirectory();
    if (d != null) return d;
  } catch (_) {}
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    return Directory('$home${Platform.pathSeparator}Downloads');
  }
  return getTemporaryDirectory();
}

File _uniqueFileIn(Directory dir, String fileName) {
  final safe = sanitizeFileName(fileName);
  final dot = safe.lastIndexOf('.');
  final stem = dot > 0 ? safe.substring(0, dot) : safe;
  final ext = dot > 0 ? safe.substring(dot) : '';
  var candidate = File('${dir.path}${Platform.pathSeparator}$safe');
  if (!candidate.existsSync()) return candidate;
  for (var n = 1; n < 10000; n++) {
    candidate = File('${dir.path}${Platform.pathSeparator}$stem ($n)$ext');
    if (!candidate.existsSync()) return candidate;
  }
  return File('${dir.path}${Platform.pathSeparator}${stem}_${DateTime.now().millisecondsSinceEpoch}$ext');
}

/// Zero-OOM disk save: copies [sourcePath] straight to the OS destination
/// without loading multi-hundred-MB files into Dart heap memory.
Future<SavedFileLocation?> saveDiskFileImpl({
  required String sourcePath,
  required String suggestedName,
  required String mimeType,
  required XTypeGroup typeGroup,
  bool directToDownloads = false,
  String? preselectedPath,
}) async {
  final hook = SaveFileHook.debugSave;
  final safeName = sanitizeFileName(suggestedName);
  if (hook != null) {
    final bytes = await File(sourcePath).readAsBytes();
    final res = await hook(suggestedName, bytes, mimeType);
    if (res == null) return null;
    return SavedFileLocation(display: res, path: res, canReveal: isDesktopNative);
  }
  final src = File(sourcePath);
  if (!await src.exists()) return null;

  if (Platform.isAndroid) {
    if (directToDownloads) {
      final saved = await saveToAndroidDownloads(
        sourcePath: sourcePath,
        fileName: safeName,
        mimeType: mimeType,
      );
      if (saved != null) {
        return SavedFileLocation(display: saved, path: sourcePath, canReveal: false);
      }
    }
    final dir = await getTemporaryDirectory();
    final tmpPath = '${dir.path}${Platform.pathSeparator}$safeName';
    if (tmpPath != sourcePath) await src.copy(tmpPath);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(tmpPath, mimeType: mimeType, name: safeName)], fileNameOverrides: [safeName]),
    );
    return SavedFileLocation(display: '系统分享面板（$safeName）', path: tmpPath, canReveal: false);
  }

  if (Platform.isIOS) {
    final dir = await getTemporaryDirectory();
    final tmpPath = '${dir.path}${Platform.pathSeparator}$safeName';
    if (tmpPath != sourcePath) await src.copy(tmpPath);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(tmpPath, mimeType: mimeType, name: safeName)], fileNameOverrides: [safeName]),
    );
    return SavedFileLocation(display: '系统分享面板（$safeName）', path: tmpPath, canReveal: false);
  }

  // Desktop (Windows / macOS / Linux)
  String? destPath = preselectedPath;
  if (destPath == null) {
    if (directToDownloads) {
      final dir = await _resolveDownloadsDir();
      await dir.create(recursive: true);
      destPath = _uniqueFileIn(dir, safeName).path;
    } else {
      final safeGroup = buildPlatformSafeTypeGroup(
        label: typeGroup.label ?? 'All files',
        extensions: typeGroup.extensions,
        mimeTypes: typeGroup.mimeTypes,
        suggestedFileName: safeName,
      );
      final location = await getSaveLocation(suggestedName: safeName, acceptedTypeGroups: [safeGroup]);
      if (location == null) return null;
      destPath = location.path;
    }
  }
  await File(destPath).parent.create(recursive: true);
  await src.copy(destPath);
  return SavedFileLocation(display: destPath, path: destPath, canReveal: true);
}
