import 'dart:async';

import 'package:flutter/cupertino.dart';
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
import '../studio_primitives.dart';
import '../studio_theme.dart';

/// Finder / Dropbox-grade Master-Detail Files & Encrypted Transfers Workspace:
/// - Clean scannable monochrome table (name, type, size, cache status, updated)
/// - Live encrypted transfer queue docked cleanly above the vault
/// - Desktop (>= 860px): Right 340px Quick-Look Inspector with Download / Save As / Open / Trash
class StudioFilesView extends StatefulWidget {
  const StudioFilesView({super.key});

  @override
  State<StudioFilesView> createState() => _StudioFilesViewState();
}

class _StudioFilesViewState extends State<StudioFilesView> {
  final _searchCtl = TextEditingController();
  String _query = '';
  String? _selectedId;
  bool _diagnosing = false;

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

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
              ? ctx.t('加密传输通道健康', 'Transfer pipeline healthy')
              : ctx.t('发现 ${issues.length} 项传输问题', '${issues.length} transfer issue(s)'),
        ),
        content: Text(
          issues.isEmpty
              ? ctx.t('• 服务器连通正常\n• 端到端加密断点续传就绪\n• 当前无异常任务', '• Server reachable\n• Encrypted resumable channel ready\n• No errors')
              : [for (var i = 0; i < issues.length; i++) '${i + 1}. ${issues[i]}'].join('\n'),
        ),
        actions: [
          if (sync.transfers.jobs.any((j) => j.phase == TransferPhase.error))
            StudioButton(
              variant: StudioBtnVariant.ghost,
              label: ctx.t('全部重试', 'Retry all'),
              onPressed: () {
                sync.retryAllTransfers();
                Navigator.pop(ctx);
              },
            ),
          StudioButton(
            label: ctx.t('知道了', 'OK'),
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  static String _extOf(String name) {
    final dot = name.lastIndexOf('.');
    return (dot > 0 && dot < name.length - 1) ? name.substring(dot + 1).toLowerCase() : '';
  }

  static IconData _iconForExt(String ext) {
    if (const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'svg'}.contains(ext)) {
      return CupertinoIcons.photo;
    }
    if (const {'pdf', 'doc', 'docx', 'md', 'txt'}.contains(ext)) {
      return CupertinoIcons.doc_text;
    }
    if (const {'zip', 'tar', 'gz', '7z', 'rar'}.contains(ext)) {
      return CupertinoIcons.archivebox;
    }
    if (const {'mp4', 'mov', 'mkv', 'webm'}.contains(ext)) {
      return CupertinoIcons.film;
    }
    if (const {'mp3', 'wav', 'flac', 'm4a'}.contains(ext)) {
      return CupertinoIcons.music_note_2;
    }
    return CupertinoIcons.doc;
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final sync = AppScope.maybeOf(context);
    final compact = StudioTokens.isCompact(context);
    final jobs = sync?.transfers.jobs ?? const <TransferJob>[];
    final activeJobs = jobs.where((j) => j.phase != TransferPhase.done).toList();
    final failedCount = activeJobs.where((j) => j.phase == TransferPhase.error).length;
    final doneCount = jobs.where((j) => j.phase == TransferPhase.done).length;
    final q = _query.trim().toLowerCase();
    final files = (sync?.items.values ?? const <Item>[])
        .where((i) => i.isFile && i.lifecycle == Lifecycle.active && sync?.transfers.activeUploadForItem(i.id) == null)
        .where((i) => q.isEmpty || i.displayTitle.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final totalBytes = files.fold<int>(0, (s, f) => s + (f.fileSize ?? 0));

    return LayoutBuilder(
      builder: (context, box) {
        final isSplit = box.maxWidth >= StudioTokens.splitDetailBreak;
        Item? selected;
        if (sync != null && _selectedId != null) {
          final cand = sync.items[_selectedId!];
          if (cand != null && cand.lifecycle == Lifecycle.active && cand.isFile) selected = cand;
        }
        if (selected == null && isSplit && files.isNotEmpty) {
          selected = files.first;
        }

        final mainPane = Column(
          key: const Key('studioPageFiles'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact)
              StudioPaneHeader(
                title: context.t('文件', 'Files'),
                subtitle: files.isEmpty
                    ? '0'
                    : '${files.length} · ${formatFileSize(totalBytes)}',
                trailing: [
                  SizedBox(
                    width: 196,
                    child: StudioSearchInput(
                      controller: _searchCtl,
                      hint: context.t('搜索文件…', 'Search files…'),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  if (sync != null) ...[
                    if (failedCount > 0)
                      StudioButton(
                        variant: StudioBtnVariant.outline,
                        height: 30,
                        label: context.t('全部重试', 'Retry all'),
                        onPressed: sync.retryAllTransfers,
                      ),
                    if (doneCount > 0)
                      StudioButton(
                        variant: StudioBtnVariant.ghost,
                        height: 30,
                        label: context.t('清理记录', 'Clear history'),
                        onPressed: sync.clearCompletedTransfers,
                      ),
                    StudioButton(
                      key: const Key('studioFilesDiagnoseBtn'),
                      variant: StudioBtnVariant.outline,
                      height: 30,
                      icon: CupertinoIcons.checkmark_shield,
                      label: _diagnosing ? context.t('检查中…', 'Checking…') : context.t('诊断', 'Diagnose'),
                      onPressed: _diagnosing ? null : () => unawaited(_diagnose(sync)),
                    ),
                    StudioButton(
                      key: const Key('studioFilesUploadBtn'),
                      height: 30,
                      icon: CupertinoIcons.cloud_upload,
                      label: context.t('上传', 'Upload'),
                      onPressed: () => unawaited(_upload(sync)),
                    ),
                  ],
                ],
              )
            else
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.divider))),
                child: Row(
                  children: [
                    Expanded(
                      child: StudioSearchInput(
                        controller: _searchCtl,
                        hint: context.t('搜索文件…', 'Search files…'),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                    if (sync != null) ...[
                      const SizedBox(width: 8),
                      StudioButton(
                        key: const Key('studioFilesUploadBtn'),
                        height: 32,
                        icon: CupertinoIcons.cloud_upload,
                        label: context.t('上传', 'Upload'),
                        onPressed: () => unawaited(_upload(sync)),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              child: (files.isEmpty && activeJobs.isEmpty)
                  ? StudioEmpty(
                      icon: CupertinoIcons.folder,
                      title: context.t('还没有同步文件', 'No synced files yet'),
                      subtitle: context.t(
                        '点击「上传」或将文件直接拖入窗口，支持端到端加密与断点续传。',
                        'Click Upload or drag files into this window for encrypted resumable transfer.',
                      ),
                      action: sync == null
                          ? null
                          : StudioButton(
                              icon: CupertinoIcons.cloud_upload,
                              label: context.t('上传文件', 'Upload files'),
                              onPressed: () => unawaited(_upload(sync)),
                            ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 10 : 20,
                        12,
                        compact ? 10 : 20,
                        compact ? 84 : 28,
                      ),
                      children: [
                        if (activeJobs.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                            child: OpticalText(
                              context.t('进行中的传输 · ${activeJobs.length}', 'ACTIVE TRANSFERS · ${activeJobs.length}'),
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
                            ),
                          ),
                          Container(
                            decoration: BoxDecoration(
                              color: p.listPane,
                              borderRadius: BorderRadius.circular(p.cardRadius),
                              border: Border.all(color: p.border),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (var i = 0; i < activeJobs.length; i++) ...[
                                  if (i > 0) Divider(height: 1, color: p.divider),
                                  _buildJobRow(context, p, sync, activeJobs[i]),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        if (files.isNotEmpty) ...[
                          if (!compact)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: OpticalText(
                                      context.t('名称', 'NAME'),
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 78,
                                    child: OpticalText(
                                      context.t('大小', 'SIZE'),
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 76,
                                    child: OpticalText(
                                      context.t('状态', 'STATUS'),
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 72,
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: OpticalText(
                                        context.t('更新', 'UPDATED'),
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          for (final file in files)
                            _buildFileRow(
                              context,
                              p,
                              sync,
                              file,
                              compact: compact,
                              selected: isSplit && selected?.id == file.id,
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        );

        if (!isSplit) return mainPane;
        return Row(
          children: [
            Expanded(child: mainPane),
            if (selected != null && sync != null)
              Container(
                width: StudioTokens.inspectorWidth,
                decoration: BoxDecoration(
                  color: p.listPane,
                  border: Border(left: BorderSide(color: p.divider)),
                ),
                child: _buildInspector(context, p, sync, selected),
              ),
          ],
        );
      },
    );
  }

  Widget _buildJobRow(BuildContext context, StudioPalette p, SyncController? sync, TransferJob job) {
    final isErr = job.phase == TransferPhase.error;
    final rate = formatRate(job.bytesPerSecond);
    final eta = formatEta(job.etaSeconds);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                job.direction == TransferDirection.upload ? CupertinoIcons.arrow_up_circle : CupertinoIcons.arrow_down_circle,
                size: 16,
                color: isErr ? p.danger : p.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  job.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink),
                ),
              ),
              if (isErr && sync != null)
                StudioButton(
                  variant: StudioBtnVariant.ghost,
                  height: 26,
                  label: context.t('重试', 'Retry'),
                  onPressed: () => sync.retryTransfer(job.id),
                ),
              if (sync != null)
                StudioIconButton(
                  icon: CupertinoIcons.xmark,
                  size: 26,
                  iconSize: 13,
                  onPressed: () => sync.cancelTransfer(job.id),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 3,
              backgroundColor: p.fill,
              value: job.total == 0 && job.phase == TransferPhase.active ? null : job.fraction,
              color: isErr ? p.danger : p.accent,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            [
              if (isErr) diagnoseTransferError(job.error) else '${(job.fraction * 100).round()}%',
              if (job.total > 0) '${formatFileSize(job.done)} / ${formatFileSize(job.total)}',
              if (rate.isNotEmpty) rate,
              if (eta.isNotEmpty) eta,
            ].join(' · '),
            style: TextStyle(
              fontSize: 11.5,
              color: isErr ? p.danger : p.ink3,
              fontFeatures: StudioTokens.tabular,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileRow(
    BuildContext context,
    StudioPalette p,
    SyncController? sync,
    Item file, {
    required bool compact,
    required bool selected,
  }) {
    final name = file.displayTitle;
    final ext = _extOf(name);
    final blobRaw = file.payload['blob_id'];
    final ready = blobRaw is String && blobRaw.isNotEmpty;
    final cached = ready && (sync?.isBlobCached(blobRaw, expectedSize: file.fileSize) ?? false);
    final dl = ready ? sync?.transfers.activeDownloadForBlob(blobRaw) : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        key: Key('studioFileRow-${file.id}'),
        color: selected ? p.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(p.controlRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          hoverColor: p.hover,
          onTap: () => setState(() => _selectedId = file.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(_iconForExt(ext), size: 16, color: selected ? p.accent : p.ink3),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                              color: p.ink,
                            ),
                          ),
                          if (compact) ...[
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (file.fileSize != null) formatFileSize(file.fileSize),
                                if (ext.isNotEmpty) ext.toUpperCase(),
                                if (ready)
                                  cached ? context.t('已缓存', 'Cached') : context.t('云端', 'Cloud')
                                else
                                  context.t('未传完', 'Incomplete'),
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ready ? p.ink3 : p.danger,
                                fontFeatures: StudioTokens.tabular,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!compact) ...[
                      SizedBox(
                        width: 78,
                        child: Text(
                          file.fileSize == null ? '—' : formatFileSize(file.fileSize),
                          style: TextStyle(fontSize: 12.5, color: p.ink2, fontFeatures: StudioTokens.tabular),
                        ),
                      ),
                      SizedBox(
                        width: 76,
                        child: Text(
                          ready
                              ? (cached ? context.t('已缓存', 'Cached') : context.t('云端', 'Cloud'))
                              : context.t('未传完', 'Incomplete'),
                          style: TextStyle(fontSize: 12, color: ready ? p.ink3 : p.danger),
                        ),
                      ),
                      SizedBox(
                        width: 72,
                        child: Text(
                          studioRelativeTime(DateTime.fromMillisecondsSinceEpoch(file.updatedAt)),
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 12, color: p.ink3, fontFeatures: StudioTokens.tabular),
                        ),
                      ),
                    ] else if (sync != null) ...[
                      if (ready && dl == null)
                        StudioIconButton(
                          icon: CupertinoIcons.cloud_download,
                          tooltip: context.t('下载', 'Download'),
                          onPressed: () async {
                            final res = await sync.saveFileToDevice(file, directToDownloads: true);
                            if (context.mounted) showFileSaveSnackBar(context, sync, file, res);
                          },
                        ),
                      StudioIconButton(
                        icon: CupertinoIcons.trash,
                        tooltip: context.t('移入回收站', 'Move to Trash'),
                        onPressed: () async {
                          final m = ScaffoldMessenger.maybeOf(context);
                          await sync.trashItem(file.id);
                          showTrashUndoBarWithMessenger(m, sync, [file.id]);
                        },
                      ),
                    ],
                  ],
                ),
                if (dl != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      backgroundColor: p.fill,
                      value: dl.total == 0 && dl.phase == TransferPhase.active ? null : dl.fraction,
                      color: p.accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInspector(BuildContext context, StudioPalette p, SyncController sync, Item file) {
    final name = file.displayTitle;
    final ext = _extOf(name);
    final blobRaw = file.payload['blob_id'];
    final ready = blobRaw is String && blobRaw.isNotEmpty;
    final cached = ready && sync.isBlobCached(blobRaw, expectedSize: file.fileSize);
    final dl = ready ? sync.transfers.activeDownloadForBlob(blobRaw) : null;

    Widget metaRow(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(k, style: TextStyle(fontSize: 12.5, color: p.ink3)),
          const Spacer(),
          Flexible(
            child: Text(
              v,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: p.ink, fontFeatures: StudioTokens.tabular),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioPaneHeader(
          title: context.t('文件详情', 'Inspector'),
          trailing: [
            StudioIconButton(
              icon: CupertinoIcons.trash,
              danger: true,
              tooltip: context.t('移入回收站', 'Move to Trash'),
              onPressed: () async {
                final m = ScaffoldMessenger.maybeOf(context);
                setState(() => _selectedId = null);
                await sync.trashItem(file.id);
                showTrashUndoBarWithMessenger(m, sync, [file.id]);
              },
            ),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                height: 112,
                decoration: BoxDecoration(
                  color: p.canvas,
                  borderRadius: BorderRadius.circular(p.cardRadius),
                  border: Border.all(color: p.border),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_iconForExt(ext), size: 32, color: p.ink2),
                    if (ext.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        ext.toUpperCase(),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.5),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                name,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink, height: 1.35),
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: p.divider),
              const SizedBox(height: 8),
              metaRow(context.t('大小', 'Size'), file.fileSize == null ? '—' : formatFileSize(file.fileSize)),
              metaRow(
                context.t('状态', 'Status'),
                ready
                    ? (cached ? context.t('本地已缓存', 'Cached locally') : context.t('云端按需下载', 'Cloud on-demand'))
                    : context.t('上传未完成', 'Upload incomplete'),
              ),
              metaRow(context.t('更新时间', 'Updated'), studioRelativeTime(DateTime.fromMillisecondsSinceEpoch(file.updatedAt))),
              if (dl != null) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    backgroundColor: p.fill,
                    value: dl.total == 0 && dl.phase == TransferPhase.active ? null : dl.fraction,
                    color: p.accent,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${(dl.fraction * 100).round()}% · ${formatFileSize(dl.done)} / ${formatFileSize(dl.total)}',
                  style: TextStyle(fontSize: 12, color: p.accent, fontFeatures: StudioTokens.tabular),
                ),
              ],
              const SizedBox(height: 18),
              if (ready && dl != null)
                StudioButton(
                  expand: true,
                  variant: StudioBtnVariant.outline,
                  label: context.t('取消下载', 'Cancel download'),
                  onPressed: () => sync.cancelTransfer(dl.id),
                )
              else if (ready) ...[
                StudioButton(
                  expand: true,
                  icon: CupertinoIcons.cloud_download,
                  label: context.t('下载到设备', 'Download'),
                  onPressed: () async {
                    final res = await sync.saveFileToDevice(file, directToDownloads: true);
                    if (context.mounted) showFileSaveSnackBar(context, sync, file, res);
                  },
                ),
                if (!kIsWeb && supportsDesktopSaveDialog) ...[
                  const SizedBox(height: 8),
                  StudioButton(
                    expand: true,
                    variant: StudioBtnVariant.outline,
                    icon: CupertinoIcons.folder_badge_plus,
                    label: context.t('另存为…', 'Save as…'),
                    onPressed: () async {
                      final res = await sync.saveFileToDevice(file, directToDownloads: false);
                      if (context.mounted) showFileSaveSnackBar(context, sync, file, res);
                    },
                  ),
                ],
                if (!kIsWeb) ...[
                  const SizedBox(height: 8),
                  StudioButton(
                    expand: true,
                    variant: StudioBtnVariant.subtle,
                    icon: CupertinoIcons.arrow_up_right_square,
                    label: context.t('打开文件', 'Open file'),
                    onPressed: () async {
                      final msg = await sync.openSavedFile(file);
                      if (msg != null && context.mounted) {
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                      }
                    },
                  ),
                ],
              ] else
                StudioButton(
                  expand: true,
                  icon: CupertinoIcons.cloud_upload,
                  label: context.t('重新选择并上传', 'Re-upload file'),
                  onPressed: () async {
                    final msg = await sync.reattachFileBytes(file);
                    if (msg != null && context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}
