import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/strings.dart';
import 'file_pick.dart';
import 'support.dart';

const _androidPickerChannel = MethodChannel('syncnotes/picker');

Future<int> pickedFileLength(PickedFile file) async {
  if (file.size != null && file.size! >= 0) return file.size!;
  if (file.path != null && file.path!.isNotEmpty) {
    final f = File(file.path!);
    if (await f.exists()) return f.length();
  }
  if (file.xfile != null) return file.xfile!.length();
  return 0;
}

Future<Uint8List> pickedFileBytes(PickedFile file) async {
  if (file.path != null && file.path!.isNotEmpty) {
    final f = File(file.path!);
    if (await f.exists()) return f.readAsBytes();
  }
  if (file.xfile != null) return file.xfile!.readAsBytes();
  throw FilePickException(tr('无法读取文件「${file.name}」', 'Could not read "${file.name}"'));
}

Stream<List<int>>? pickedFileStream(PickedFile file) {
  if (file.path != null && file.path!.isNotEmpty) {
    return File(file.path!).openRead();
  }
  return file.xfile?.openRead();
}

Future<void> cleanupPickedFile(PickedFile file) async {
  if (!file.temporaryCopy || file.path == null || file.path!.isEmpty) return;
  try {
    final f = File(file.path!);
    if (await f.exists()) await f.delete();
    final parent = f.parent;
    if (await parent.exists()) {
      final entries = await parent.list().toList();
      if (entries.isEmpty) await parent.delete();
    }
  } catch (_) {}
}

Future<String?> persistPickedFile(PickedFile file, String subdir) async {
  if (file.path == null || file.path!.isEmpty) return null;
  if (!file.temporaryCopy) return file.path;
  final src = File(file.path!);
  if (!await src.exists()) return null;
  try {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}${Platform.pathSeparator}$subdir');
    await dir.create(recursive: true);
    final safe = file.name.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), '_').trim();
    final dest = File(
      '${dir.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_${safe.isEmpty ? "file" : safe}',
    );
    await src.copy(dest.path);
    await cleanupPickedFile(file);
    return dest.path;
  } catch (_) {
    return file.path;
  }
}

XTypeGroup buildPlatformSafeTypeGroupImpl({
  required String label,
  List<String>? extensions,
  List<String>? mimeTypes,
  String? suggestedFileName,
}) {
  final exts = <String>[
    if (extensions != null)
      for (final e in extensions)
        if (e.trim().isNotEmpty) e.trim().replaceFirst(RegExp(r'^\.+'), '').toLowerCase(),
  ];
  if (exts.isEmpty && suggestedFileName != null) {
    final dot = suggestedFileName.lastIndexOf('.');
    if (dot > 0 && dot < suggestedFileName.length - 1) {
      final ext = suggestedFileName.substring(dot + 1).trim().toLowerCase();
      if (RegExp(r'^[a-z0-9]{1,12}$').hasMatch(ext)) {
        exts.add(ext);
      }
    }
  }
  final mimes = <String>[
    if (mimeTypes != null)
      for (final m in mimeTypes)
        if (m.trim().isNotEmpty) m.trim(),
  ];
  if (Platform.isWindows) {
    if (exts.isEmpty) {
      return XTypeGroup(label: label);
    }
    return XTypeGroup(label: label, extensions: exts);
  }
  if (exts.isEmpty && mimes.isEmpty) {
    return XTypeGroup(label: label);
  }
  return XTypeGroup(
    label: label,
    extensions: exts.isEmpty ? null : exts,
    mimeTypes: mimes.isEmpty ? null : mimes,
  );
}

List<XTypeGroup> _normalizeGroups(List<XTypeGroup> groups) {
  if (groups.isEmpty) return const [];
  if (!Platform.isWindows) return groups;
  return [
    for (final g in groups)
      buildPlatformSafeTypeGroupImpl(
        label: g.label ?? tr('所有文件', 'All files'),
        extensions: g.extensions,
        mimeTypes: g.mimeTypes,
      ),
  ];
}

Future<List<PickedFile>> pickPlatformFilesImpl({
  bool allowMultiple = true,
  List<XTypeGroup> acceptedTypeGroups = const [],
}) async {
  try {
    if (!inFlutterTest && Platform.isAndroid) {
      final mimeTypes = <String>{};
      final extensions = <String>{};
      for (final g in acceptedTypeGroups) {
        if (g.mimeTypes != null) mimeTypes.addAll(g.mimeTypes!);
        if (g.extensions != null) extensions.addAll(g.extensions!);
      }
      final raw = await _androidPickerChannel.invokeMethod<List<dynamic>>(
        'pickFiles',
        {
          'multiple': allowMultiple,
          'mimeTypes': mimeTypes.toList(),
          'extensions': extensions.toList(),
        },
      );
      if (raw == null || raw.isEmpty) return const [];
      final out = <PickedFile>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final path = entry['path'] as String?;
        final name = (entry['name'] as String?)?.trim();
        final size = (entry['size'] as num?)?.toInt();
        final mime = entry['mime'] as String?;
        if (path == null || path.isEmpty) continue;
        out.add(
          PickedFile(
            name: (name != null && name.isNotEmpty) ? name : path.split(Platform.pathSeparator).last,
            path: path,
            size: size,
            mime: mime,
            temporaryCopy: true,
          ),
        );
      }
      return out;
    }

    final groups = _normalizeGroups(acceptedTypeGroups);
    if (allowMultiple) {
      final picked = await openFiles(acceptedTypeGroups: groups);
      return [
        for (final xf in picked)
          PickedFile(
            name: xf.name,
            path: xf.path,
            xfile: xf,
            mime: xf.mimeType,
          ),
      ];
    } else {
      final xf = await openFile(acceptedTypeGroups: groups);
      if (xf == null) return const [];
      return [
        PickedFile(
          name: xf.name,
          path: xf.path,
          xfile: xf,
          mime: xf.mimeType,
        ),
      ];
    }
  } on PlatformException catch (e) {
    final detail = e.message?.trim();
    throw FilePickException(
      (detail != null && detail.isNotEmpty)
          ? detail
          : tr('选择文件失败，请重试', 'Could not open file picker. Please try again.'),
    );
  } on FilePickException {
    rethrow;
  } catch (e) {
    throw FilePickException('${tr('选择文件失败', 'Could not select file')}: $e');
  }
}
