import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

class TransfersPage extends StatelessWidget {
  const TransfersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final insets = PageInsets.of(context, includeTop: true);
    return Padding(
      padding: insets,
      child: Material(
        key: const Key('pageTransfers'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('传输', style: AppText.headline.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '文件分片上传、断点续传与传输队列将在收件箱与文件里程碑接入。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
