import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../l10n/strings.dart';
import '../../pages/app_lock_dialog.dart';
import '../../platform/desktop.dart';
import '../../platform/file_pick.dart';
import '../../platform/support.dart';
import '../../sync/app_lock.dart';
import '../../sync/backup.dart';
import '../../sync/controller.dart';
import '../../sync/settings_prefs.dart';
import '../../theme/typography.dart';
import '../../update/updater.dart';
import '../../version.dart';
import '../../widgets/ui.dart';
import '../../widgets/user_avatar.dart';
import '../m3_auth.dart';
import '../m3_components.dart';
import '../m3_theme.dart';

/// Material 3 Expressive Settings (Android 16 / Pixel grouped preference lists).
///
/// Includes the explicit confirmation flow to switch back to the Legacy UI
/// (new M3 Expressive UI is enabled by default).
class M3SettingsPage extends StatefulWidget {
  const M3SettingsPage({super.key});

  @override
  State<M3SettingsPage> createState() => _M3SettingsPageState();
}

class _M3SettingsPageState extends State<M3SettingsPage> {
  Future<void> _selectUiMode(SyncNotesAppState? app, AppUiMode next) async {
    if (app == null || app.uiMode == next) return;
    app.setUiMode(next);
  }

  Future<void> _runWithFeedback(Future<String> Function() action) async {
    try {
      final msg = await action();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _changePassword(SyncController sync) async {
    final res = await showDialog<({String oldPassword, String newPassword})>(
      context: context,
      builder: (_) => const _M3ChangePasswordDialog(),
    );
    if (res == null || !mounted) return;
    if (res.newPassword.length < 8) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.t('新密码至少 8 位', 'Password must be at least 8 chars'))),
      );
      return;
    }
    await _runWithFeedback(() async {
      final doneMsg = context.t('密码已更新', 'Password updated');
      await sync.changePassword(currentPassword: res.oldPassword, newPassword: res.newPassword);
      return doneMsg;
    });
  }

  Future<void> _backup(SyncController sync) async {
    final msg = context.t('已保存备份包', 'Backup saved');
    final cancelMsg = context.t('已取消保存', 'Save cancelled');
    await _runWithFeedback(() async {
      final pack = await sync.createBackup();
      final saved = await sync.savePack(pack.bytes, pack.filename);
      return saved == null ? cancelMsg : '$msg: $saved';
    });
  }

  Future<void> _export(SyncController sync) async {
    final msg = context.t('已导出数据', 'Export saved');
    final cancelMsg = context.t('已取消保存', 'Save cancelled');
    await _runWithFeedback(() async {
      final pack = await sync.createExport();
      final saved = await sync.savePack(pack.bytes, pack.filename);
      return saved == null ? cancelMsg : '$msg: $saved';
    });
  }

  Future<void> _restore(SyncController sync) async {
    final ok = await showM3ConfirmDialog(
      context: context,
      icon: Icons.settings_backup_restore_rounded,
      title: context.t('从备份恢复', 'Restore from backup'),
      message: context.t(
        '将从 v0.9 备份 zip 恢复当前账号的数据并重新同步。',
        'Restores your account from a v0.9 backup zip and resyncs.',
      ),
      confirmLabel: context.t('选择备份 zip', 'Choose zip'),
    );
    if (!ok || !mounted) return;
    final picked = await sync.backupIo.pickZip();
    if (picked == null || !mounted) return;
    final doneMsg = context.t('备份已恢复并重新同步', 'Backup restored and resynced');
    await _runWithFeedback(() async {
      decodeBackupZip(picked.bytes);
      await sync.restoreFromBytes(picked.bytes);
      return doneMsg;
    });
  }

  Future<void> _importV08(SyncController sync) async {
    final ok = await showM3ConfirmDialog(
      context: context,
      icon: Icons.archive_outlined,
      title: context.t('导入 0.8 备份', 'Import v0.8 backup'),
      message: context.t(
        '将一份旧版 v0.8 导出的 zip 导入当前账号。',
        'Imports a legacy v0.8 export zip into your current account.',
      ),
      confirmLabel: context.t('选择 zip', 'Choose zip'),
    );
    if (!ok || !mounted) return;
    final picked = await sync.backupIo.pickZip();
    if (picked == null || !mounted) return;
    final doneMsg = context.t('已导入 v0.8 数据并重新同步', 'Imported v0.8 backup');
    await _runWithFeedback(() async {
      await sync.importV08Bytes(picked.bytes);
      return doneMsg;
    });
  }

  Future<void> _newRecoveryCode(SyncController sync) async {
    final pwd = await showDialog<String>(
      context: context,
      builder: (_) => const _M3NewRecoveryDialog(),
    );
    if (pwd == null || pwd.isEmpty || !mounted) return;
    try {
      final code = await sync.newRecoveryCode(pwd);
      if (mounted) await showM3RecoveryCodeDialog(context, code);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _clearPin(SyncController sync) async {
    final ok = await showM3ConfirmDialog(
      context: context,
      icon: Icons.gpp_maybe_outlined,
      destructive: true,
      title: context.t('清除服务器指纹', 'Reset server fingerprint'),
      message: context.t(
        '清除本地固定的服务器公钥指纹并立即重新连接。',
        'Clears the pinned server fingerprint and reconnects.',
      ),
      confirmLabel: context.t('清除并重连', 'Reset & reconnect'),
    );
    if (!ok || !mounted) return;
    final doneMsg = context.t('已重置并重新固定服务器指纹', 'Server fingerprint reset');
    await _runWithFeedback(() async {
      await sync.clearServerPin();
      return doneMsg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    final sync = AppScope.maybeOf(context);
    final compact = M3Tokens.isCompact(context);
    final mode = app?.themeMode ?? ThemeMode.system;
    final font = app?.fontPreset ?? FontTokens.activePreset;
    final locale = app?.localeMode ?? AppLocaleMode.zh;
    final seed = app?.m3Seed ?? M3SeedPalette.googleBlue;
    final frostedPref = app?.m3Frosted ?? true;
    final isWindowsNative = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final lock = sync == null ? null : AppLock(sync.prefs);

    return ListView(
      key: const Key('m3PageSettings'),
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 28,
        compact ? 12 : 20,
        compact ? 16 : 28,
        M3Tokens.pageBottomPadding(context),
      ),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('设置', 'Settings'), style: tt.headlineMedium),
                const SizedBox(height: 16),

                // Account Hero Card
                if (sync != null) ...[
                  M3ExpressiveCard(
                    color: scheme.primaryContainer.withValues(alpha: scheme.brightness == Brightness.dark ? 0.34 : 0.48),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () async {
                                await showAvatarPickerDialog(context, sync);
                                if (mounted) setState(() {});
                              },
                              child: UserAvatar(
                                username: sync.session?.username,
                                avatarBytes: sync.userAvatarBytes,
                                avatarColorHex: sync.userAvatarColor,
                                size: 52,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(sync.session?.username ?? '—', style: tt.titleLarge),
                                  const SizedBox(height: 2),
                                  Text(
                                    sync.session?.serverUrl ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            M3SyncPill(sync: sync, compact: compact),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () {
                                final doneMsg = context.t('同步已完成', 'Sync complete');
                                unawaited(_runWithFeedback(() async {
                                  await sync.syncNow();
                                  return doneMsg;
                                }));
                              },
                              icon: const Icon(Icons.sync_rounded, size: 17),
                              label: OpticalText(context.t('立即同步', 'Sync now')),
                            ),
                            OutlinedButton.icon(
                              onPressed: () {
                                final doneMsg = context.t('已触发重新连接', 'Reconnecting…');
                                unawaited(_runWithFeedback(() async {
                                  await sync.reconnect(manual: true);
                                  return doneMsg;
                                }));
                              },
                              icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                              label: OpticalText(context.t('重新连接', 'Reconnect')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // 3-Way UI Style Switcher (immediately visible above the fold!)
                M3GroupedList(
                  title: context.t('界面风格', 'Interface Style'),
                  footer: context.t(
                    '默认启用 Material 3 Expressive 界面；可随时在 Material 3、Apple 风格与经典旧版之间自由切换，所有数据保持同步。',
                    'Switch freely anytime between Material 3 Expressive, Apple HIG, and Classic UI. All data stays synced.',
                  ),
                  children: [
                    Padding(
                      key: const Key('m3UiModeSwitcher'),
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('选择界面语言', 'Active Design System'), style: tt.titleSmall),
                          const SizedBox(height: 10),
                          M3EConnectedButtonGroup<AppUiMode>(
                            selected: app?.uiMode ?? AppUiMode.m3Expressive,
                            tonal: true,
                            onSelected: (v) => unawaited(_selectUiMode(app, v)),
                            options: [
                              M3EButtonOption(
                                key: const Key('uiMode-m3'),
                                value: AppUiMode.m3Expressive,
                                label: context.t('Material 3', 'Material 3'),
                              ),
                              M3EButtonOption(
                                key: const Key('uiMode-apple'),
                                value: AppUiMode.apple,
                                label: context.t('Apple 风格', 'Apple HIG'),
                              ),
                              M3EButtonOption(
                                key: const Key('uiMode-legacy'),
                                value: AppUiMode.legacy,
                                label: context.t('经典旧版', 'Classic'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // Material 3 Expressive Personalization
                M3GroupedList(
                  title: context.t('Material 3 外观与毛玻璃', 'Material 3 Appearance & Frost'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('明暗主题', 'Theme'), style: tt.titleSmall),
                          const SizedBox(height: 10),
                          M3EConnectedButtonGroup<ThemeMode>(
                            selected: mode,
                            tonal: true,
                            onSelected: (v) => app?.setThemeMode(v),
                            options: [
                              M3EButtonOption(value: ThemeMode.system, label: context.t('跟随系统', 'System')),
                              M3EButtonOption(value: ThemeMode.light, label: context.t('浅色', 'Light')),
                              M3EButtonOption(value: ThemeMode.dark, label: context.t('深色', 'Dark')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('Material You 主题色盘', 'Material You Palette'), style: tt.titleSmall),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final p in M3SeedPalette.values)
                                InkWell(
                                  key: Key('m3Seed-${p.name}'),
                                  borderRadius: BorderRadius.circular(M3Tokens.rPill),
                                  onTap: () => app?.setM3Seed(p),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: seed == p ? scheme.secondaryContainer : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                                      borderRadius: BorderRadius.circular(M3Tokens.rPill),
                                      border: seed == p ? Border.all(color: scheme.primary, width: 1.5) : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 14,
                                          height: 14,
                                          decoration: BoxDecoration(color: m3SeedColor(p), shape: BoxShape.circle),
                                        ),
                                        const SizedBox(width: 7),
                                        OpticalText(
                                          m3SeedLabel(p),
                                          style: tt.labelMedium ?? const TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SwitchListTile(
                      key: const Key('m3FrostedSwitch'),
                      secondary: const Icon(Icons.blur_on_rounded),
                      title: Text(context.t('毛玻璃悬浮层效果', 'Frosted glass surfaces')),
                      subtitle: Text(
                        isWindowsNative
                            ? context.t('Windows 端已自动使用哑光材质以保持雪花屏防护稳定', 'Automatically matte on Windows to preserve rendering stability')
                            : context.t('为悬浮导航栏、快速输入条与浮层启用高斯毛玻璃模糊', 'Gaussian frosted blur on floating docks and bars'),
                      ),
                      value: !isWindowsNative && frostedPref,
                      onChanged: isWindowsNative ? null : (v) => app?.setM3Frosted(v),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('语言 / Language', 'Language / 语言'), style: tt.titleSmall),
                          const SizedBox(height: 8),
                          M3EConnectedButtonGroup<AppLocaleMode>(
                            selected: locale,
                            tonal: true,
                            onSelected: (v) => app?.setLocaleMode(v),
                            options: [
                              const M3EButtonOption(value: AppLocaleMode.zh, label: '简体中文'),
                              const M3EButtonOption(value: AppLocaleMode.en, label: 'English'),
                              M3EButtonOption(value: AppLocaleMode.system, label: context.t('系统', 'System')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('软件字体', 'App Font'), style: tt.titleSmall),
                          const SizedBox(height: 8),
                          M3EConnectedButtonGroup<AppFontPreset>(
                            selected: font,
                            tonal: true,
                            onSelected: (v) => app?.setFontPreset(v),
                            options: [
                              M3EButtonOption(value: AppFontPreset.noto, label: context.t('思源黑体', 'Noto Sans')),
                              M3EButtonOption(value: AppFontPreset.wenkai, label: context.t('霞鹜文楷', 'WenKai')),
                              M3EButtonOption(value: AppFontPreset.system, label: context.t('系统原生', 'System')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (sync != null && !kIsWeb)
                      ListTile(
                        leading: const Icon(Icons.wallpaper_rounded),
                        title: Text(context.t('背景壁纸', 'Wallpaper')),
                        subtitle: Text(
                          sync.appSettings.wallpaperPath == null
                              ? context.t('未设置', 'None')
                              : sync.appSettings.wallpaperPath!.split(RegExp(r'[/\\]')).last,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (sync.appSettings.wallpaperPath != null)
                              TextButton(
                                onPressed: () async {
                                  await sync.appSettings.setWallpaper(null);
                                  app?.notifyWallpaperChanged();
                                  if (mounted) setState(() {});
                                },
                                child: OpticalText(context.t('清除', 'Clear')),
                              ),
                            FilledButton.tonal(
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.maybeOf(context);
                                PickedFile? file;
                                try {
                                  file = await pickSinglePlatformFile(
                                    acceptedTypeGroups: [
                                      XTypeGroup(
                                        label: tr('图片', 'Images'),
                                        extensions: const ['png', 'jpg', 'jpeg', 'webp'],
                                        mimeTypes: const ['image/*'],
                                      ),
                                    ],
                                  );
                                  if (file == null || file.path == null || file.path!.isEmpty) return;
                                  final durable = await file.persistForApp('wallpapers') ?? file.path;
                                  await sync.appSettings.setWallpaper(durable);
                                  app?.notifyWallpaperChanged();
                                  if (mounted) setState(() {});
                                } catch (e) {
                                  if (mounted) {
                                    messenger?.showSnackBar(SnackBar(content: Text('$e')));
                                  }
                                } finally {
                                  await file?.cleanupTemporary();
                                }
                              },
                              child: OpticalText(context.t('选择', 'Choose')),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 20),

                // Hot Update
                ListenableBuilder(
                  listenable: UpdateService.instance,
                  builder: (ctx, _) {
                    final up = UpdateService.instance;
                    final downloading = up.phase == UpdatePhase.downloading;
                    final pct = (up.progress * 100).clamp(0, 100).round();
                    return M3GroupedList(
                      title: context.t('版本与热更新', 'Updates'),
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              leading: const Icon(Icons.system_update_outlined),
                              title: Text('SyncNotes v$appVersion'),
                              subtitle: Text(
                                up.message ?? context.t('优先通过当前服务器高速热更新', 'Fast updates via your server or GitHub'),
                              ),
                              trailing: downloading
                                  ? FilledButton.tonal(
                                      onPressed: null,
                                      child: OpticalText(
                                        up.progress > 0 ? '$pct%' : context.t('下载中…', 'Downloading…'),
                                      ),
                                    )
                                  : up.phase == UpdatePhase.available
                                      ? FilledButton(
                                          onPressed: () => unawaited(up.applyUpdate()),
                                          child: OpticalText(context.t('更新 v${up.available!.version}', 'Update')),
                                        )
                                      : FilledButton.tonal(
                                          onPressed: up.phase == UpdatePhase.checking
                                              ? null
                                              : () => unawaited(up.checkForUpdates(serverUrl: sync?.session?.serverUrl)),
                                          child: OpticalText(
                                            up.phase == UpdatePhase.checking
                                                ? context.t('检查中…', 'Checking…')
                                                : context.t('检查更新', 'Check'),
                                          ),
                                        ),
                            ),
                            if (downloading)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(M3Tokens.rPill),
                                  child: LinearProgressIndicator(
                                    minHeight: 4,
                                    value: up.progress > 0 ? up.progress : null,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),

                if (sync != null) ...[
                  const SizedBox(height: 20),
                  M3GroupedList(
                    title: context.t('通知与数据管理', 'Notifications & Data'),
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.notifications_outlined),
                        title: Text(context.t('本地提醒通知', 'Local reminders')),
                        value: sync.appSettings.notificationsEnabled,
                        onChanged: (v) async {
                          await sync.appSettings.setNotificationsEnabled(v);
                          if (mounted) setState(() {});
                        },
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.mark_email_read_outlined),
                        title: Text(context.t('跨设备同步已读状态', 'Global read state')),
                        value: sync.appSettings.globalRead,
                        onChanged: (v) async {
                          await sync.appSettings.setGlobalRead(v);
                          if (mounted) setState(() {});
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.backup_outlined),
                        title: Text(context.t('备份全部数据', 'Backup account')),
                        subtitle: Text(context.t('打包完整账号数据到本地 zip', 'Save full account archive to device')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(_backup(sync)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.ios_share_rounded),
                        title: Text(context.t('导出本地快照', 'Export local snapshot')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(_export(sync)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.settings_backup_restore_rounded),
                        title: Text(context.t('从备份恢复', 'Restore backup')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(_restore(sync)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.archive_outlined),
                        title: Text(context.t('导入 v0.8 备份', 'Import v0.8 backup')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(_importV08(sync)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.cleaning_services_outlined),
                        title: Text(context.t('清缓存并重新同步', 'Clear cache & resync')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          final doneMsg = context.t('缓存已清理并重新同步', 'Cache cleared and resynced');
                          unawaited(_runWithFeedback(() async {
                            await sync.clearCacheAndResync();
                            return doneMsg;
                          }));
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  M3GroupedList(
                    title: context.t('安全', 'Security'),
                    children: [
                      if (lock != null) ...[
                        SwitchListTile(
                          secondary: const Icon(Icons.lock_outline_rounded),
                          title: Text(context.t('设备应用锁 PIN', 'Device App Lock PIN')),
                          value: lock.enabled,
                          onChanged: (_) async {
                            final changed = await showAppLockDialog(
                              context,
                              lock: lock,
                              action: lock.enabled ? AppLockAction.remove : AppLockAction.set,
                            );
                            if (changed && mounted) setState(() {});
                          },
                        ),
                        if (lock.enabled)
                          ListTile(
                            leading: const Icon(Icons.pin_outlined),
                            title: Text(context.t('修改应用锁 PIN', 'Change App Lock PIN')),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () async {
                              final changed = await showAppLockDialog(
                                context,
                                lock: lock,
                                action: AppLockAction.change,
                              );
                              if (changed && mounted) setState(() {});
                            },
                          ),
                      ],
                      ListTile(
                        leading: const Icon(Icons.password_rounded),
                        title: Text(context.t('修改密码', 'Change password')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(_changePassword(sync)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.key_rounded),
                        title: Text(context.t('重新生成恢复码', 'Regenerate recovery code')),
                        subtitle: Text(context.t('旧恢复码会立即失效', 'Invalidates previous recovery code')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(_newRecoveryCode(sync)),
                      ),
                      ListTile(
                        leading: const Icon(Icons.fingerprint_rounded),
                        title: Text(context.t('服务器传输指纹', 'Transport fingerprint')),
                        subtitle: Text(
                          sync.session?.transportPin ?? '—',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                        ),
                        trailing: sync.pinChallenge != null
                            ? FilledButton(
                                onPressed: sync.acceptNewPin,
                                child: OpticalText(context.t('信任新指纹', 'Trust')),
                              )
                            : TextButton(
                                onPressed: () => unawaited(_clearPin(sync)),
                                child: OpticalText(context.t('重置', 'Reset'), style: TextStyle(color: scheme.error)),
                              ),
                      ),
                    ],
                  ),
                ],

                if (isDesktop && sync != null) ...[
                  const SizedBox(height: 20),
                  M3GroupedList(
                    title: context.t('桌面窗口与托盘', 'Desktop Window & Tray'),
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.minimize_rounded),
                        title: Text(context.t('关闭按钮最小化到托盘', 'Close to system tray')),
                        value: sync.appSettings.closeToTray,
                        onChanged: (v) async {
                          await sync.appSettings.setCloseToTray(v);
                          if (v) await DesktopShell.instance.ensureTray();
                          await DesktopShell.instance.applyClosePolicy();
                          if (mounted) setState(() {});
                        },
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.power_settings_new_rounded),
                        title: Text(context.t('开机自动启动', 'Launch at login')),
                        value: sync.appSettings.autoStart,
                        onChanged: (v) async {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          final failMsg = context.t('无法修改开机自启设置', 'Could not update launch at login');
                          final ok = await DesktopShell.setAutoStart(v);
                          if (ok) {
                            await sync.appSettings.setAutoStart(v);
                          } else if (mounted) {
                            messenger?.showSnackBar(SnackBar(content: Text(failMsg)));
                          }
                          if (mounted) setState(() {});
                        },
                      ),
                    ],
                  ),
                ],

                if (sync != null) ...[
                  const SizedBox(height: 20),
                  M3GroupedList(
                    children: [
                      ListTile(
                        key: const Key('m3SignOut'),
                        leading: Icon(Icons.logout_rounded, color: scheme.error),
                        title: Text(context.t('退出登录', 'Sign out'), style: TextStyle(color: scheme.error)),
                        onTap: () async {
                          final ok = await showM3ConfirmDialog(
                            context: context,
                            icon: Icons.logout_rounded,
                            destructive: true,
                            title: context.t('退出登录', 'Sign out'),
                            message: context.t('退出后本机未同步数据可能会暂停上传，确认退出吗？', 'Sign out of this device?'),
                            confirmLabel: context.t('退出登录', 'Sign out'),
                          );
                          if (ok) await sync.logout();
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _M3ChangePasswordDialog extends StatefulWidget {
  const _M3ChangePasswordDialog();

  @override
  State<_M3ChangePasswordDialog> createState() => _M3ChangePasswordDialogState();
}

class _M3ChangePasswordDialogState extends State<_M3ChangePasswordDialog> {
  final _oldCtl = TextEditingController();
  final _newCtl = TextEditingController();
  bool _obscureOld = true;
  bool _obscureNew = true;

  @override
  void dispose() {
    _oldCtl.dispose();
    _newCtl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, (oldPassword: _oldCtl.text, newPassword: _newCtl.text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.t('修改密码', 'Change password')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _oldCtl,
            obscureText: _obscureOld,
            autofocus: true,
            decoration: InputDecoration(
              labelText: context.t('当前密码', 'Current password'),
              suffixIcon: IconButton(
                icon: Icon(_obscureOld ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                onPressed: () => setState(() => _obscureOld = !_obscureOld),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newCtl,
            obscureText: _obscureNew,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: context.t('新密码（至少 8 位）', 'New password (8+ chars)'),
              suffixIcon: IconButton(
                icon: Icon(_obscureNew ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                onPressed: () => setState(() => _obscureNew = !_obscureNew),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: OpticalText(context.t('取消', 'Cancel'))),
        FilledButton(onPressed: _submit, child: OpticalText(context.t('确认修改', 'Update'))),
      ],
    );
  }
}

class _M3NewRecoveryDialog extends StatefulWidget {
  const _M3NewRecoveryDialog();

  @override
  State<_M3NewRecoveryDialog> createState() => _M3NewRecoveryDialogState();
}

class _M3NewRecoveryDialogState extends State<_M3NewRecoveryDialog> {
  final _pwdCtl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _pwdCtl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, _pwdCtl.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.key_rounded),
      title: Text(context.t('重新生成恢复码', 'Regenerate recovery code')),
      content: TextField(
        controller: _pwdCtl,
        obscureText: _obscure,
        autofocus: true,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: context.t('输入当前密码以确认', 'Current password'),
          helperText: context.t('旧恢复码将立即失效', 'Previous recovery code becomes invalid'),
          suffixIcon: IconButton(
            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: OpticalText(context.t('取消', 'Cancel'))),
        FilledButton(onPressed: _submit, child: OpticalText(context.t('生成', 'Generate'))),
      ],
    );
  }
}
