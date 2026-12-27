import '../l10n/strings.dart';

/// Upload / download queue with live byte rate, ETA, cancellation, and
/// human-friendly error diagnostics.
enum TransferDirection { upload, download }

enum TransferPhase { queued, active, done, error }

class TransferJob {
  TransferJob({
    required this.id,
    required this.direction,
    required this.name,
    required this.blobId,
    required this.total,
    this.itemId,
    this.parentId,
    this.mime,
    this.done = 0,
  });

  final String id;
  final TransferDirection direction;
  final String name;
  final String blobId;
  String? itemId;
  final String? parentId;
  final String? mime;
  int total;
  int done;
  TransferPhase phase = TransferPhase.queued;
  double bytesPerSecond = 0;
  String? error;
  bool cancelled = false;
  DateTime? _mark;
  int _markBytes = 0;

  double get fraction {
    if (total <= 0) return phase == TransferPhase.done ? 1 : 0;
    return (done / total).clamp(0, 1);
  }

  /// Estimated remaining seconds based on smoothed transfer speed.
  int? get etaSeconds {
    if (phase != TransferPhase.active || total <= done || bytesPerSecond <= 512) {
      return null;
    }
    return ((total - done) / bytesPerSecond).ceil();
  }

  void note(int doneBytes, DateTime now) {
    if (_mark != null) {
      final dt = now.difference(_mark!).inMicroseconds / 1e6;
      final delta = doneBytes - _markBytes;
      if (delta < 0) {
        // Chunk retry reset offset; re-anchor speed baseline cleanly.
        _mark = now;
        _markBytes = doneBytes;
        bytesPerSecond = 0;
      } else if (dt >= 0.05) {
        final instant = delta / dt;
        bytesPerSecond = bytesPerSecond == 0
            ? instant
            : bytesPerSecond * 0.6 + instant * 0.4;
        _mark = now;
        _markBytes = doneBytes;
      }
    } else {
      _mark = now;
      _markBytes = doneBytes;
    }
    done = doneBytes;
  }
}

class TransferQueue {
  TransferQueue({
    this.maxUploadSlots = maxUploads,
    this.maxDownloadSlots = maxDownloads,
  });

  static const maxUploads = 2;
  static const maxDownloads = 3;

  final int maxUploadSlots;
  final int maxDownloadSlots;
  final List<TransferJob> jobs = [];

  TransferJob add(TransferJob job) {
    jobs.add(job);
    return job;
  }

  bool tracks(String blobId) => jobs.any(
    (job) =>
        job.blobId == blobId &&
        !job.cancelled &&
        job.phase != TransferPhase.done &&
        job.phase != TransferPhase.error,
  );

  TransferJob? activeUploadForItem(String itemId) {
    for (final job in jobs) {
      if (job.direction == TransferDirection.upload &&
          job.itemId == itemId &&
          !job.cancelled &&
          job.phase != TransferPhase.done) {
        return job;
      }
    }
    return null;
  }

  TransferJob? activeDownloadForBlob(String blobId) {
    for (final job in jobs) {
      if (job.direction == TransferDirection.download &&
          job.blobId == blobId &&
          !job.cancelled &&
          (job.phase == TransferPhase.queued || job.phase == TransferPhase.active)) {
        return job;
      }
    }
    return null;
  }

  TransferJob? activeDownloadForItem(String itemId) {
    for (final job in jobs) {
      if (job.direction == TransferDirection.download &&
          job.itemId == itemId &&
          !job.cancelled &&
          (job.phase == TransferPhase.queued || job.phase == TransferPhase.active)) {
        return job;
      }
    }
    return null;
  }

  TransferJob? cancel(String id) {
    for (var i = 0; i < jobs.length; i++) {
      final job = jobs[i];
      if (job.id == id) {
        job.cancelled = true;
        jobs.removeAt(i);
        return job;
      }
    }
    return null;
  }

  /// Move queued jobs into the active set until the slot caps are full.
  List<TransferJob> claim() {
    var uploads = _active(TransferDirection.upload);
    var downloads = _active(TransferDirection.download);
    final started = <TransferJob>[];
    for (final job in jobs) {
      if (job.phase != TransferPhase.queued || job.cancelled) continue;
      if (job.direction == TransferDirection.upload &&
          uploads < maxUploadSlots) {
        job.phase = TransferPhase.active;
        uploads++;
        started.add(job);
      } else if (job.direction == TransferDirection.download &&
          downloads < maxDownloadSlots) {
        job.phase = TransferPhase.active;
        downloads++;
        started.add(job);
      }
    }
    return started;
  }

  void succeed(TransferJob job) {
    job.phase = TransferPhase.done;
    job.done = job.total;
    job.error = null;
  }

  void fail(TransferJob job, String message) {
    job.phase = TransferPhase.error;
    job.error = message;
  }

  bool retry(String id) {
    for (final job in jobs) {
      if (job.id == id && job.phase == TransferPhase.error) {
        job.cancelled = false;
        job.phase = TransferPhase.queued;
        job.error = null;
        job.bytesPerSecond = 0;
        job._mark = null;
        job._markBytes = job.done;
        return true;
      }
    }
    return false;
  }

  int retryAllFailed() {
    var count = 0;
    for (final job in jobs) {
      if (job.phase == TransferPhase.error) {
        job.cancelled = false;
        job.phase = TransferPhase.queued;
        job.error = null;
        job.bytesPerSecond = 0;
        job._mark = null;
        job._markBytes = job.done;
        count++;
      }
    }
    return count;
  }

  int clearFinished() {
    final before = jobs.length;
    jobs.removeWhere((j) => j.phase == TransferPhase.done);
    return before - jobs.length;
  }

  int _active(TransferDirection direction) => jobs
      .where(
        (job) => job.direction == direction && job.phase == TransferPhase.active,
      )
      .length;
}

String formatRate(double bytesPerSecond) {
  if (bytesPerSecond <= 0 || !bytesPerSecond.isFinite) return '';
  if (bytesPerSecond < 1024) return '${bytesPerSecond.toStringAsFixed(0)} B/s';
  if (bytesPerSecond < 1024 * 1024) {
    return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
  }
  return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
}

String formatEta(int? seconds) {
  if (seconds == null || seconds <= 0) return '';
  if (seconds < 60) {
    return tr('剩余 $seconds 秒', '${seconds}s left');
  }
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  if (mins < 60) {
    return tr('剩余 $mins 分 $secs 秒', '${mins}m ${secs}s left');
  }
  final hours = mins ~/ 60;
  final remMins = mins % 60;
  return tr('剩余 $hours 小时 $remMins 分', '${hours}h ${remMins}m left');
}

/// Converts raw HTTP, proxy, transport, or storage error strings into clear,
/// actionable user diagnostics.
String diagnoseTransferError(String? raw) {
  final msg = (raw ?? '').trim();
  if (msg.isEmpty) return tr('传输失败，点击重试从断点继续', 'Transfer failed. Tap Retry to resume.');
  final lower = msg.toLowerCase();
  if (lower.contains('413') || lower.contains('payload too large')) {
    return tr(
      '反向代理限制了请求大小（HTTP 413）：请将 Nginx client_max_body_size 或 Caddy request_body 调至 ≥ 16MB',
      'Reverse proxy rejected chunk size (HTTP 413): increase Nginx client_max_body_size or Caddy max_size to ≥ 16MB',
    );
  }
  if (lower.contains('502') || lower.contains('504') || lower.contains('gateway')) {
    return tr(
      '网关或代理响应超时（502/504）：已完成分片已保留，点击重试继续',
      'Gateway timeout (502/504): uploaded chunks are saved; tap Retry to resume',
    );
  }
  if (lower.contains('401') || msg.contains('会话已失效') || msg.contains('需要登录')) {
    return tr(
      '传输会话已过期：正在重新握手，点击重试即可恢复',
      'Transfer session expired: tap Retry after re-authenticating',
    );
  }
  if (lower.contains('404') || msg.contains('找不到这个文件')) {
    return tr(
      '服务器上缺少该附件数据（404）：可能原设备尚未上传完成，请在原设备检查传输列表',
      'Attachment bytes missing on server (404): check upload progress on the source device',
    );
  }
  if (lower.contains('sha256') || msg.contains('校验') || msg.contains('损坏')) {
    return tr(
      '分片完整性校验未通过：网络传输出现坏包，点击重试将重新校验并续传',
      'Chunk integrity check failed: tap Retry to re-verify and resume',
    );
  }
  if (lower.contains('socketexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('xmlhttprequest') ||
      lower.contains('connection') ||
      lower.contains('timed out')) {
    return tr(
      '网络连接中断：已完成的分片已保留，网络恢复后可断点续传',
      'Network interrupted: completed chunks are preserved for resume',
    );
  }
  return msg;
}
