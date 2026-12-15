import 'open_path_stub.dart' if (dart.library.io) 'open_path_io.dart' as impl;

export 'open_path_hook.dart';

Future<bool> openLocalPath(String path, {String? mime}) => impl.openLocalPath(path, mime: mime);

Future<bool> revealLocalPath(String path) => impl.revealLocalPath(path);

Future<String> prepareNamedOpenCopy({
  required String sourcePath,
  required String blobId,
  required String fileName,
}) =>
    impl.prepareNamedOpenCopy(sourcePath: sourcePath, blobId: blobId, fileName: fileName);

Future<String?> saveToAndroidDownloads({
  required String sourcePath,
  required String fileName,
  required String mimeType,
}) =>
    impl.saveToAndroidDownloads(sourcePath: sourcePath, fileName: fileName, mimeType: mimeType);
