import 'package:file_selector/file_selector.dart';

import 'save_file.dart';

bool get isDesktopNative => false;

Future<String?> pickDesktopSavePath({
  required String suggestedName,
  required XTypeGroup typeGroup,
}) async =>
    null;

Future<SavedFileLocation?> saveDiskFileImpl({
  required String sourcePath,
  required String suggestedName,
  required String mimeType,
  required XTypeGroup typeGroup,
  bool directToDownloads = false,
  String? preselectedPath,
}) async =>
    null;
