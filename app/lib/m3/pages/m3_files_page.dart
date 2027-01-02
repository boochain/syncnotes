import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../pages/inbox_actions.dart';
import '../../pages/trash_page.dart';
import '../../platform/save_file.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../sync/transfers.dart';
import '../../widgets/ui.dart';
import '../m3_components.dart';
import '../m3_theme.dart';

/// Material 3 Expressive Files & Encrypted Transfers Hub (Google Drive craft).
class M3FilesPage extends StatefulWidget {
  const M3FilesPage({super.key});

  @override
  State<M3FilesPage> createState() => _M3FilesPageState();
}

class _M3FilesPageState extends State<M3FilesPage> {
  bool _diagnosing = false;

  Future<void> _upload(SyncController sync) async {
    final msg = await sync.pickAndUploadFiles();
    if (msg != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _diagnose(SyncController sync) async {
    setState(() => _diagnosing = true);
    List<String> issues = const [];
    try {
      issues = await sync.runTransferDiagnostics();
    } finally {
      if (mounted) setState(() => _diagnosing = false);
    }
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          issues.isEmpty ? Icons.verified_user_rounded : Icons.warning_amber_rounded,
          color: issues.isEmpty ? scheme.primary : scheme.error,
          size: 28,
        ),
        title: Text(
          issues.isEmpty
              ? ctx.t('加密传输通道健康', 'Transfer pipeline healthy')
              : ctx.t('发现 ${issues.length} 项传输问题', '${issues.length} transfer issue(s)'),
        ),
        content: Text(
          issues.isEmpty
              ? ctx.t('• 服务器连通正常\n• 加密断点续传通道就绪\n• 当前无异常任务', '• Server reachable\n• Encrypted resumable channel ready\n• No errors')
              : [for (var i = 0; i < issues.length; i++) '${i + 1}. ${issues[i]}'].join('\n'),
        ),
        actions: [
          if (sync.transfers.jobs.any((j) => j.phase == TransferPhase.error))
            TextButton(
              onPressed: () {
                sync.retryAllTransfers();
                Navigator.pop(ctx);
              },
              child: OpticalText(ctx.t('全部重试', 'Retry all')),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: OpticalText(ctx.t('知道了', 'OK')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = M3Tokens.isCompact(context);
    final jobs = sync?.transfers.jobs ?? const <TransferJob>[];
    final active = jobs.where((j) => j.phase != TransferPhase.done).toList();
    final failedCount = active.where((j) => j.phase == TransferPhase.error).length;
    final doneCount = jobs.where((j) => j.phase == TransferPhase.done).length;
    final files = (sync?.items.values ?? const <Item>[])
        .where((i) => i.isFile && i.lifecycle == Lifecycle.active && sync?.transfers.activeUploadForItem(i.id) == null)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final totalBytes = files.fold<int>(0, (s, f) => s + (f.fileSize ?? 0));

    return LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth >= 980 ? 3 : (box.maxWidth >= 640 ? 2 : 1);
        return ListView(
          key: const Key('m3PageFiles'),
          padding: EdgeInsets.fromLTRB(
            compact ? 16 : 28,
            compact ? 12 : 20,
            compact ? 16 : 28,
            M3Tokens.pageBottomPadding(context),
          ),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Expressive Upload Hero Header
                    M3ExpressiveCard(
                      color: scheme.primaryContainer.withValues(alpha: scheme.brightness == Brightness.dark ? 0.35 : 0.52),
                      padding: const EdgeInsets.all(22),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        runSpacing: 14,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(context.t('文件与加密传输', 'Files & Transfers'), style: tt.headlineMedium),
                              const SizedBox(height: 4),
                              Text(
                                context.t(
                                  '进行中 ${active.length} · 已同步 ${files.length} 个文件${files.isNotEmpty ? ' (${formatFileSize(totalBytes)})' : ''}',
                                  '${active.length} active · ${files.length} synced file(s)${files.isNotEmpty ? ' (${formatFileSize(totalBytes)})' : ''}',
                                ),
                                style: tt.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: M3Tokens.tabular,
                                ),
                              ),
                            ],
                          ),
                          if (sync != null)
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (failedCount > 0)
                                  OutlinedButton.icon(
                                    onPressed: sync.retryAllTransfers,
                                    icon: const Icon(Icons.refresh_rounded, size: 18),
                                    label: OpticalText(context.t('全部重试', 'Retry all')),
                                  ),
                                if (doneCount > 0)
                                  TextButton(
                                    onPressed: sync.clearCompletedTransfers,
                                    child: OpticalText(context.t('清理记录', 'Clear history')),
                                  ),
                                OutlinedButton.icon(
                                  key: const Key('m3FilesDiagnoseBtn'),
                                  onPressed: _diagnosing ? null : () => unawaited(_diagnose(sync)),
                                  icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                                  label: OpticalText(_diagnosing ? context.t('检查中…', 'Checking…') : context.t('通道诊断', 'Diagnose')),
                                ),
                                FilledButton.icon(
                                  key: const Key('m3FilesUploadBtn'),
                                  onPressed: () => unawaited(_upload(sync)),
                                  icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                                  label: OpticalText(context.t('上传文件', 'Upload')),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (active.isNotEmpty) ...[
                      M3GroupedList(
                        title: context.t('进行中的传输 · ${active.length}', 'Active transfers · ${active.length}'),
                        children: [
                          for (final job in active) _jobRow(context, sync, job),
                        ],
                      ),
                      const SizedBox(height: 20),
                    ],
                    if (files.isEmpty && active.isEmpty)
                      M3EmptyState(
                        icon: Icons.cloud_upload_outlined,
                        title: context.t('还没有同步文件', 'No synced files yet'),
                        message: context.t(
                          '点击上方「上传文件」或直接把文件拖进窗口，支持多选、端到端加密与断点续传。',
                          'Tap Upload or drag files into the window for encrypted resumable transfer.',
                        ),
                      )
                    else if (files.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                        child: Text(
                          context.t('文件库 · 按需下载节省空间', 'File Vault · On-demand downloads'),
                          style: tt.labelLarge?.copyWith(color: scheme.primary),
                        ),
                      ),
                      if (cols == 1)
                        Column(
                          children: [
                            for (var i = 0; i < files.length; i++) ...[
                              if (i > 0) const SizedBox(height: 12),
                              _fileCard(context, sync, files[i]),
                            ],
                          ],
                        )
                      else
                        Column(
                          children: [
                            for (var i = 0; i < files.length; i += cols) ...[
                              if (i > 0) const SizedBox(height: 12),
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (var k = 0; k < cols; k++) ...[
                                      if (k > 0) const SizedBox(width: 12),
                                      Expanded(
                                        child: i + k < files.length
                                            ? _fileCard(context, sync, files[i + k])
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _jobRow(BuildContext context, SyncController? sync, TransferJob job) {
    final scheme = Theme.of(context).colorScheme;
    final isErr = job.phase == TransferPhase.error;
    final rate = formatRate(job.bytesPerSecond);
    final eta = formatEta(job.etaSeconds);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                job.direction == TransferDirection.upload ? Icons.upload_rounded : Icons.download_rounded,
                color: isErr ? scheme.error : scheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(job.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
              ),
              if (isErr && sync != null)
                TextButton(onPressed: () => sync.retryTransfer(job.id), child: OpticalText(context.t('重试', 'Retry'))),
              if (sync != null)
                IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => sync.cancelTransfer(job.id)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(M3Tokens.rPill),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: job.total == 0 && job.phase == TransferPhase.active ? null : job.fraction,
              color: isErr ? scheme.error : scheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              if (isErr) diagnoseTransferError(job.error) else '${(job.fraction * 100).round()}%',
              if (job.total > 0) '${formatFileSize(job.done)} / ${formatFileSize(job.total)}',
              if (rate.isNotEmpty) rate,
              if (eta.isNotEmpty) eta,
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: isErr ? scheme.error : scheme.onSurfaceVariant,
              fontFeatures: M3Tokens.tabular,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fileCard(BuildContext context, SyncController? sync, Item file) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final name = file.displayTitle;
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 && dot < name.length - 1 ? name.substring(dot + 1).toLowerCase() : '';
    final isImage = const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic'}.contains(ext);
    final blobRaw = file.payload['blob_id'];
    final ready = blobRaw is String && blobRaw.isNotEmpty;
    final cached = ready && (sync?.isBlobCached(blobRaw, expectedSize: file.fileSize) ?? false);
    final dl = ready ? sync?.transfers.activeDownloadForBlob(blobRaw) : null;

    return M3ExpressiveCard(
      key: Key('m3FileCard-${file.id}'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isImage ? Icons.image_outlined : Icons.insert_drive_file_outlined,
                  size: 21,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleSmall),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (file.fileSize != null) formatFileSize(file.fileSize),
                        if (ext.isNotEmpty) ext.toUpperCase(),
                        if (ready)
                          cached ? context.t('已缓存', 'Cached') : context.t('云端', 'Cloud')
                        else
                          context.t('未传完', 'Incomplete'),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(
                        color: ready ? scheme.onSurfaceVariant : scheme.error,
                        fontFeatures: M3Tokens.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (dl != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(M3Tokens.rPill),
              child: LinearProgressIndicator(
                minHeight: 4,
                value: dl.total == 0 && dl.phase == TransferPhase.active ? null : dl.fraction,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${(dl.fraction * 100).round()}% · ${formatFileSize(dl.done)} / ${formatFileSize(dl.total)}',
              style: tt.labelSmall?.copyWith(color: scheme.primary, fontFeatures: M3Tokens.tabular),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (ready && dl != null)
                TextButton(
                  onPressed: sync == null ? null : () => sync.cancelTransfer(dl.id),
                  child: OpticalText(context.t('取消', 'Cancel')),
                )
              else if (ready) ...[
                FilledButton.tonalIcon(
                  onPressed: sync == null
                      ? null
                      : () async {
                          final res = await sync.saveFileToDevice(file, directToDownloads: true);
                          if (context.mounted) showFileSaveSnackBar(context, sync, file, res);
                        },
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: OpticalText(context.t('下载', 'Download')),
                ),
                if (!kIsWeb && supportsDesktopSaveDialog)
                  TextButton(
                    onPressed: sync == null
                        ? null
                        : () async {
                            final res = await sync.saveFileToDevice(file, directToDownloads: false);
                            if (context.mounted) showFileSaveSnackBar(context, sync, file, res);
                          },
                    child: OpticalText(context.t('另存为', 'Save as')),
                  ),
                if (!kIsWeb)
                  TextButton(
                    onPressed: sync == null
                        ? null
                        : () async {
                            final msg = await sync.openSavedFile(file);
                            if (msg != null && context.mounted) {
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                            }
                          },
                    child: OpticalText(context.t('打开', 'Open')),
                  ),
              ] else if (sync != null) ...[
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final msg = await sync.reattachFileBytes(file);
                    if (msg != null && context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                    }
                  },
                  icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                  label: OpticalText(context.t('重传', 'Re-upload')),
                ),
              ],
              if (sync != null)
                IconButton(
                  tooltip: context.t('移入回收站', 'Move to Trash'),
                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: scheme.onSurfaceVariant),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.maybeOf(context);
                    await sync.trashItem(file.id);
                    showTrashUndoBarWithMessenger(messenger, sync, [file.id]);
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
