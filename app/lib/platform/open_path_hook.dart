/// Tests set this so opening a file does not launch a system handler.
class OpenPathHook {
  static Future<bool> Function(String path, {String? mime})? debugOpen;
}
