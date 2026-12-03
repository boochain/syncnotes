import 'package:flutter/material.dart';

import '../app.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final insets = PageInsets.of(context, includeTop: true);
    final sync = AppScope.maybeOf(context);
    final files = (sync?.items.values ?? const <Item>[])
        .where((i) => i.type == 'file' && i.lifecycle == Lifecycle.active)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return Padding(
      padding: insets,
      child: Material(
        key: const Key('pageTransfers'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: SizedBox.expand(
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('传输', style: AppText.headline.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '这里列出已同步元数据的文件。分片上传、断点续传将在后续里程碑接入。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
              Expanded(
                child: files.isEmpty
                    ? Text('还没有文件。可在收件箱里添加文件并归入文件夹。', style: AppText.caption.style.copyWith(color: colors.text3))
                    : ListView.separated(
                        itemCount: files.length,
                        separatorBuilder: (context, index) => Divider(height: 1, color: colors.separator),
                        itemBuilder: (context, i) {
                          final file = files[i];
                          final size = formatFileSize(file.fileSize);
                          return ListTile(
                            key: Key('transfer-${file.id}'),
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(typeIcon('file'), color: colors.text2),
                            title: Text(file.displayTitle, style: AppText.body.style.copyWith(color: colors.text)),
                            subtitle: Text(
                              [
                                if (size.isNotEmpty) size,
                                if (file.pending) '待同步',
                                '仅元数据',
                              ].join(' · '),
                              style: AppText.caption.style.copyWith(color: colors.text3),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}
