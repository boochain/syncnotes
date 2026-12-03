import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final insets = PageInsets.of(context, includeTop: true);
    return Padding(
      padding: insets,
      child: Material(
        key: const Key('pageTrash'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('回收站', style: AppText.headline.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '删除的内容会先进入回收站，支持恢复与彻底删除。将在备份与回收站里程碑接入。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
