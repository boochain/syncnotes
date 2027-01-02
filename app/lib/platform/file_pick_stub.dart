import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import 'file_pick.dart';

Future<int> pickedFileLength(PickedFile file) async {
  if (file.size != null && file.size! >= 0) return file.size!;
  if (file.xfile != null) return file.xfile!.length();
  return 0;
}

Future<Uint8List> pickedFileBytes(PickedFile file) async {
  if (file.xfile != null) return file.xfile!.readAsBytes();
  throw FilePickException(tr('无法读取文件「${file.name}」', 'Could not read "${file.name}"'));
}

Stream<List<int>>? pickedFileStream(PickedFile file) => file.xfile?.openRead();

Future<void> cleanupPickedFile(PickedFile file) async {}

Future<String?> persistPickedFile(PickedFile file, String subdir) async => file.path;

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
  final mimes = <String>[
    if (mimeTypes != null)
      for (final m in mimeTypes)
        if (m.trim().isNotEmpty) m.trim(),
  ];
  if (exts.isEmpty && mimes.isEmpty) {
    return XTypeGroup(label: label);
  }
  return XTypeGroup(
    label: label,
    extensions: exts.isEmpty ? null : exts,
    mimeTypes: mimes.isEmpty ? null : mimes,
  );
}

Future<List<PickedFile>> pickPlatformFilesImpl({
  bool allowMultiple = true,
  List<XTypeGroup> acceptedTypeGroups = const [],
}) async {
  try {
    if (allowMultiple) {
      final picked = await openFiles(acceptedTypeGroups: acceptedTypeGroups);
      return [
        for (final xf in picked)
          PickedFile(
            name: xf.name,
            xfile: xf,
            mime: xf.mimeType,
          ),
      ];
    } else {
      final xf = await openFile(acceptedTypeGroups: acceptedTypeGroups);
      if (xf == null) return const [];
      return [
        PickedFile(
          name: xf.name,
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
  } catch (e) {
    throw FilePickException('${tr('选择文件失败', 'Could not select file')}: $e');
  }
}
