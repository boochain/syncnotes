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
import '../widgets/ui.dart';

class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final jobs = sync?.transfers.jobs ?? const <TransferJob>[];
    final active = jobs.where((job) => job.phase != TransferPhase.done).toList();
    final files =
        (sync?.items.values ?? const <Item>[])
            .where((i) => i.type == 'file' && i.lifecycle == Lifecycle.active)
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final hPad = wide ? PageInsets.desktop : PageInsets.mobile;
    final totalBytes = files.fold<int>(0, (sum, f) => sum + (f.fileSize ?? 0));
    final statusLine =
        '进行中 ${active.length} · 文件 ${files.length}${totalBytes > 0 ? ' · ${formatFileSize(totalBytes)}' : ''}';
    const transferFooter = '同时 1 个上传、2 个下载。分片 4 MB，可从上次成功的分片继续。';
    return PageFrame(
      pageKey: const Key('pageTransfers'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, wide ? Space.xl : Space.s, hPad, Space.m),
            child: CenteredHeader(
              title: '传输',
              showTitle: wide,
              status: Text(statusLine, maxLines: 1, overflow: TextOverflow.ellipsis),
              controls: const [],
            ),
          ),
          Expanded(
            child: active.isEmpty && files.isEmpty
                ? const EmptyState(
                    icon: Icons.swap_vert_rounded,
                    title: '没有传输',
                    message: '还没有文件。可在收件箱里添加文件，或从其它应用分享进来。',
                    tint: 'file',
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(hPad, wide ? 0 : Space.s, hPad, Space.xxl),
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (active.isNotEmpty)
                                SectionCard(
                                  title: '进行中 · ${active.length}',
                                  footer: files.isEmpty ? transferFooter : null,
                                  children: [for (final job in active) _jobTile(context, colors, sync, job)],
                                ),
                              if (files.isNotEmpty)
                                SectionCard(
                                  title:
                                      '文件 · ${files.length}${totalBytes > 0 ? ' · ${formatFileSize(totalBytes)}' : ''}',
                                  footer: transferFooter,
                                  children: [for (final file in files) _fileTile(context, colors, sync, file)],
                                ),
                            ],
                          ),
                        ),
                      ),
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
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
      leading: TintedIconTile(
        icon: job.direction == TransferDirection.upload ? Icons.upload_rounded : Icons.download_rounded,
        tint: job.phase == TransferPhase.error
            ? CategoryTint(colors.danger, colors.danger.withValues(alpha: colors.isDark ? 0.18 : 0.10))
            : CategoryTint.of('message', colors),
      ),
      title: Text(job.name, style: AppText.body.style.copyWith(color: colors.text)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: Space.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: LinearProgressIndicator(
              minHeight: 4,
              value: job.total == 0 && job.phase == TransferPhase.active ? null : job.fraction,
              color: job.phase == TransferPhase.error ? colors.danger : null,
            ),
          ),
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
    final name = file.displayTitle;
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 && dot < name.length - 1 ? name.substring(dot + 1).toLowerCase() : '';
    final image = const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'heic', 'bmp'}.contains(ext);
    return ListTile(
      key: Key('transfer-${file.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
      leading: TintedIconTile(
        icon: image ? Icons.image_outlined : typeIcon('file'),
        tint: CategoryTint.of(image ? 'image' : 'file', colors),
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppText.body.style.copyWith(color: colors.text),
      ),
      subtitle: Text(
        [
          if (size.isNotEmpty) size,
          if (file.pending) '待同步',
          if (ext.isNotEmpty) ext.toUpperCase(),
          if (ready) '已有文件内容' else if (file.payload['local_only_bytes'] == true) '仅元数据',
        ].join(' · '),
        style: AppText.caption.style.copyWith(color: colors.text3),
      ),
      trailing: ready
          ? OutlinedButton(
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
