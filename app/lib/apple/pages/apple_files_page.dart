import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../m3/m3_components.dart';
import '../../pages/inbox_actions.dart';
import '../../pages/trash_page.dart';
import '../../platform/save_file.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../sync/transfers.dart';
import '../../widgets/ui.dart';
import '../apple_components.dart';
import '../apple_theme.dart';

/// Authentic Apple Files / iCloud Drive workspace with encrypted transfers.
class AppleFilesPage extends StatefulWidget {
  const AppleFilesPage({super.key});

  @override
  State<AppleFilesPage> createState() => _AppleFilesPageState();
}

class _AppleFilesPageState extends State<AppleFilesPage> {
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
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          issues.isEmpty
              ? ctx.t('加密传输通道健康', 'Transfer Pipeline Healthy')
              : ctx.t('发现 ${issues.length} 项传输问题', '${issues.length} Transfer Issue(s)'),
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
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = AppScope.maybeOf(context);
    final compact = AppleTokens.isCompact(context);
    final jobs = sync?.transfers.jobs ?? const <TransferJob>[];
    final active = jobs.where((j) => j.phase != TransferPhase.done).toList();
    final failedCount = active.where((j) => j.phase == TransferPhase.error).length;
    final doneCount = jobs.where((j) => j.phase == TransferPhase.done).length;
    final files = (sync?.items.values ?? const <Item>[])
        .where((i) => i.isFile && i.lifecycle == Lifecycle.active && sync?.transfers.activeUploadForItem(i.id) == null)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final totalBytes = files.fold<int>(0, (s, f) => s + (f.fileSize ?? 0));

    return ListView(
      key: const Key('applePageFiles'),
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 28,
        compact ? 12 : 18,
        compact ? 16 : 28,
        AppleTokens.pageBottomPadding(context),
      ),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1020),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.t('文件与传输', 'Files & Transfers'), style: tt.headlineMedium),
                        Text(
                          context.t(
                            '进行中 ${active.length} · 已同步 ${files.length} 个文件${files.isNotEmpty ? ' (${formatFileSize(totalBytes)})' : ''}',
                            '${active.length} active · ${files.length} synced${files.isNotEmpty ? ' (${formatFileSize(totalBytes)})' : ''}',
                          ),
                          style: tt.bodySmall?.copyWith(color: pal.secondaryLabel, fontFeatures: AppleTokens.tabular),
                        ),
                      ],
                    ),
                    if (sync != null)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (failedCount > 0)
                            AppleButton(
                              tone: AppleButtonTone.gray,
                              icon: CupertinoIcons.refresh,
                              label: context.t('全部重试', 'Retry All'),
                              onPressed: sync.retryAllTransfers,
                            ),
                          if (doneCount > 0)
                            AppleButton(
                              tone: AppleButtonTone.plain,
                              label: context.t('清理记录', 'Clear'),
                              onPressed: sync.clearCompletedTransfers,
                            ),
                          AppleButton(
                            key: const Key('appleFilesDiagnoseBtn'),
                            tone: AppleButtonTone.gray,
                            icon: CupertinoIcons.shield,
                            label: _diagnosing ? context.t('检查中…', 'Checking…') : context.t('诊断', 'Diagnose'),
                            onPressed: _diagnosing ? null : () => unawaited(_diagnose(sync)),
                          ),
                          AppleButton(
                            key: const Key('appleFilesUploadBtn'),
                            icon: CupertinoIcons.cloud_upload,
                            label: context.t('上传文件', 'Upload'),
                            onPressed: () => unawaited(_upload(sync)),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (active.isNotEmpty) ...[
                  AppleGroupedSection(
                    header: context.t('进行中的传输 · ${active.length}', 'Active Transfers · ${active.length}'),
                    children: [
                      for (final job in active)
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(job.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleSmall)),
                                  if (job.phase == TransferPhase.error && sync != null)
                                    AppleButton(
                                      tone: AppleButtonTone.plain,
                                      height: 28,
                                      label: context.t('重试', 'Retry'),
                                      onPressed: () => sync.retryTransfer(job.id),
                                    ),
                                  if (sync != null)
                                    IconButton(
                                      icon: Icon(CupertinoIcons.xmark, size: 15, color: pal.secondaryLabel),
                                      onPressed: () => sync.cancelTransfer(job.id),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(value: job.fraction > 0 ? job.fraction : null),
                              const SizedBox(height: 4),
                              Text(
                                job.phase == TransferPhase.error
                                    ? (job.error ?? context.t('传输失败', 'Failed'))
                                    : '${(job.fraction * 100).round()}% · ${formatRate(job.bytesPerSecond)}',
                                style: tt.labelSmall?.copyWith(
                                  color: job.phase == TransferPhase.error ? pal.red : pal.secondaryLabel,
                                  fontFeatures: AppleTokens.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                if (files.isEmpty && active.isEmpty)
                  AppleEmptyState(
                    icon: CupertinoIcons.cloud_upload,
                    title: context.t('还没有同步文件', 'No Synced Files'),
                    message: context.t(
                      '点击右上角「上传文件」或直接拖入窗口，支持端到端加密与断点续传。',
                      'Tap Upload or drag files into the window for encrypted transfer.',
                    ),
                  )
                else if (files.isNotEmpty)
                  AppleGroupedSection(
                    header: context.t('加密文件库 · 按需下载', 'Encrypted Vault · On-demand'),
                    dividerIndent: 56,
                    children: [
                      for (final file in files) _fileRow(context, sync, file),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _fileRow(BuildContext context, SyncController? sync, Item file) {
    final pal = ApplePalette.of(context);
    final blobRaw = file.payload['blob_id'];
    final ready = blobRaw is String && blobRaw.isNotEmpty;
    final dl = sync?.transfers.activeDownloadForItem(file.id);
    return AppleListRow(
      leading: AppleIconBadge(icon: CupertinoIcons.doc_fill, color: pal.teal, size: 30, iconSize: 16),
      title: file.displayTitle,
      subtitle: '${formatFileSize(file.fileSize ?? 0)} · ${m3RelativeTime(DateTime.fromMillisecondsSinceEpoch(file.updatedAt))}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ready && dl != null)
            AppleButton(
              tone: AppleButtonTone.plain,
              height: 30,
              label: context.t('取消', 'Cancel'),
              onPressed: sync == null ? null : () => sync.cancelTransfer(dl.id),
            )
          else if (ready) ...[
            AppleButton(
              tone: AppleButtonTone.tinted,
              height: 30,
              icon: CupertinoIcons.cloud_download,
              label: context.t('下载', 'Download'),
              onPressed: sync == null
                  ? null
                  : () async {
                      final res = await sync.saveFileToDevice(file, directToDownloads: true);
                      if (context.mounted) showFileSaveSnackBar(context, sync, file, res);
                    },
            ),
            if (!kIsWeb && supportsDesktopSaveDialog) ...[
              const SizedBox(width: 4),
              AppleButton(
                tone: AppleButtonTone.plain,
                height: 30,
                label: context.t('另存为', 'Save As'),
                onPressed: sync == null
                    ? null
                    : () async {
                        final res = await sync.saveFileToDevice(file, directToDownloads: false);
                        if (context.mounted) showFileSaveSnackBar(context, sync, file, res);
                      },
              ),
            ],
          ] else if (sync != null)
            AppleButton(
              tone: AppleButtonTone.tinted,
              height: 30,
              icon: CupertinoIcons.cloud_upload,
              label: context.t('重传', 'Re-upload'),
              onPressed: () async {
                final msg = await sync.reattachFileBytes(file);
                if (msg != null && context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                }
              },
            ),
          if (sync != null) ...[
            const SizedBox(width: 2),
            IconButton(
              tooltip: context.t('移入回收站', 'Move to Trash'),
              icon: Icon(CupertinoIcons.trash, size: 17, color: pal.secondaryLabel),
              onPressed: () async {
                final messenger = ScaffoldMessenger.maybeOf(context);
                await sync.trashItem(file.id);
                showTrashUndoBarWithMessenger(messenger, sync, [file.id]);
              },
            ),
          ],
        ],
      ),
    );
  }
}
