import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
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
import '../apple_auth.dart';
import '../apple_components.dart';
import '../apple_theme.dart';

/// Authentic macOS System Settings / iOS Settings grouped page with instant
/// 3-way UI Style Switcher (Material 3 Expressive / Apple HIG / Classic).
class AppleSettingsPage extends StatefulWidget {
  const AppleSettingsPage({super.key});

  @override
  State<AppleSettingsPage> createState() => _AppleSettingsPageState();
}

class _AppleSettingsPageState extends State<AppleSettingsPage> {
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
    final oldCtl = TextEditingController();
    final newCtl = TextEditingController();
    final res = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('修改密码', 'Change Password')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: oldCtl,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(labelText: ctx.t('当前密码', 'Current password')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: newCtl,
              obscureText: true,
              decoration: InputDecoration(labelText: ctx.t('新密码（至少 8 位）', 'New password (8+ chars)')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: OpticalText(ctx.t('取消', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, (oldCtl.text, newCtl.text)),
            child: OpticalText(ctx.t('确认修改', 'Update')),
          ),
        ],
      ),
    );
    oldCtl.dispose();
    newCtl.dispose();
    if (res == null || !mounted) return;
    if (res.$2.length < 8) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.t('新密码至少 8 位', 'Password must be at least 8 chars'))),
      );
      return;
    }
    await _runWithFeedback(() async {
      final done = context.t('密码已更新', 'Password updated');
      await sync.changePassword(currentPassword: res.$1, newPassword: res.$2);
      return done;
    });
  }

  Future<void> _newRecoveryCode(SyncController sync) async {
    final pwd = await showAppleTextPrompt(
      context: context,
      title: context.t('重新生成恢复码', 'Regenerate Recovery Code'),
      hint: context.t('输入当前密码确认', 'Enter current password'),
      confirmLabel: context.t('生成', 'Generate'),
    );
    if (pwd == null || pwd.isEmpty || !mounted) return;
    try {
      final code = await sync.newRecoveryCode(pwd);
      if (mounted) await showAppleRecoveryCodeDialog(context, code);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
      }
    }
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
    final ok = await showAppleConfirmDialog(
      context: context,
      title: context.t('从备份恢复', 'Restore Backup'),
      message: context.t('从 v0.9 备份 zip 恢复当前账号并重新同步。', 'Restores from a v0.9 backup zip and resyncs.'),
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
    final ok = await showAppleConfirmDialog(
      context: context,
      title: context.t('导入 v0.8 备份', 'Import v0.8 Backup'),
      message: context.t('导入旧版 v0.8 导出的 zip 到当前账号。', 'Imports a legacy v0.8 export zip into your account.'),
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

  Future<void> _clearPin(SyncController sync) async {
    final ok = await showAppleConfirmDialog(
      context: context,
      destructive: true,
      title: context.t('重置服务器指纹', 'Reset Server Fingerprint'),
      message: context.t('清除本地固定的服务器公钥指纹并重新连接。', 'Clears the pinned server fingerprint and reconnects.'),
      confirmLabel: context.t('重置并重连', 'Reset & Reconnect'),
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
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    final sync = AppScope.maybeOf(context);
    final compact = AppleTokens.isCompact(context);
    final mode = app?.themeMode ?? ThemeMode.system;
    final font = app?.fontPreset ?? FontTokens.activePreset;
    final locale = app?.localeMode ?? AppLocaleMode.zh;
    final uiMode = app?.uiMode ?? AppUiMode.apple;
    final appleAccent = app?.appleAccent ?? AppleAccent.blue;
    final frostedPref = app?.m3Frosted ?? true;
    final isWindowsNative = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final lock = sync == null ? null : AppLock(sync.prefs);

    return ListView(
      key: const Key('applePageSettings'),
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 28,
        compact ? 12 : 18,
        compact ? 16 : 28,
        AppleTokens.pageBottomPadding(context),
      ),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('设置', 'Settings'), style: tt.headlineMedium),
                const SizedBox(height: 14),

                // Apple ID style Account Card
                if (sync != null) ...[
                  AppleCard(
                    padding: const EdgeInsets.all(16),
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
                                    style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
                                  ),
                                ],
                              ),
                            ),
                            AppleSyncPill(sync: sync, compact: compact),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            AppleButton(
                              tone: AppleButtonTone.tinted,
                              icon: CupertinoIcons.arrow_2_circlepath,
                              label: context.t('立即同步', 'Sync Now'),
                              onPressed: () {
                                final doneMsg = context.t('同步已完成', 'Sync complete');
                                unawaited(_runWithFeedback(() async {
                                  await sync.syncNow();
                                  return doneMsg;
                                }));
                              },
                            ),
                            AppleButton(
                              tone: AppleButtonTone.gray,
                              icon: CupertinoIcons.wifi,
                              label: context.t('重新连接', 'Reconnect'),
                              onPressed: () {
                                final doneMsg = context.t('已触发重新连接', 'Reconnecting…');
                                unawaited(_runWithFeedback(() async {
                                  await sync.reconnect(manual: true);
                                  return doneMsg;
                                }));
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // 3-Way UI Style Switcher (Free instant switching!)
                AppleGroupedSection(
                  header: context.t('界面风格', 'Interface Style'),
                  footer: context.t(
                    '可随时在 Material 3 Expressive、Apple 风格与经典旧版之间自由切换，所有数据与同步状态保持一致。',
                    'Switch freely anytime between Material 3 Expressive, Apple HIG, and Classic UI.',
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('当前界面语言', 'Active Design System'), style: tt.titleSmall),
                          const SizedBox(height: 10),
                          AppleSlidingSegmented<AppUiMode>(
                            key: const Key('appleUiModeSwitcher'),
                            expand: true,
                            height: 36,
                            selected: uiMode,
                            onSelected: (v) => app?.setUiMode(v),
                            options: [
                              AppleSegmentOption(
                                key: const Key('uiMode-m3'),
                                value: AppUiMode.m3Expressive,
                                label: context.t('Material 3', 'Material 3'),
                              ),
                              AppleSegmentOption(
                                key: const Key('uiMode-apple'),
                                value: AppUiMode.apple,
                                label: context.t('Apple 风格', 'Apple HIG'),
                              ),
                              AppleSegmentOption(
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

                // Apple Appearance & Typography
                AppleGroupedSection(
                  header: context.t('外观与毛玻璃', 'Appearance & Vibrancy'),
                  dividerIndent: 56,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('外观模式', 'Theme'), style: tt.titleSmall),
                          const SizedBox(height: 8),
                          AppleSlidingSegmented<ThemeMode>(
                            selected: mode,
                            onSelected: (v) => app?.setThemeMode(v),
                            options: [
                              AppleSegmentOption(value: ThemeMode.system, label: context.t('自动', 'Auto')),
                              AppleSegmentOption(value: ThemeMode.light, label: context.t('浅色', 'Light')),
                              AppleSegmentOption(value: ThemeMode.dark, label: context.t('深色', 'Dark')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('强调色', 'Accent Color'), style: tt.titleSmall),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              for (final a in AppleAccent.values)
                                InkWell(
                                  key: Key('appleAccent-${a.name}'),
                                  borderRadius: BorderRadius.circular(AppleTokens.rPill),
                                  onTap: () => app?.setAppleAccent(a),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: appleAccent == a ? pal.accentTint : pal.fill,
                                      borderRadius: BorderRadius.circular(AppleTokens.rPill),
                                      border: appleAccent == a
                                          ? Border.all(color: pal.accent, width: 1.5)
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 13,
                                          height: 13,
                                          decoration: BoxDecoration(
                                            color: appleAccentColor(a, Theme.of(context).brightness),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        OpticalText(
                                          appleAccentLabel(a),
                                          style: (tt.labelMedium ?? const TextStyle(fontSize: 12.5)).copyWith(
                                            color: appleAccent == a ? pal.accent : pal.label,
                                            height: 1.2,
                                          ),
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
                    AppleListRow(
                      leading: AppleIconBadge(icon: CupertinoIcons.sparkles, color: pal.indigo),
                      title: context.t('高斯毛玻璃半透明效果', 'Frosted Vibrancy'),
                      subtitle: isWindowsNative
                          ? context.t('Windows 端自动使用哑光材质以保持渲染稳定', 'Matte on Windows for rendering stability')
                          : context.t('为侧栏、工具栏与底栏启用纯高斯毛玻璃', 'Pure Gaussian blur on toolbars & sidebars'),
                      trailing: CupertinoSwitch(
                        key: const Key('appleFrostedSwitch'),
                        value: !isWindowsNative && frostedPref,
                        onChanged: isWindowsNative ? null : (v) => app?.setM3Frosted(v),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('语言 / Language', 'Language / 语言'), style: tt.titleSmall),
                          const SizedBox(height: 8),
                          AppleSlidingSegmented<AppLocaleMode>(
                            selected: locale,
                            onSelected: (v) => app?.setLocaleMode(v),
                            options: [
                              const AppleSegmentOption(value: AppLocaleMode.zh, label: '简体中文'),
                              const AppleSegmentOption(value: AppLocaleMode.en, label: 'English'),
                              AppleSegmentOption(value: AppLocaleMode.system, label: context.t('系统', 'System')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(context.t('软件字体', 'Font'), style: tt.titleSmall),
                          const SizedBox(height: 8),
                          AppleSlidingSegmented<AppFontPreset>(
                            selected: font,
                            onSelected: (v) => app?.setFontPreset(v),
                            options: [
                              AppleSegmentOption(value: AppFontPreset.noto, label: context.t('思源黑体', 'Noto Sans')),
                              AppleSegmentOption(value: AppFontPreset.wenkai, label: context.t('霞鹜文楷', 'WenKai')),
                              AppleSegmentOption(value: AppFontPreset.system, label: context.t('系统原生', 'System')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (sync != null && !kIsWeb)
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.photo, color: pal.teal),
                        title: context.t('背景壁纸', 'Wallpaper'),
                        subtitle: sync.appSettings.wallpaperPath == null
                            ? context.t('未设置', 'None')
                            : sync.appSettings.wallpaperPath!.split(RegExp(r'[/\\]')).last,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (sync.appSettings.wallpaperPath != null)
                              AppleButton(
                                tone: AppleButtonTone.plain,
                                height: 30,
                                label: context.t('清除', 'Clear'),
                                onPressed: () async {
                                  await sync.appSettings.setWallpaper(null);
                                  app?.notifyWallpaperChanged();
                                  if (mounted) setState(() {});
                                },
                              ),
                            AppleButton(
                              tone: AppleButtonTone.tinted,
                              height: 30,
                              label: context.t('选择', 'Choose'),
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
                                  if (mounted) messenger?.showSnackBar(SnackBar(content: Text('$e')));
                                } finally {
                                  await file?.cleanupTemporary();
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 20),

                // Software Update
                ListenableBuilder(
                  listenable: UpdateService.instance,
                  builder: (ctx, _) {
                    final up = UpdateService.instance;
                    final downloading = up.phase == UpdatePhase.downloading;
                    final pct = (up.progress * 100).clamp(0, 100).round();
                    return AppleGroupedSection(
                      header: context.t('软件更新', 'Software Update'),
                      dividerIndent: 56,
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppleListRow(
                              leading: AppleIconBadge(icon: CupertinoIcons.arrow_down_circle_fill, color: pal.accent),
                              title: 'SyncNotes v$appVersion',
                              subtitle: up.message ?? context.t('优先通过当前服务器高速热更新', 'Fast updates via your server or GitHub'),
                              trailing: downloading
                                  ? AppleButton(
                                      tone: AppleButtonTone.gray,
                                      height: 30,
                                      label: up.progress > 0 ? '$pct%' : context.t('下载中…', 'Downloading…'),
                                      onPressed: null,
                                    )
                                  : up.phase == UpdatePhase.available
                                      ? AppleButton(
                                          height: 30,
                                          label: context.t('更新 v${up.available!.version}', 'Update'),
                                          onPressed: () => unawaited(up.applyUpdate()),
                                        )
                                      : AppleButton(
                                          tone: AppleButtonTone.tinted,
                                          height: 30,
                                          label: up.phase == UpdatePhase.checking
                                              ? context.t('检查中…', 'Checking…')
                                              : context.t('检查更新', 'Check'),
                                          onPressed: up.phase == UpdatePhase.checking
                                              ? null
                                              : () => unawaited(up.checkForUpdates(serverUrl: sync?.session?.serverUrl)),
                                        ),
                            ),
                            if (downloading)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                child: LinearProgressIndicator(value: up.progress > 0 ? up.progress : null),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),

                if (sync != null) ...[
                  const SizedBox(height: 20),
                  AppleGroupedSection(
                    header: context.t('通知与数据', 'Notifications & Data'),
                    dividerIndent: 56,
                    children: [
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.bell_fill, color: pal.red),
                        title: context.t('本地提醒通知', 'Local Reminders'),
                        trailing: CupertinoSwitch(
                          value: sync.appSettings.notificationsEnabled,
                          onChanged: (v) async {
                            await sync.appSettings.setNotificationsEnabled(v);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.envelope_open_fill, color: pal.accent),
                        title: context.t('跨设备同步已读状态', 'Global Read State'),
                        trailing: CupertinoSwitch(
                          value: sync.appSettings.globalRead,
                          onChanged: (v) async {
                            await sync.appSettings.setGlobalRead(v);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.cloud_download_fill, color: pal.green),
                        title: context.t('备份全部数据', 'Backup Account'),
                        showChevron: true,
                        onTap: () => unawaited(_backup(sync)),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.share, color: pal.teal),
                        title: context.t('导出本地快照', 'Export Snapshot'),
                        showChevron: true,
                        onTap: () => unawaited(_export(sync)),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.arrow_counterclockwise, color: pal.orange),
                        title: context.t('从备份恢复', 'Restore Backup'),
                        showChevron: true,
                        onTap: () => unawaited(_restore(sync)),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.archivebox_fill, color: const Color(0xFF8E8E93)),
                        title: context.t('导入 v0.8 备份', 'Import v0.8 Backup'),
                        showChevron: true,
                        onTap: () => unawaited(_importV08(sync)),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.arrow_2_circlepath, color: pal.indigo),
                        title: context.t('清缓存并重新同步', 'Clear Cache & Resync'),
                        showChevron: true,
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
                  AppleGroupedSection(
                    header: context.t('隐私与安全', 'Privacy & Security'),
                    dividerIndent: 56,
                    children: [
                      if (lock != null) ...[
                        AppleListRow(
                          leading: AppleIconBadge(icon: CupertinoIcons.lock_fill, color: pal.accent),
                          title: context.t('设备应用锁 PIN', 'Device App Lock PIN'),
                          trailing: CupertinoSwitch(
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
                        ),
                        if (lock.enabled)
                          AppleListRow(
                            leading: AppleIconBadge(icon: CupertinoIcons.number, color: pal.indigo),
                            title: context.t('修改应用锁 PIN', 'Change App Lock PIN'),
                            showChevron: true,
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
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.lock_shield_fill, color: pal.green),
                        title: context.t('修改密码', 'Change Password'),
                        showChevron: true,
                        onTap: () => unawaited(_changePassword(sync)),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.shield_lefthalf_fill, color: pal.orange),
                        title: context.t('重新生成恢复码', 'Regenerate Recovery Code'),
                        showChevron: true,
                        onTap: () => unawaited(_newRecoveryCode(sync)),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.checkmark_shield_fill, color: pal.teal),
                        title: context.t('服务器传输指纹', 'Transport Fingerprint'),
                        subtitle: sync.session?.transportPin ?? '—',
                        trailing: sync.pinChallenge != null
                            ? AppleButton(
                                height: 30,
                                label: context.t('信任', 'Trust'),
                                onPressed: sync.acceptNewPin,
                              )
                            : AppleButton(
                                tone: AppleButtonTone.plain,
                                height: 30,
                                label: context.t('重置', 'Reset'),
                                onPressed: () => unawaited(_clearPin(sync)),
                              ),
                      ),
                    ],
                  ),
                ],

                if (isDesktop && sync != null) ...[
                  const SizedBox(height: 20),
                  AppleGroupedSection(
                    header: context.t('桌面窗口与托盘', 'Desktop Window & Tray'),
                    dividerIndent: 56,
                    children: [
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.macwindow, color: pal.indigo),
                        title: context.t('关闭按钮最小化到托盘', 'Close to System Tray'),
                        trailing: CupertinoSwitch(
                          value: sync.appSettings.closeToTray,
                          onChanged: (v) async {
                            await sync.appSettings.setCloseToTray(v);
                            if (v) await DesktopShell.instance.ensureTray();
                            await DesktopShell.instance.applyClosePolicy();
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                      AppleListRow(
                        leading: AppleIconBadge(icon: CupertinoIcons.power, color: pal.green),
                        title: context.t('开机自动启动', 'Launch at Login'),
                        trailing: CupertinoSwitch(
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
                      ),
                    ],
                  ),
                ],

                if (sync != null) ...[
                  const SizedBox(height: 20),
                  AppleGroupedSection(
                    children: [
                      AppleListRow(
                        key: const Key('appleSignOut'),
                        title: context.t('退出登录', 'Sign Out'),
                        destructive: true,
                        onTap: () async {
                          final ok = await showAppleConfirmDialog(
                            context: context,
                            destructive: true,
                            title: context.t('退出登录', 'Sign Out'),
                            message: context.t('退出后本机未同步数据会暂停上传，确认退出吗？', 'Sign out of this device?'),
                            confirmLabel: context.t('退出登录', 'Sign Out'),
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
