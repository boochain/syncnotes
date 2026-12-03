import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

class CalendarPage extends StatelessWidget {
  const CalendarPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final insets = PageInsets.of(context, includeTop: true);
    return Padding(
      padding: insets,
      child: Material(
        key: const Key('pageCalendar'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('日历', style: AppText.headline.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '这是 SyncNotes 自己的日历，不读取系统日历、不申请日历权限。月 / 周 / 年 / 议程、订阅、重要日与倒数将在后续里程碑接入。提醒使用应用内本地通知。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
