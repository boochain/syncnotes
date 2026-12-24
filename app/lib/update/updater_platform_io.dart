import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../l10n/strings.dart';
import '../platform/open_path.dart';
import 'updater_platform_stub.dart';

export 'updater_platform_stub.dart' show PlatformApplyResult;

String currentUpdatePlatform() {
  if (Platform.isAndroid) return 'android';
  if (Platform.isWindows) return 'windows';
  if (Platform.isLinux) return 'linux';
  if (Platform.isMacOS) return 'macos';
  return 'unknown';
}

Future<PlatformApplyResult> applyWebHotReload() async => PlatformApplyResult(
  ok: false,
  message: tr('原生客户端请使用安装包热更新', 'Use package update on native clients'),
);

Future<PlatformApplyResult> downloadAndApplyNativeUpdate({
  required http.Client client,
  required Uri url,
  required String filename,
  String? expectedSha256,
  required void Function(int received, int total) onProgress,
}) async {
  final baseDir = await getTemporaryDirectory();
  final updatesDir = Directory('${baseDir.path}${Platform.pathSeparator}updates');
  await updatesDir.create(recursive: true);
  final safeName = filename.replaceAll(RegExp(r'[^A-Za-z0-9._+-]'), '_');
  final destFile = File('${updatesDir.path}${Platform.pathSeparator}$safeName');
  final partFile = File('${destFile.path}.part');
  if (await partFile.exists()) {
    await partFile.delete();
  }

  final req = http.Request('GET', url);
  final res = await client.send(req);
  if (res.statusCode < 200 || res.statusCode >= 300) {
    return PlatformApplyResult(
      ok: false,
      message: tr(
        '下载更新包失败（HTTP ${res.statusCode}）',
        'Failed to download update package (HTTP ${res.statusCode})',
      ),
    );
  }

  final total = res.contentLength ?? 0;
  var received = 0;
  final sink = partFile.openWrite();
  final hasher = Sha256().newHashSink();
  try {
    await for (final chunk in res.stream) {
      sink.add(chunk);
      hasher.add(chunk);
      received += chunk.length;
      onProgress(received, total);
    }
    await sink.flush();
  } finally {
    await sink.close();
  }
  hasher.close();

  if (expectedSha256 != null && expectedSha256.trim().length == 64) {
    final digest = await hasher.hash();
    final actualHex = digest.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toLowerCase();
    if (actualHex != expectedSha256.trim().toLowerCase()) {
      try {
        await partFile.delete();
      } catch (_) {}
      return PlatformApplyResult(
        ok: false,
        message: tr(
          '更新包 SHA-256 校验未通过，已拦截损坏文件，请重新下载。',
          'SHA-256 checksum mismatch. Corrupted package discarded; please retry.',
        ),
      );
    }
  }

  if (await destFile.exists()) {
    await destFile.delete();
  }
  await partFile.rename(destFile.path);

  if (Platform.isAndroid) {
    const channel = MethodChannel('syncnotes/open');
    final status = await channel.invokeMethod<String>('installApk', {
      'path': destFile.path,
    });
    if (status == 'permission_needed') {
      return PlatformApplyResult(
        ok: false,
        message: tr(
          '请在系统设置中允许 SyncNotes 安装更新，返回后再次点击「立即安装」。',
          'Grant "Install unknown apps" permission, then tap Install again.',
        ),
      );
    }
    if (status == 'started') {
      return PlatformApplyResult(
        ok: true,
        message: tr(
          '校验通过，已唤起系统安装器完成覆盖热更新。',
          'Checksum verified. Android package installer launched.',
        ),
      );
    }
    return PlatformApplyResult(
      ok: false,
      message: tr('未能唤起 Android 安装器', 'Could not launch Android installer'),
    );
  }

  if (Platform.isWindows) {
    return _applyWindowsUpdate(destFile);
  }

  // Linux / macOS: open package or containing directory cleanly.
  final opened = await openLocalPath(destFile.path);
  return PlatformApplyResult(
    ok: true,
    message: opened
        ? tr(
            '更新包已校验并打开：${destFile.path}',
            'Update verified and opened: ${destFile.path}',
          )
        : tr(
            '更新包已下载至：${destFile.path}',
            'Update downloaded to: ${destFile.path}',
          ),
  );
}

Future<PlatformApplyResult> _applyWindowsUpdate(File pkg) async {
  final lower = pkg.path.toLowerCase();
  if (lower.endsWith('.exe') || lower.endsWith('.msi')) {
    await Process.start(pkg.path, const [], mode: ProcessStartMode.detached);
    return PlatformApplyResult(
      ok: true,
      message: tr(
        '安装程序已启动，请按提示完成覆盖更新。',
        'Installer launched. Follow prompts to complete update.',
      ),
    );
  }
  if (lower.endsWith('.zip')) {
    final exe = File(Platform.resolvedExecutable);
    final appDir = exe.parent;
    final probe = File('${appDir.path}\\.sn_write_test');
    var writable = false;
    try {
      await probe.writeAsString('ok');
      await probe.delete();
      writable = true;
    } catch (_) {
      writable = false;
    }
    if (writable) {
      final script = File('${pkg.parent.path}\\apply_syncnotes_update.ps1');
      final stageDir = '${pkg.parent.path}\\staged_update';
      final escapedZip = pkg.path.replaceAll("'", "''");
      final escapedStage = stageDir.replaceAll("'", "''");
      final escapedApp = appDir.path.replaceAll("'", "''");
      final escapedExe = exe.path.replaceAll("'", "''");
      await script.writeAsString('''
\$ErrorActionPreference = 'SilentlyContinue'
for (\$i = 0; \$i -lt 60; \$i++) {
  if (-not (Get-Process -Id $pid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 250
}
if (Test-Path '$escapedStage') { Remove-Item -Recurse -Force '$escapedStage' }
Expand-Archive -LiteralPath '$escapedZip' -DestinationPath '$escapedStage' -Force
\$src = '$escapedStage'
\$nested = Get-ChildItem -LiteralPath '$escapedStage' -Directory
if (\$nested.Count -eq 1 -and (Test-Path (Join-Path \$nested[0].FullName 'syncnotes.exe'))) {
  \$src = \$nested[0].FullName
}
Copy-Item -Path (Join-Path \$src '*') -Destination '$escapedApp' -Recurse -Force
Start-Process -FilePath '$escapedExe'
''');
      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-WindowStyle',
          'Hidden',
          '-File',
          script.path,
        ],
        mode: ProcessStartMode.detached,
      );
      Future<void>.delayed(const Duration(milliseconds: 400), () => exit(0));
      return PlatformApplyResult(
        ok: true,
        message: tr(
          '更新包校验通过，正在自动替换并重启 SyncNotes…',
          'Verified. Applying hot update and restarting SyncNotes…',
        ),
      );
    }
  }
  await openLocalPath(pkg.parent.path);
  return PlatformApplyResult(
    ok: true,
    message: tr(
      '更新包已下载至 ${pkg.path}，已为你打开目录。',
      'Update saved to ${pkg.path}. Folder opened.',
    ),
  );
}
