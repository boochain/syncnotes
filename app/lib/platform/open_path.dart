import 'open_path_stub.dart' if (dart.library.io) 'open_path_io.dart' as impl;

export 'open_path_hook.dart';

Future<bool> openLocalPath(String path, {String? mime}) => impl.openLocalPath(path, mime: mime);
