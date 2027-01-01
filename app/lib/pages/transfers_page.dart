import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../platform/save_file.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../sync/transfers.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/item_card.dart';
import '../widgets/overlay_card.dart';
import '../widgets/stage.dart';
import '../widgets/ui.dart';
import 'inbox_actions.dart';

const _tabularFigures = <FontFeature>[FontFeature.tabularFigures()];

class TransfersPage extends StatefulWidget {
  const TransfersPage({super.key});

  @override
  State<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends State<TransfersPage> {
  bool _checking = false;

  Future<void> _uploadFiles(SyncController sync) async {
    final msg = await sync.pickAndUploadFiles();
    if (msg != null && mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _runDiagnostics(SyncController sync) async {
    setState(() => _checking = true);
    List<String> issues = const [];
    try {
      issues = await sync.runTransferDiagnostics();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    final colors = AppColors.ofContext(context);
    await showOverlayCard<void>(
      context: context,
      builder: (context) => OverlayCard(
        width: 440,
        child: Column(
          key: const Key('transferDiagnosticsDialog'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  issues.isEmpty
                      ? AppIcons.shieldCheck
                      : AppIcons.atRisk,
                  size: 20,
                  color: issues.isEmpty ? colors.success : colors.warning,
                ),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text(
                    issues.isEmpty
                        ? context.t('传输通道检查正常', 'Transfer pipeline healthy')
                        : context.t(
                            '发现 ${issues.length} 项传输问题',
                            'Found ${issues.length} transfer issue(s)',
                          ),
                    style: AppText.title.style.copyWith(color: colors.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.m),
            if (issues.isEmpty)
              Text(
                context.t(
                  '• 服务器连通正常\n• 加密断点续传通道就绪\n• 当前没有异常传输任务',
                  '• Server /health reachable\n• Encrypted resumable transfer channel ready\n• No transfer errors',
                ),
                style: AppText.body.style.copyWith(color: colors.text2),
              )
            else
              for (var i = 0; i < issues.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.s),
                  child: Text(
                    '${i + 1}. ${issues[i]}',
                    style: AppText.body.style.copyWith(color: colors.text2),
                  ),
                ),
            const SizedBox(height: Space.m),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (sync.transfers.jobs.any((j) => j.phase == TransferPhase.error))
                  TextButton(
                    onPressed: () {
                      sync.retryAllTransfers();
                      Navigator.pop(context);
                    },
                    child: Text(context.t('全部重试', 'Retry all')),
                  ),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.t('知道了', 'OK')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<String> _inlineIssues(SyncController? sync, List<TransferJob> active) {
    if (sync == null) return const [];
    final issues = <String>[];
    if (sync.pinChallenge != null) {
      issues.add(
        tr(
          '服务器传输指纹已变更，上传和下载已暂停保护。请前往「设置 → 安全」确认新指纹。',
          'Server transport fingerprint changed. Confirm the new pin in Settings → Security to resume.',
        ),
      );
    }
    final queued = active
        .where((j) => j.phase == TransferPhase.queued || j.phase == TransferPhase.active)
        .length;
    if (sync.status == SyncStatus.offline && queued > 0) {
      issues.add(
        tr(
          '当前处于离线状态：$queued 个文件已加入待传队列，恢复连接后自动断点续传。',
          'Offline: $queued transfer(s) queued locally and will auto-resume when online.',
        ),
      );
    }
    final failed = active.where((j) => j.phase == TransferPhase.error).toList();
    if (failed.isNotEmpty) {
      issues.add(
        tr(
          '${failed.length} 个传输失败：${diagnoseTransferError(failed.first.error)}',
          '${failed.length} failed transfer(s): ${diagnoseTransferError(failed.first.error)}',
        ),
      );
    }
    return issues;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final jobs = sync?.transfers.jobs ?? const <TransferJob>[];
    final active = jobs.where((job) => job.phase != TransferPhase.done).toList();
    final failedCount = active.where((j) => j.phase == TransferPhase.error).length;
    final doneCount = jobs.where((j) => j.phase == TransferPhase.done).length;
    final files = (sync?.items.values ?? const <Item>[])
        .where(
          (i) =>
              i.type == 'file' &&
              i.lifecycle == Lifecycle.active &&
              (sync?.transfers.activeUploadForItem(i.id) == null),
        )
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final hPad = wide ? PageInsets.desktop : PageInsets.mobile;
    final totalBytes = files.fold<int>(0, (sum, f) => sum + (f.fileSize ?? 0));
    final statusLine = context.isEn
        ? 'Active ${active.length} · Files ${files.length}${totalBytes > 0 ? ' · ${formatFileSize(totalBytes)}' : ''}'
        : '进行中 ${active.length} · 文件 ${files.length}${totalBytes > 0 ? ' · ${formatFileSize(totalBytes)}' : ''}';
    final transferFooter = context.t(
      '文件按需下载，不自动占用流量与内存 · 支持多选或拖入上传并断点续传。',
      'Files download on demand · Select multiple or drag & drop to upload with auto-resume.',
    );
    final issues = _inlineIssues(sync, active);

    return PageFrame(
      pageKey: const Key('pageTransfers'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CenteredHeader(
            title: context.t('传输', 'Transfers'),
            showTitle: wide,
            status: Text(
              statusLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            controls: [
              if (sync != null) ...[
                if (failedCount > 0)
                  OutlinedButton.icon(
                    key: const Key('transfersRetryAll'),
                    onPressed: sync.retryAllTransfers,
                    icon: Icon(AppIcons.restore, size: 15),
                    label: Text(context.t('全部重试', 'Retry all')),
                  ),
                if (doneCount > 0)
                  TextButton(
                    key: const Key('transfersClearDone'),
                    onPressed: sync.clearCompletedTransfers,
                    child: Text(context.t('清理记录', 'Clear history')),
                  ),
                OutlinedButton.icon(
                  key: const Key('transfersDiagnose'),
                  onPressed: _checking ? null : () => _runDiagnostics(sync),
                  icon: Icon(AppIcons.shieldCheck, size: 16),
                  label: Text(
                    _checking
                        ? context.t('检查中…', 'Checking…')
                        : context.t('检查问题', 'Check issues'),
                  ),
                ),
              ],
            ],
            action: sync == null
                ? null
                : FilledButton.icon(
                    key: const Key('transfersUpload'),
                    onPressed: () => _uploadFiles(sync),
                    icon: Icon(AppIcons.upload, size: 16),
                    label: Text(context.t('上传文件', 'Upload')),
                  ),
          ),
          Expanded(
            child: active.isEmpty && files.isEmpty && issues.isEmpty
                ? EmptyState(
                    icon: AppIcons.transfers(),
                    title: context.t('还没有文件', 'No files yet'),
                    message: context.t(
                      '点击上传选择文件，或直接将文件拖入窗口即可加密断点续传。',
                      'Pick files to upload directly, drag files into the window, or share from another app.',
                    ),
                    action: sync == null
                        ? null
                        : FilledButton.icon(
                            onPressed: () => _uploadFiles(sync),
                            icon: Icon(AppIcons.upload, size: 16),
                            label: Text(context.t('上传文件', 'Upload files')),
                          ),
                    tint: 'file',
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final gridTwoCol = constraints.maxWidth >= 780;
                      return ListView(
                        padding: EdgeInsets.fromLTRB(
                          hPad,
                          wide ? Space.l : Space.m,
                          hPad,
                          Space.xxl,
                        ),
                        children: [
                          Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 960),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (issues.isNotEmpty)
                                    _IssueBanner(
                                      issues: issues,
                                      hasFailed: failedCount > 0,
                                      isOffline: sync?.status == SyncStatus.offline,
                                      onRetryAll: sync?.retryAllTransfers,
                                      onReconnect: sync == null
                                          ? null
                                          : () => unawaited(sync.reconnect(manual: true)),
                                    ),
                                  if (active.isNotEmpty)
                                    SectionCard(
                                      title: context.t(
                                        '进行中 · ${active.length}',
                                        'In progress · ${active.length}',
                                      ),
                                      footer: files.isEmpty ? transferFooter : null,
                                      children: [
                                        for (final job in active)
                                          _jobTile(context, colors, sync, job),
                                      ],
                                    ),
                                  if (files.isNotEmpty) ...[
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.s + 2),
                                      child: Row(
                                        children: [
                                          Text(
                                            context.t(
                                              '已同步文件 · ${files.length}${totalBytes > 0 ? ' · ${formatFileSize(totalBytes)}' : ''}',
                                              'Synced Files · ${files.length}${totalBytes > 0 ? ' · ${formatFileSize(totalBytes)}' : ''}',
                                            ),
                                            style: AppText.label.style.copyWith(
                                              color: colors.text3,
                                              fontFeatures: _tabularFigures,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (gridTwoCol)
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          for (var i = 0; i < files.length; i += 2) ...[
                                            if (i > 0) const SizedBox(height: Space.m),
                                            IntrinsicHeight(
                                              child: Row(
                                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                                children: [
                                                  Expanded(child: _fileCard(context, colors, sync, files[i])),
                                                  const SizedBox(width: Space.m),
                                                  Expanded(
                                                    child: i + 1 < files.length
                                                        ? _fileCard(context, colors, sync, files[i + 1])
                                                        : const SizedBox.shrink(),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ],
                                      )
                                    else
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          for (var i = 0; i < files.length; i++) ...[
                                            if (i > 0) const SizedBox(height: Space.s + 2),
                                            _fileCard(context, colors, sync, files[i]),
                                          ],
                                        ],
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(Space.xs, Space.m, Space.xs, 0),
                                      child: Text(
                                        transferFooter,
                                        style: AppText.caption.style.copyWith(color: colors.text3),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _jobTile(
    BuildContext context,
    AppColors colors,
    SyncController? sync,
    TransferJob job,
  ) {
    final m = Metrics.of(context);
    final rate = formatRate(job.bytesPerSecond);
    final eta = formatEta(job.etaSeconds);
    final pct = job.total > 0 ? '${(job.fraction * 100).round()}%' : '';
    final label = switch (job.phase) {
      TransferPhase.queued => context.t('排队等待', 'Queued'),
      TransferPhase.active =>
        job.direction == TransferDirection.upload
            ? context.t('上传中', 'Uploading')
            : context.t('下载中', 'Downloading'),
      TransferPhase.error => diagnoseTransferError(job.error),
      TransferPhase.done => context.t('已完成', 'Completed'),
    };
    return ItemRowContent(
      key: Key('transfer-job-${job.id}'),
      lead: Center(
        child: Icon(
          job.direction == TransferDirection.upload
              ? AppIcons.upload
              : AppIcons.download,
          size: m.leadGlyph,
          color: job.phase == TransferPhase.error ? colors.danger : colors.text2,
        ),
      ),
      title: Text(
        job.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: RowText.title(context).copyWith(color: colors.text),
      ),
      titleTrailing: [
        if (job.phase == TransferPhase.error) ...[
          const SizedBox(width: Space.xs),
          TextButton(
            key: Key('transfer-retry-${job.id}'),
            onPressed: sync == null ? null : () => sync.retryTransfer(job.id),
            child: Text(context.t('重试', 'Retry')),
          ),
        ],
        if (sync != null)
          IconButton(
            key: Key('transfer-cancel-${job.id}'),
            tooltip: context.t('取消此传输', 'Cancel transfer'),
            iconSize: 16,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            padding: EdgeInsets.zero,
            onPressed: () => sync.cancelTransfer(job.id),
            icon: Icon(AppIcons.close, color: colors.text3),
          ),
      ],
      secondary: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: Space.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: LinearProgressIndicator(
              minHeight: 3.5,
              backgroundColor: colors.fill,
              value: job.total == 0 && job.phase == TransferPhase.active
                  ? null
                  : job.fraction,
              color: job.phase == TransferPhase.error ? colors.danger : colors.accentFill,
            ),
          ),
          const SizedBox(height: Space.xs),
          Text(
            [
              label,
              if (pct.isNotEmpty && job.phase == TransferPhase.active) pct,
              if (job.total > 0)
                '${formatFileSize(job.done)} / ${formatFileSize(job.total)}',
              if (rate.isNotEmpty) rate,
              if (eta.isNotEmpty) eta,
            ].join(' · '),
            key: Key('transfer-rate-${job.id}'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: RowText.secondary(context).copyWith(
              color: job.phase == TransferPhase.error
                  ? colors.danger
                  : colors.text2,
              fontFeatures: _tabularFigures,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fileCard(
    BuildContext context,
    AppColors colors,
    SyncController? sync,
    Item file,
  ) {
    final size = formatFileSize(file.fileSize);
    final blobRaw = file.payload['blob_id'];
    final ready = blobRaw is String && blobRaw.isNotEmpty;
    final activeDownload = ready ? sync?.transfers.activeDownloadForBlob(blobRaw) : null;
    final cached = ready && (sync?.isBlobCached(blobRaw, expectedSize: file.fileSize) ?? false);
    final dlRate = activeDownload != null ? formatRate(activeDownload.bytesPerSecond) : '';
    final dlEta = activeDownload != null ? formatEta(activeDownload.etaSeconds) : '';
    final dlPct = activeDownload != null && activeDownload.total > 0
        ? '${(activeDownload.fraction * 100).round()}%'
        : '';
    final name = file.displayTitle;
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 && dot < name.length - 1
        ? name.substring(dot + 1).toLowerCase()
        : '';
    final image = const {
      'png',
      'jpg',
      'jpeg',
      'gif',
      'webp',
      'heic',
      'bmp',
    }.contains(ext);

    final actionTextStyle = AppText.bodyStrong.buttonStyle.copyWith(fontSize: 12.5);
    final compactTextBtn = TextButton.styleFrom(
      minimumSize: const Size(0, 28),
      padding: FontTokens.buttonOpticalPadding(8),
      textStyle: actionTextStyle,
    );
    final compactOutlineBtn = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 28),
      padding: FontTokens.buttonOpticalPadding(10),
      textStyle: actionTextStyle,
    );

    return SurfaceCard(
      key: Key('transfer-${file.id}'),
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  image ? AppIcons.image : typeIcon('file'),
                  size: 20,
                  color: colors.text2,
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.style.copyWith(
                        color: colors.text,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (size.isNotEmpty) size,
                        if (ext.isNotEmpty) ext.toUpperCase(),
                        if (file.pending) context.t('待同步', 'Pending sync'),
                        if (ready)
                          cached
                              ? context.t('本地已缓存', 'Cached locally')
                              : context.t('仅云端存储', 'Cloud only')
                        else
                          context.t('上次未传完', 'Upload incomplete'),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(
                        color: ready ? colors.text3 : colors.warning,
                        fontFeatures: _tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.s),
              Tooltip(
                message: !ready
                    ? context.t('上次未传完', 'Upload incomplete')
                    : cached
                        ? context.t('本地已缓存', 'Cached locally')
                        : context.t('仅云端存储', 'Cloud only'),
                child: Icon(
                  !ready
                      ? AppIcons.overdue
                      : cached
                          ? AppIcons.checkCircleOutline
                          : AppIcons.transfers(),
                  size: 16,
                  color: !ready
                      ? colors.warning
                      : cached
                          ? colors.success
                          : colors.text3,
                ),
              ),
            ],
          ),
          if (activeDownload != null) ...[
            const SizedBox(height: Space.m),
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: LinearProgressIndicator(
                minHeight: 3.5,
                backgroundColor: colors.fill,
                color: colors.accentFill,
                value: activeDownload.total == 0 && activeDownload.phase == TransferPhase.active
                    ? null
                    : activeDownload.fraction,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              [
                activeDownload.phase == TransferPhase.queued
                    ? context.t('排队等待下载', 'Queued')
                    : context.t('下载中', 'Downloading'),
                if (dlPct.isNotEmpty) dlPct,
                if (activeDownload.total > 0)
                  '${formatFileSize(activeDownload.done)} / ${formatFileSize(activeDownload.total)}',
                if (dlRate.isNotEmpty) dlRate,
                if (dlEta.isNotEmpty) dlEta,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.style.copyWith(
                color: colors.accent,
                fontFeatures: _tabularFigures,
              ),
            ),
          ],
          const SizedBox(height: Space.m),
          Divider(height: 1, color: colors.separator),
          const SizedBox(height: Space.s),
          Row(
            children: [
              const Spacer(),
              if (ready && activeDownload != null)
                TextButton(
                  key: Key('transfer-cancel-file-${file.id}'),
                  style: compactTextBtn,
                  onPressed: sync == null ? null : () => sync.cancelTransfer(activeDownload.id),
                  child: Text(context.t('取消', 'Cancel')),
                )
              else if (ready) ...[
                if (kIsWeb)
                  OutlinedButton.icon(
                    key: Key('transfer-open-${file.id}'),
                    style: compactOutlineBtn,
                    onPressed: sync == null
                        ? null
                        : () async {
                            final res = await sync.saveFileToDevice(file, directToDownloads: true);
                            if (context.mounted) {
                              showFileSaveSnackBar(context, sync, file, res);
                            }
                          },
                    icon: Icon(AppIcons.download, size: 14),
                    label: Text(context.t('下载', 'Download')),
                  )
                else ...[
                  TextButton(
                    key: Key('transfer-open-${file.id}'),
                    style: compactTextBtn,
                    onPressed: sync == null
                        ? null
                        : () async {
                            final message = await sync.openSavedFile(file);
                            if (message != null && context.mounted) {
                              ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
                            }
                          },
                    child: Text(context.t('打开', 'Open')),
                  ),
                  if (supportsDesktopSaveDialog) ...[
                    const SizedBox(width: 4),
                    TextButton(
                      key: Key('transfer-save-${file.id}'),
                      style: compactTextBtn,
                      onPressed: sync == null
                          ? null
                          : () async {
                              final res = await sync.saveFileToDevice(file, directToDownloads: false);
                              if (context.mounted) {
                                showFileSaveSnackBar(context, sync, file, res);
                              }
                            },
                      child: Text(context.t('另存为', 'Save as')),
                    ),
                  ],
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    key: Key('transfer-download-${file.id}'),
                    style: compactOutlineBtn,
                    onPressed: sync == null
                        ? null
                        : () async {
                            final res = await sync.saveFileToDevice(file, directToDownloads: true);
                            if (context.mounted) {
                              showFileSaveSnackBar(context, sync, file, res);
                            }
                          },
                    icon: Icon(AppIcons.download, size: 14),
                    label: Text(context.t('下载', 'Download')),
                  ),
                ],
              ] else if (sync != null) ...[
                OutlinedButton.icon(
                  key: Key('transfer-attach-${file.id}'),
                  style: compactOutlineBtn,
                  onPressed: () async {
                    final msg = await sync.reattachFileBytes(file);
                    if (msg != null && context.mounted) {
                      ScaffoldMessenger.maybeOf(
                        context,
                      )?.showSnackBar(SnackBar(content: Text(msg)));
                    }
                  },
                  icon: Icon(AppIcons.upload, size: 14),
                  label: Text(context.t('重新上传', 'Re-upload')),
                ),
                const SizedBox(width: 4),
                IconButton(
                  key: Key('transfer-delete-${file.id}'),
                  tooltip: context.t('移入回收站', 'Move to Trash'),
                  iconSize: 15,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: () => sync.trashItem(file.id),
                  icon: Icon(AppIcons.trash(), color: colors.text3),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _IssueBanner extends StatelessWidget {
  const _IssueBanner({
    required this.issues,
    required this.hasFailed,
    required this.isOffline,
    this.onRetryAll,
    this.onReconnect,
  });

  final List<String> issues;
  final bool hasFailed;
  final bool isOffline;
  final VoidCallback? onRetryAll;
  final VoidCallback? onReconnect;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final tone = hasFailed ? colors.danger : colors.warning;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: DecoratedBox(
        key: const Key('transferIssueBanner'),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: colors.isDark ? 0.14 : 0.08),
          borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(color: tone.withValues(alpha: 0.30)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(AppIcons.overdue, size: 18, color: tone),
                  const SizedBox(width: Space.s),
                  Expanded(
                    child: Text(
                      context.t('传输诊断提示', 'Transfer Diagnostics'),
                      style: AppText.bodyStrong.style.copyWith(color: colors.text),
                    ),
                  ),
                  if (isOffline && onReconnect != null)
                    TextButton(
                      onPressed: onReconnect,
                      child: Text(context.t('立即重连', 'Reconnect')),
                    ),
                  if (hasFailed && onRetryAll != null)
                    TextButton(
                      onPressed: onRetryAll,
                      child: Text(context.t('全部重试', 'Retry all')),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              for (final issue in issues)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '• $issue',
                    style: AppText.caption.style.copyWith(color: colors.text2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
