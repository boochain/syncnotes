/// Web / non-Android stub for the keep-alive foreground service.
class AndroidSyncService {
  static bool get supported => false;

  static void init({required bool autoRunOnBoot}) {}

  static Future<bool> start() async => false;

  static Future<void> stop() async {}
}
