import 'open_path_hook.dart';

Future<bool> openLocalPath(String path, {String? mime}) async {
  final hook = OpenPathHook.debugOpen;
  if (hook != null) return hook(path, mime: mime);
  return false;
}

Future<bool> revealLocalPath(String path) async {
  final hook = OpenPathHook.debugReveal;
  if (hook != null) return hook(path);
  return false;
}

Future<String> prepareNamedOpenCopy({
  required String sourcePath,
  required String blobId,
  required String fileName,
}) async =>
    sourcePath;

Future<String?> saveToAndroidDownloads({
  required String sourcePath,
  required String fileName,
  required String mimeType,
}) async =>
    null;
