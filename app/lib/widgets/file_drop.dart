import 'package:cross_file/cross_file.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../platform/support.dart';
import '../sync/controller.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

/// 桌面：把文件拖进窗口 → 创建文件条目（仅元数据，字节通道尚未接入）。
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

  bool get _enabled => widget.enabled ?? isDesktop;

  /// 处理拖进来的文件（测试也直接调用）。返回成功添加的条目数。
  Future<int> handleFiles(List<XFile> files, {SyncController? sync}) async {
    if (widget.onDropped != null) return widget.onDropped!(files);
    final controller = sync ?? widget.sync ?? AppScope.maybeOf(context);
    if (controller == null) return 0;
    var count = 0;
    for (final f in files) {
      int? len;
      try {
        len = await f.length();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法读取 ${f.name}（文件夹暂不支持拖放）')),
          );
        }
        continue;
      }
      String? mime;
      try {
        mime = f.mimeType;
      } catch (_) {}
      await controller.createFile(name: f.name, size: len, mime: mime);
      count++;
    }
    if (mounted && count > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已添加 $count 个文件条目（仅元数据，字节通道尚未接入）')),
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
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: colors.accent.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(CupertinoIcons.arrow_down_doc, size: 28, color: colors.accent),
                      ),
                      const SizedBox(height: Space.m),
                      Text('松开以添加文件', style: AppText.title.style.copyWith(color: colors.text)),
                      const SizedBox(height: Space.xs),
                      Text('仅保存文件名与大小，内容稍后才能同步', style: AppText.caption.style.copyWith(color: colors.text3)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
