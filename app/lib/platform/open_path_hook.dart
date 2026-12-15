/// Tests set these so opening/revealing a file does not launch a system handler.
class OpenPathHook {
  static Future<bool> Function(String path, {String? mime})? debugOpen;
  static Future<bool> Function(String path)? debugReveal;
}
