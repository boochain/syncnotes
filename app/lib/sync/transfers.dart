/// Upload / download queue. One upload and two downloads run at a time,
/// matching the concurrency the 0.8 client used, with a live byte rate.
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
    this.mime,
    this.done = 0,
  });

  final String id;
  final TransferDirection direction;
  final String name;
  final String blobId;
  final String? itemId;
  final String? mime;
  int total;
  int done;
  TransferPhase phase = TransferPhase.queued;
  double bytesPerSecond = 0;
  String? error;
  DateTime? _mark;
  int _markBytes = 0;

  double get fraction {
    if (total <= 0) return phase == TransferPhase.done ? 1 : 0;
    return (done / total).clamp(0, 1);
  }

  void note(int doneBytes, DateTime now) {
    if (_mark != null) {
      final dt = now.difference(_mark!).inMicroseconds / 1e6;
      if (dt >= 0.05) {
        final instant = (doneBytes - _markBytes) / dt;
        bytesPerSecond = bytesPerSecond == 0 ? instant : bytesPerSecond * 0.6 + instant * 0.4;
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
  static const maxUploads = 1;
  static const maxDownloads = 2;

  final List<TransferJob> jobs = [];

  TransferJob add(TransferJob job) {
    jobs.add(job);
    return job;
  }

  bool tracks(String blobId) => jobs.any(
        (job) =>
            job.blobId == blobId &&
            job.phase != TransferPhase.done &&
            job.phase != TransferPhase.error,
      );

  /// Move queued jobs into the active set until the slot caps are full.
  List<TransferJob> claim() {
    var uploads = _active(TransferDirection.upload);
    var downloads = _active(TransferDirection.download);
    final started = <TransferJob>[];
    for (final job in jobs) {
      if (job.phase != TransferPhase.queued) continue;
      if (job.direction == TransferDirection.upload && uploads < maxUploads) {
        job.phase = TransferPhase.active;
        uploads++;
        started.add(job);
      } else if (job.direction == TransferDirection.download && downloads < maxDownloads) {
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
        job.phase = TransferPhase.queued;
        job.error = null;
        return true;
      }
    }
    return false;
  }

  int _active(TransferDirection direction) =>
      jobs.where((job) => job.direction == direction && job.phase == TransferPhase.active).length;
}

String formatRate(double bytesPerSecond) {
  if (bytesPerSecond <= 0 || !bytesPerSecond.isFinite) return '';
  if (bytesPerSecond < 1024) return '${bytesPerSecond.toStringAsFixed(0)} B/s';
  if (bytesPerSecond < 1024 * 1024) {
    return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
  }
  return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
}
