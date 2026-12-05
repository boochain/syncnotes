import 'package:flutter/material.dart';

import '../app.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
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
              '这里列出已同步元数据的文件。分片上传、断点续传将在后续里程碑接入。',
              style: AppText.caption.style.copyWith(color: colors.text2),
            ),
          ),
          const SizedBox(height: Space.s),
          Expanded(
                child: files.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(Space.l),
                          child: Text(
                            '还没有文件。可在收件箱里添加文件并归入文件夹。',
                            textAlign: TextAlign.center,
                            style: AppText.caption.style.copyWith(color: colors.text3),
                          ),
                        ),
                      )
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
    );
  }
}
