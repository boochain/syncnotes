import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../theme/colors.dart';

String syncStatusLabel(SyncStatus status) => switch (status) {
  SyncStatus.signedOut => tr('未登录', 'Signed out'),
  SyncStatus.connecting => tr('正在连接…', 'Connecting…'),
  SyncStatus.online => tr('在线 · 已同步', 'Online · Synced'),
  SyncStatus.offline => tr('离线', 'Offline'),
  SyncStatus.syncing => tr('正在同步…', 'Syncing…'),
};

/// Translates known status detail strings dynamically when the user switches UI language.
String? syncStatusDetailLabel(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  if (raw == '离线，将使用本地队列') {
    return tr('离线，将使用本地队列', 'Offline, using local queue');
  }
  if (raw == '正在重新连接…') {
    return tr('正在重新连接…', 'Reconnecting…');
  }
  if (raw == '登录已过期，请重新登录') {
    return tr('登录已过期，请重新登录', 'Session expired; please sign in again');
  }
  if (raw == '已是最新' || raw == '没有尚未同步的修改') {
    return tr('已是最新', 'Up to date');
  }
  if (raw == '服务器公钥已变更，请在设置中确认后再同步') {
    return tr(
      '服务器公钥已变更，请在设置中确认后再同步',
      'Server public key changed; confirm in Settings to sync',
    );
  }
  final synced = RegExp(r'^已同步 (\d+) 条修改$').firstMatch(raw);
  if (synced != null) {
    final n = synced.group(1);
    return tr(raw, 'Synced $n change(s)');
  }
  final uploaded = RegExp(r'^已上传 (\d+) 条尚未同步的修改$').firstMatch(raw);
  if (uploaded != null) {
    final n = uploaded.group(1);
    return tr('已同步 $n 条修改', 'Synced $n change(s)');
  }
  final queued = RegExp(r'^离线：已保留本地队列（(\d+)）$').firstMatch(raw);
  if (queued != null) {
    final n = queued.group(1);
    return tr('离线：已保留本地队列（$n）', 'Offline: queued locally ($n)');
  }
  final retrying = RegExp(r'^离线：(\d+) 秒后自动重连$').firstMatch(raw);
  if (retrying != null) {
    final sec = retrying.group(1);
    return tr('离线：$sec 秒后自动重连', 'Offline: retrying in ${sec}s');
  }
  if (raw.startsWith('服务器拒绝了尚未同步的修改：')) {
    final msg = raw.substring('服务器拒绝了尚未同步的修改：'.length);
    return tr(raw, 'Server rejected pending edits: $msg');
  }
  return raw;
}

Color syncStatusColor(SyncStatus status, AppColors colors) => switch (status) {
  SyncStatus.online => colors.success,
  SyncStatus.syncing || SyncStatus.connecting => colors.warning,
  SyncStatus.offline => colors.danger,
  SyncStatus.signedOut => colors.text3,
};
