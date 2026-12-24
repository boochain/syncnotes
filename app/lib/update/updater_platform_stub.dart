import 'package:http/http.dart' as http;

class PlatformApplyResult {
  const PlatformApplyResult({required this.ok, required this.message});
  final bool ok;
  final String message;
}

String currentUpdatePlatform() => 'web';

Future<PlatformApplyResult> applyWebHotReload() async =>
    const PlatformApplyResult(ok: false, message: 'Unsupported platform');

Future<PlatformApplyResult> downloadAndApplyNativeUpdate({
  required http.Client client,
  required Uri url,
  required String filename,
  String? expectedSha256,
  required void Function(int received, int total) onProgress,
}) async =>
    const PlatformApplyResult(ok: false, message: 'Unsupported platform');
