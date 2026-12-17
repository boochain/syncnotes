import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../auth_sync_e2e_test.dart' show resolveServerBin;

/// A real `syncnotes-server` on a free loopback port for e2e tests.
class TestServer {
  TestServer._(this.process, this.dataDir, this.baseUrl);

  final Process process;
  final Directory dataDir;
  final String baseUrl;

  /// Null when no binary is available and `SYNCNOTES_SERVER_BIN` is unset.
  /// Fails the run when the variable is set but points nowhere.
  static String? binaryOrSkip() {
    final bin = resolveServerBin();
    final missing = bin == null || !File(bin).existsSync();
    final required = (Platform.environment['SYNCNOTES_SERVER_BIN'] ?? '').isNotEmpty;
    if (missing && required) {
      throw StateError('SYNCNOTES_SERVER_BIN=$bin does not exist');
    }
    return missing ? null : bin;
  }

  static Future<TestServer> start(String bin) async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    final dataDir = await Directory.systemTemp.createTemp('syncnotes9-e2e-');
    final baseUrl = 'http://127.0.0.1:$port';
    final process = await Process.start(
      bin,
      ['--bind', '127.0.0.1:$port', '--data-dir', dataDir.path, '--mdns', 'false'],
      environment: {...Platform.environment, 'RUST_LOG': 'error'},
    );
    final client = HttpClient();
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    var ready = false;
    while (DateTime.now().isBefore(deadline)) {
      try {
        final req = await client.getUrl(Uri.parse('$baseUrl/health'));
        final res = await req.close();
        if (res.statusCode == 200) {
          ready = true;
          break;
        }
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    client.close(force: true);
    if (!ready) {
      process.kill(ProcessSignal.sigkill);
      fail('server did not become ready');
    }
    return TestServer._(process, dataDir, baseUrl);
  }

  Future<void> stop() async {
    process.kill(ProcessSignal.sigkill);
    await process.exitCode;
    if (dataDir.existsSync()) await dataDir.delete(recursive: true);
  }
}

class RealHttp extends HttpOverrides {}

/// Poll [check] until it is true or [timeout] passes.
Future<void> waitFor(bool Function() check, {Duration timeout = const Duration(seconds: 20)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
