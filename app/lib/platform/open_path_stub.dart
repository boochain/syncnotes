import 'open_path_hook.dart';

Future<bool> openLocalPath(String path, {String? mime}) async {
  final hook = OpenPathHook.debugOpen;
  if (hook != null) return hook(path, mime: mime);
  return false;
}
