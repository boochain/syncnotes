import 'package:cross_file/cross_file.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../platform/support.dart';
import '../sync/controller.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

/// 桌面：把文件拖进窗口 → 读取字节并排队上传。
class FileDropZone extends StatefulWidget {
  const FileDropZone({super.key, required this.child, this.enabled, this.sync, this.onDropped});

  final Widget child;
  final bool? enabled;
  final SyncController? sync;
  final Future<int> Function(List<XFile> files)? onDropped;

  @override
  State<FileDropZone> createState() => FileDropZoneState();
}

class FileDropZoneState extends State<FileDropZone> {
  bool _over = false;

  bool get _enabled => widget.enabled ?? (isDesktop || kIsWeb);

  /// 处理拖进来的文件（测试也直接调用）。返回成功开始上传的条目数。
  Future<int> handleFiles(List<XFile> files, {SyncController? sync}) async {
    if (widget.onDropped != null) return widget.onDropped!(files);
    final controller = sync ?? widget.sync ?? AppScope.maybeOf(context);
    if (controller == null) return 0;
    var count = 0;
    for (final f in files) {
      try {
        await controller.ingestXFile(f);
        count++;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(context.t('无法读取 ${f.name}（暂不支持拖放文件夹）', 'Could not read ${f.name}'))),
          );
        }
      }
    }
    if (mounted && count > 0) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            context.t('正在上传 $count 个文件', 'Uploading $count file(s)'),
          ),
        ),
      );
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;
    final colors = AppColors.ofContext(context);
    return DropTarget(
      onDragEntered: (_) => setState(() => _over = true),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: (d) {
        setState(() => _over = false);
        handleFiles(d.files);
      },
      child: Stack(children: [
        widget.child,
        if (_over)
          Positioned.fill(
            child: IgnorePointer(
              child: Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: const EdgeInsets.all(Space.m),
                  child: DecoratedBox(
                    key: const Key('dropOverlay'),
                    decoration: BoxDecoration(
                      color: colors.elevated.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(Radii.card),
                      border: Border.all(color: colors.accent.withValues(alpha: 0.85), width: 2),
                      boxShadow: [
                        BoxShadow(color: colors.scrim.withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 8)),
                      ],
                    ),
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(AppIcons.upload, size: 36, color: colors.accent),
                        const SizedBox(height: Space.m),
                        Text(context.t('松开即可上传文件', 'Drop files to upload'), style: AppText.title.style.copyWith(color: colors.text)),
                        const SizedBox(height: Space.xs),
                        Text(context.t('支持多选，自动断点续传', 'Multiple files supported with auto-resume'), style: AppText.caption.style.copyWith(color: colors.text3)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
