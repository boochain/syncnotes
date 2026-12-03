import 'package:flutter/material.dart';

import '../app.dart';
import '../sync/controller.dart';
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
    final sync = AppScope.maybeOf(context);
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
                '材质使用毛玻璃，不再提供液态玻璃或流体背景选项。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              if (sync != null) ...[
                const SizedBox(height: Space.l),
                Text('账号与同步', style: AppText.title.style.copyWith(color: colors.text)),
                const SizedBox(height: Space.s),
                Text('用户  ${sync.session?.username ?? '—'}', style: AppText.body.style.copyWith(color: colors.text)),
                Text('服务器  ${sync.session?.serverUrl ?? '—'}', style: AppText.body.style.copyWith(color: colors.text2)),
                Text(
                  '传输指纹  ${sync.session?.transportPin ?? '—'}',
                  key: const Key('settingsTransportPin'),
                  style: AppText.caption.style.copyWith(color: colors.text3),
                ),
                if (sync.statusDetail != null)
                  Text(sync.statusDetail!, style: AppText.caption.style.copyWith(color: colors.text3)),
                if (sync.pinChallenge != null) ...[
                  const SizedBox(height: Space.s),
                  FilledButton(
                    key: const Key('settingsAcceptPin'),
                    onPressed: sync.acceptNewPin,
                    child: const Text('接受新的服务器指纹并重连'),
                  ),
                ],
                const SizedBox(height: Space.m),
                Wrap(
                  spacing: Space.s,
                  runSpacing: Space.s,
                  children: [
                    OutlinedButton(
                      key: const Key('settingsChangePassword'),
                      onPressed: () => _promptChangePassword(context, sync),
                      child: const Text('修改密码'),
                    ),
                    OutlinedButton(
                      key: const Key('settingsNewRecovery'),
                      onPressed: () => _promptNewRecovery(context, sync),
                      child: const Text('重新生成恢复码'),
                    ),
                    OutlinedButton(
                      key: const Key('settingsSyncNow'),
                      onPressed: sync.syncNow,
                      child: const Text('立即同步'),
                    ),
                    FilledButton(
                      key: const Key('settingsLogout'),
                      onPressed: sync.logout,
                      child: const Text('退出登录'),
                    ),
                  ],
                ),
              ],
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
                '版本 $appVersion · v0.9 重写（M1 认证与同步）',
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

Future<void> _promptChangePassword(BuildContext context, SyncController sync) async {
  final current = TextEditingController();
  final next = TextEditingController();
  try {
    final ok = await showOverlayCard<bool>(
      context: context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('修改密码', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.m),
              TextField(
                key: const Key('changePasswordCurrent'),
                controller: current,
                obscureText: true,
                decoration: const InputDecoration(labelText: '当前密码'),
              ),
              const SizedBox(height: Space.s),
              TextField(
                key: const Key('changePasswordNext'),
                controller: next,
                obscureText: true,
                decoration: const InputDecoration(labelText: '新密码'),
              ),
              const SizedBox(height: Space.m),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                  FilledButton(
                    key: const Key('changePasswordSubmit'),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (ok == true) {
      await sync.changePassword(currentPassword: current.text, newPassword: next.text);
    }
  } finally {
    current.dispose();
    next.dispose();
  }
}

Future<void> _promptNewRecovery(BuildContext context, SyncController sync) async {
  final password = TextEditingController();
  try {
    final ok = await showOverlayCard<bool>(
      context: context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('重新生成恢复码', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text('旧恢复码将立即失效。请输入当前密码。', style: AppText.body.style.copyWith(color: colors.text2)),
              const SizedBox(height: Space.m),
              TextField(
                key: const Key('newRecoveryPassword'),
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: '当前密码'),
              ),
              const SizedBox(height: Space.m),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                  FilledButton(
                    key: const Key('newRecoverySubmit'),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('生成'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (ok != true || !context.mounted) return;
    final code = await sync.newRecoveryCode(password.text);
    if (!context.mounted) return;
    await showOverlayCard<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('请立刻保存新的恢复码', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.m),
              SelectableText(code, key: const Key('newRecoveryValue'), style: AppText.title.style),
              const SizedBox(height: Space.m),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('已保存'),
                ),
              ),
            ],
          ),
        );
      },
    );
  } finally {
    password.dispose();
  }
}
