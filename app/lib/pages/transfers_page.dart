import 'package:flutter/material.dart';

import '../app.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../sync/transfers.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/stage.dart';

class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final jobs = sync?.transfers.jobs ?? const <TransferJob>[];
    final active = jobs.where((job) => job.phase != TransferPhase.done).toList();
    final files = (sync?.items.values ?? const <Item>[])
        .where((i) => i.type == 'file' && i.lifecycle == Lifecycle.active)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return PageFrame(
      pageKey: const Key('pageTransfers'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, Space.xs),
            child: Text('传输', style: AppText.title.style.copyWith(color: colors.text)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            child: Text(
              '同时 1 个上传、2 个下载。分片 4 MB，可从上次成功的分片继续。',
              style: AppText.caption.style.copyWith(color: colors.text2),
            ),
          ),
          const SizedBox(height: Space.s),
          Expanded(
            child: ListView(
              children: [
                if (active.isEmpty && files.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Text(
                      '还没有文件。可在收件箱里添加文件，或从其它应用分享进来。',
                      textAlign: TextAlign.center,
                      style: AppText.caption.style.copyWith(color: colors.text3),
                    ),
                  ),
                for (final job in active) _jobTile(context, colors, sync, job),
                for (final file in files) _fileTile(context, colors, sync, file),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _jobTile(BuildContext context, AppColors colors, SyncController? sync, TransferJob job) {
    final rate = formatRate(job.bytesPerSecond);
    final label = switch (job.phase) {
      TransferPhase.queued => '排队',
      TransferPhase.active => job.direction == TransferDirection.upload ? '上传中' : '下载中',
      TransferPhase.error => job.error ?? '失败',
      TransferPhase.done => '完成',
    };
    return ListTile(
      key: Key('transfer-job-${job.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.m),
      leading: Icon(
        job.direction == TransferDirection.upload ? Icons.upload_outlined : Icons.download_outlined,
        color: colors.text2,
      ),
      title: Text(job.name, style: AppText.body.style.copyWith(color: colors.text)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: Space.xs),
          LinearProgressIndicator(value: job.total == 0 && job.phase == TransferPhase.active ? null : job.fraction),
          const SizedBox(height: Space.xs),
          Text(
            [
              label,
              if (job.total > 0) '${formatFileSize(job.done)} / ${formatFileSize(job.total)}',
              if (rate.isNotEmpty) rate,
            ].join(' · '),
            key: Key('transfer-rate-${job.id}'),
            style: AppText.caption.style.copyWith(color: colors.text3),
          ),
        ],
      ),
      trailing: job.phase == TransferPhase.error
          ? TextButton(
              key: Key('transfer-retry-${job.id}'),
              onPressed: sync == null ? null : () => sync.retryTransfer(job.id),
              child: const Text('重试'),
            )
          : null,
    );
  }

  Widget _fileTile(BuildContext context, AppColors colors, SyncController? sync, Item file) {
    final size = formatFileSize(file.fileSize);
    final ready = file.payload['blob_id'] is String;
    return ListTile(
      key: Key('transfer-${file.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.m),
      leading: Icon(typeIcon('file'), color: colors.text2),
      title: Text(file.displayTitle, style: AppText.body.style.copyWith(color: colors.text)),
      subtitle: Text(
        [
          if (size.isNotEmpty) size,
          if (file.pending) '待同步',
          if (ready) '已有文件内容' else if (file.payload['local_only_bytes'] == true) '仅元数据',
        ].join(' · '),
        style: AppText.caption.style.copyWith(color: colors.text3),
      ),
      trailing: ready
          ? TextButton(
              key: Key('transfer-open-${file.id}'),
              onPressed: sync == null
                  ? null
                  : () async {
                      final message = await sync.openSavedFile(file);
                      if (message != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                      }
                    },
              child: const Text('打开'),
            )
          : null,
    );
  }
}
