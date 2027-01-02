import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../l10n/strings.dart';
import '../platform/support.dart';
import '../version.dart';
import 'updater_platform_stub.dart'
    if (dart.library.io) 'updater_platform_io.dart'
    if (dart.library.js_interop) 'updater_platform_web.dart';

/// Compares two semantic version strings (e.g. `0.9.10` vs `0.9.9`, or
/// `1.0.0` vs `1.0.0-beta.1`). Returns `> 0` when [a] is newer than [b].
int compareSemver(String a, String b) {
  ({List<int> core, String? pre}) parse(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    clean = clean.split('+').first;
    final dash = clean.indexOf('-');
    final coreStr = dash >= 0 ? clean.substring(0, dash) : clean;
    final preStr = dash >= 0 ? clean.substring(dash + 1) : null;
    final parts = coreStr.split('.');
    return (
      core: [
        for (var i = 0; i < 3; i++)
          i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
      ],
      pre: (preStr != null && preStr.isNotEmpty) ? preStr : null,
    );
  }

  final pa = parse(a);
  final pb = parse(b);
  for (var i = 0; i < 3; i++) {
    final c = pa.core[i].compareTo(pb.core[i]);
    if (c != 0) return c;
  }
  // SemVer 2.0: a release without pre-release suffix is newer than one with it.
  if (pa.pre == null && pb.pre == null) return 0;
  if (pa.pre == null) return 1;
  if (pb.pre == null) return -1;
  final sa = pa.pre!.split('.');
  final sb = pb.pre!.split('.');
  final len = sa.length < sb.length ? sa.length : sb.length;
  for (var i = 0; i < len; i++) {
    final na = int.tryParse(sa[i]);
    final nb = int.tryParse(sb[i]);
    final c = (na != null && nb != null)
        ? na.compareTo(nb)
        : sa[i].compareTo(sb[i]);
    if (c != 0) return c;
  }
  return sa.length.compareTo(sb.length);
}

class AvailableUpdate {
  const AvailableUpdate({
    required this.version,
    required this.source,
    required this.isWebReload,
    this.downloadUrl,
    this.filename,
    this.sizeBytes,
    this.sha256,
    this.notes,
  });

  final String version;
  /// `'server'` (first-party SyncNotes server mirror) or `'github'`.
  final String source;
  final bool isWebReload;
  final Uri? downloadUrl;
  final String? filename;
  final int? sizeBytes;
  final String? sha256;
  final String? notes;
}

enum UpdatePhase { idle, checking, available, upToDate, downloading, ready, error }

/// Cross-platform in-app hot-update coordinator:
/// - Checks the connected SyncNotes server (`/health` + `/v1/updates`) first for
///   low-latency domestic/LAN updates, falling back to GitHub Releases.
/// - On Web: clears ServiceWorker & CacheStorage and hot-reloads the Wasm app.
/// - On Android: streams APK with SHA-256 verification and invokes native
///   `FileProvider` package installation.
/// - On Windows/Linux: verifies SHA-256 and applies portable hot-swap or installer.
class UpdateService extends ChangeNotifier {
  UpdateService({http.Client? client}) : _ownClient = client == null, _client = client ?? http.Client();

  static final UpdateService instance = UpdateService();

  final bool _ownClient;
  final http.Client _client;

  UpdatePhase phase = UpdatePhase.idle;
  AvailableUpdate? available;
  String? serverVersion;
  double progress = 0;
  int downloadedBytes = 0;
  int totalBytes = 0;
  String? message;
  bool bannerDismissed = false;
  bool _autoChecked = false;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  String get platform => currentUpdatePlatform();

  void maybeAutoCheck({required String? serverUrl, required bool enabled}) {
    if (_autoChecked || !enabled || inFlutterTest) return;
    _autoChecked = true;
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (_disposed) return;
      unawaited(checkForUpdates(serverUrl: serverUrl, silent: true));
    });
  }

  void dismissBanner() {
    bannerDismissed = true;
    _notify();
  }

  Future<void> checkForUpdates({String? serverUrl, bool silent = false}) async {
    if (_disposed || phase == UpdatePhase.checking || phase == UpdatePhase.downloading) return;
    phase = UpdatePhase.checking;
    if (!silent) message = null;
    _notify();

    try {
      AvailableUpdate? candidate;
      final plat = platform;

      // 1. Check connected SyncNotes server first (`/health` + `/v1/updates`).
      if (serverUrl != null && serverUrl.trim().isNotEmpty) {
        candidate = await _checkServer(serverUrl.trim(), plat);
      }

      // 2. Fallback to GitHub Releases (`boochain/syncnotes`) for native packages
      //    (or when server didn't host binaries).
      if (candidate == null && !kIsWeb) {
        candidate = await _checkGitHub(plat);
      }

      if (candidate != null) {
        if (available?.version != candidate.version) {
          bannerDismissed = false;
        }
        available = candidate;
        phase = UpdatePhase.available;
        message = tr(
          '发现新版本 v${candidate.version}（来源：${candidate.source == 'server' ? '当前服务器' : 'GitHub Release'}）',
          'Update v${candidate.version} available (via ${candidate.source == 'server' ? 'your server' : 'GitHub Release'})',
        );
      } else {
        available = null;
        phase = UpdatePhase.upToDate;
        message = tr(
          '当前已是最新版本（v$appVersion）',
          'You are on the latest version (v$appVersion)',
        );
      }
    } catch (e) {
      if (silent) {
        phase = UpdatePhase.idle;
      } else {
        phase = UpdatePhase.error;
        message = tr('检查更新失败：$e', 'Update check failed: $e');
      }
    }
    _notify();
  }

  Future<AvailableUpdate?> _checkServer(String base, String plat) async {
    final root = Uri.parse(base.replaceFirst(RegExp(r'/+$'), ''));
    try {
      final healthRes = await _client
          .get(root.replace(path: '${root.path}/health'))
          .timeout(const Duration(seconds: 6));
      if (healthRes.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(healthRes.bodyBytes));
        if (decoded is Map && decoded['version'] is String) {
          serverVersion = decoded['version'] as String;
          if (kIsWeb && compareSemver(serverVersion!, appVersion) > 0) {
            return AvailableUpdate(
              version: serverVersion!,
              source: 'server',
              isWebReload: true,
              notes: tr(
                '服务器已更新至 v$serverVersion，点击即可清理缓存并热更新网页客户端。',
                'Server upgraded to v$serverVersion. Reload to activate the latest Wasm client.',
              ),
            );
          }
        }
      }
    } catch (_) {}

    if (kIsWeb) return null;

    try {
      final upRes = await _client
          .get(root.replace(path: '${root.path}/v1/updates'))
          .timeout(const Duration(seconds: 6));
      if (upRes.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(upRes.bodyBytes));
        if (decoded is Map) {
          final ver = (decoded['server_version'] ?? serverVersion ?? '').toString();
          final assets = decoded['assets'];
          if (ver.isNotEmpty && compareSemver(ver, appVersion) > 0 && assets is List) {
            final match = _pickServerAsset(assets, plat, ver);
            if (match != null) {
              final relPath = (match['path'] ?? '').toString();
              final joinedPath = relPath.startsWith('/')
                  ? '${root.path}$relPath'
                  : '${root.path}/$relPath';
              return AvailableUpdate(
                version: ver,
                source: 'server',
                isWebReload: false,
                downloadUrl: root.replace(path: joinedPath),
                filename: (match['name'] ?? 'update').toString(),
                sizeBytes: (match['size'] as num?)?.toInt(),
                sha256: match['sha256'] as String?,
              );
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Map<String, dynamic>? _pickServerAsset(List<dynamic> assets, String plat, String ver) {
    final candidates = <Map<String, dynamic>>[];
    for (final raw in assets) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      if (map['platform'] == plat) candidates.add(map);
    }
    if (candidates.isEmpty) return null;
    // Prefer an asset matching the exact server version if multiple exist.
    for (final c in candidates) {
      if ((c['name'] ?? '').toString().contains(ver)) return c;
    }
    return candidates.last;
  }

  Future<AvailableUpdate?> _checkGitHub(String plat) async {
    final uri = Uri.parse('https://api.github.com/repos/boochain/syncnotes/releases/latest');
    final res = await _client.get(
      uri,
      headers: const {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map) return null;
    final tag = (decoded['tag_name'] ?? '').toString();
    final ver = tag.startsWith('v') ? tag.substring(1) : tag;
    if (ver.isEmpty || compareSemver(ver, appVersion) <= 0) return null;

    final assets = decoded['assets'];
    if (assets is! List) return null;
    Map<String, dynamic>? chosen;
    String? sumsUrl;
    for (final raw in assets) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final name = (map['name'] ?? '').toString();
      final lower = name.toLowerCase();
      if (lower.contains('sha256')) {
        sumsUrl = map['browser_download_url']?.toString();
        continue;
      }
      if (_matchesGitHubPlatform(lower, plat)) {
        // On Windows, prefer portable `.zip` for in-place hot swap if available.
        if (chosen == null || (plat == 'windows' && lower.endsWith('.zip'))) {
          chosen = map;
        }
      }
    }
    if (chosen == null) return null;
    final dl = chosen['browser_download_url']?.toString();
    if (dl == null || dl.isEmpty) return null;
    final filename = (chosen['name'] ?? 'update').toString();
    String? sha;
    if (sumsUrl != null) {
      sha = await _fetchShaFromSums(sumsUrl, filename);
    }
    return AvailableUpdate(
      version: ver,
      source: 'github',
      isWebReload: false,
      downloadUrl: Uri.parse(dl),
      filename: filename,
      sizeBytes: (chosen['size'] as num?)?.toInt(),
      sha256: sha,
      notes: decoded['body']?.toString(),
    );
  }

  bool _matchesGitHubPlatform(String lowerName, String plat) {
    if (lowerName.contains('server') || lowerName.contains('-web-') || lowerName.contains('web.zip')) {
      return false;
    }
    return switch (plat) {
      'android' => lowerName.endsWith('.apk'),
      'windows' => lowerName.contains('windows') && (lowerName.endsWith('.zip') || lowerName.endsWith('.exe')),
      'linux' => lowerName.contains('linux') && (lowerName.endsWith('.tar.gz') || lowerName.endsWith('.appimage')),
      'macos' => lowerName.contains('macos') && (lowerName.endsWith('.dmg') || lowerName.endsWith('.zip')),
      _ => false,
    };
  }

  Future<String?> _fetchShaFromSums(String sumsUrl, String filename) async {
    try {
      final res = await _client.get(Uri.parse(sumsUrl)).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      for (final line in utf8.decode(res.bodyBytes).split('\n')) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length >= 2) {
          final hash = parts.first;
          final target = parts.last.replaceFirst('*', '');
          if (target == filename && hash.length == 64) return hash;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<PlatformApplyResult> applyUpdate() async {
    if (phase == UpdatePhase.downloading) {
      return PlatformApplyResult(
        ok: false,
        message: tr('更新包正在下载中，请稍候', 'Update is already downloading'),
      );
    }
    final target = available;
    if (kIsWeb || (target?.isWebReload ?? false)) {
      return applyWebHotReload();
    }
    if (target == null || target.downloadUrl == null || target.filename == null) {
      return PlatformApplyResult(
        ok: false,
        message: tr('当前没有可安装的更新包', 'No update package ready'),
      );
    }
    final sha = target.sha256?.trim() ?? '';
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha)) {
      phase = UpdatePhase.error;
      final err = tr(
        '更新元数据缺少有效的 SHA-256 校验值，已拒绝下载安装。',
        'Update metadata is missing a valid SHA-256 checksum; refused for safety.',
      );
      message = err;
      _notify();
      return PlatformApplyResult(ok: false, message: err);
    }
    phase = UpdatePhase.downloading;
    progress = 0;
    downloadedBytes = 0;
    totalBytes = target.sizeBytes ?? 0;
    message = tr('正在下载更新包…', 'Downloading update…');
    _notify();

    try {
      final result = await downloadAndApplyNativeUpdate(
        client: _client,
        url: target.downloadUrl!,
        filename: target.filename!,
        expectedSha256: target.sha256,
        onProgress: (received, total) {
          downloadedBytes = received;
          if (total > 0) totalBytes = total;
          progress = totalBytes > 0 ? (received / totalBytes).clamp(0.0, 1.0) : 0;
          _notify();
        },
      );
      phase = result.ok ? UpdatePhase.ready : UpdatePhase.error;
      message = result.message;
      _notify();
      return result;
    } catch (e) {
      phase = UpdatePhase.error;
      final err = tr('更新失败：$e', 'Update failed: $e');
      message = err;
      _notify();
      return PlatformApplyResult(ok: false, message: err);
    }
  }

  Future<PlatformApplyResult> forceWebCacheReload() => applyWebHotReload();

  @override
  void dispose() {
    _disposed = true;
    if (_ownClient) _client.close();
    super.dispose();
  }
}
