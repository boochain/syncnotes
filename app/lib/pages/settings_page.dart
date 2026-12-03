import 'package:flutter/material.dart';

import '../app.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../version.dart';
import '../widgets/overlay_card.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final insets = PageInsets.of(context, includeTop: true);
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    return Padding(
      padding: insets,
      child: Material(
        key: const Key('pageSettings'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: ListView(
            children: [
              Text('设置', style: AppText.headline.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '外观、账号、同步与备份将在后续里程碑接入。材质使用毛玻璃，不再提供液态玻璃或流体背景选项。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.l),
              Text('外观', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Wrap(
                spacing: Space.s,
                children: [
                  _themeChip(context, app, ThemeMode.system, '跟随系统'),
                  _themeChip(context, app, ThemeMode.light, '浅色'),
                  _themeChip(context, app, ThemeMode.dark, '深色'),
                ],
              ),
              const SizedBox(height: Space.l),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  key: const Key('settingsExampleDialog'),
                  onPressed: () => showOverlayCard<void>(
                    context: context,
                    builder: (context) => OverlayCard(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('示例对话框', style: AppText.title.style.copyWith(color: colors.text)),
                          const SizedBox(height: Space.s),
                          Text(
                            '局部浮层使用浅遮罩和实心卡片，而不是重模糊。',
                            style: AppText.body.style.copyWith(color: colors.text2),
                          ),
                          const SizedBox(height: Space.m),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('关闭'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  child: const Text('打开示例对话框'),
                ),
              ),
              const SizedBox(height: Space.xl),
              Text(
                '版本 $appVersion · v0.9 重写基础（开发中）',
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _themeChip(BuildContext context, SyncNotesAppState? app, ThemeMode mode, String label) {
    final selected = (app?.themeMode ?? ThemeMode.system) == mode;
    return ChoiceChip(
      key: Key('theme-$mode'),
      label: Text(label),
      selected: selected,
      onSelected: app == null ? null : (_) => app.setThemeMode(mode),
    );
  }
}
