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
import '../studio_auth.dart';
import '../studio_primitives.dart';
import '../studio_theme.dart';

enum _SettingsSection { account, appearance, data, security, about }

/// Linear / macOS System Settings-grade 2-Column Preferences:
/// - Desktop (>= 760px): Quiet 208px category rail on the left + focused
///   maxWidth 620px right preference pane (never a 2000px vertical soup!).
/// - Mobile (< 760px): Crisp single-column grouped list with subtle section headings.
class StudioSettingsView extends StatefulWidget {
  const StudioSettingsView({super.key});

  @override
  State<StudioSettingsView> createState() => _StudioSettingsViewState();
}

class _StudioSettingsViewState extends State<StudioSettingsView> {
  _SettingsSection _section = _SettingsSection.appearance;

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

  Future<void> _switchLegacy(SyncNotesAppState? app) async {
    if (app == null) return;
    final ok = await showStudioConfirm(
      context: context,
      title: context.t('切换到经典旧版界面', 'Switch to Legacy UI'),
      message: context.t(
        '确定要临时切换回旧版界面吗？你可以随时在旧版设置页切回 SyncNotes Studio。',
        'Switch to the legacy interface? You can switch back to SyncNotes Studio anytime in Settings.',
      ),
      confirmLabel: context.t('切换回旧版', 'Switch to Legacy'),
    );
    if (ok && mounted) app.setUiMode(AppUiMode.legacy);
  }

  Future<void> _changePassword(SyncController sync) async {
    final res = await showDialog<({String oldPassword, String newPassword})>(
      context: context,
      builder: (_) => const _StudioChangePasswordDialog(),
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
    final ok = await showStudioConfirm(
      context: context,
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
    final ok = await showStudioConfirm(
      context: context,
      title: context.t('导入 v0.8 备份', 'Import v0.8 backup'),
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
      builder: (_) => const _StudioRecoveryPwdDialog(),
    );
    if (pwd == null || pwd.isEmpty || !mounted) return;
    try {
      final code = await sync.newRecoveryCode(pwd);
      if (mounted) await showStudioRecoveryDialog(context, code);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _clearPin(SyncController sync) async {
    final ok = await showStudioConfirm(
      context: context,
      destructive: true,
      title: context.t('重置服务器指纹', 'Reset server fingerprint'),
      message: context.t(
        '清除本地固定的服务器公钥指纹并立即重新连接。',
        'Clears the pinned server fingerprint and reconnects.',
      ),
      confirmLabel: context.t('重置并重连', 'Reset & reconnect'),
    );
    if (!ok || !mounted) return;
    final doneMsg = context.t('已重置并重新固定服务器指纹', 'Server fingerprint reset');
    await _runWithFeedback(() async {
      await sync.clearServerPin();
      return doneMsg;
    });
  }

  Widget _group(StudioPalette p, {String? title, String? footer, required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: OpticalText(
              title,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
            ),
          ),
        ],
        Container(
          decoration: BoxDecoration(
            color: p.listPane,
            borderRadius: BorderRadius.circular(p.cardRadius),
            border: Border.all(color: p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.divider),
                children[i],
              ],
            ],
          ),
        ),
        if (footer != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(footer, style: TextStyle(fontSize: 12, color: p.ink3, height: 1.45)),
          ),
        ],
      ],
    );
  }

  Widget _prefRow(
    StudioPalette p, {
    required String title,
    String? subtitle,
    IconData? icon,
    Widget? trailing,
    VoidCallback? onTap,
    bool danger = false,
    Key? key,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      hoverColor: p.hover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: danger ? p.danger : p.ink3),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: danger ? p.danger : p.ink,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.ink3, height: 1.35),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing,
            ] else if (onTap != null) ...[
              const SizedBox(width: 8),
              Icon(CupertinoIcons.chevron_right, size: 13, color: p.ink3),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAccountSection(BuildContext context, StudioPalette p, SyncController? sync) {
    if (sync == null) {
      return StudioEmpty(
        icon: CupertinoIcons.person,
        title: context.t('离线预览模式', 'Offline preview mode'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _group(
          p,
          title: context.t('账号资料', 'ACCOUNT'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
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
                      size: 46,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sync.session?.username ?? '—',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sync.session?.serverUrl ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: p.ink3),
                        ),
                      ],
                    ),
                  ),
                  StudioSyncBadge(sync: sync),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StudioButton(
                    variant: StudioBtnVariant.subtle,
                    icon: CupertinoIcons.arrow_2_circlepath,
                    label: context.t('立即同步', 'Sync now'),
                    onPressed: () {
                      final doneMsg = context.t('同步已完成', 'Sync complete');
                      unawaited(_runWithFeedback(() async {
                        await sync.syncNow();
                        return doneMsg;
                      }));
                    },
                  ),
                  StudioButton(
                    variant: StudioBtnVariant.outline,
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
                  StudioButton(
                    variant: StudioBtnVariant.ghost,
                    icon: CupertinoIcons.person_crop_circle,
                    label: context.t('更换头像', 'Avatar'),
                    onPressed: () async {
                      await showAvatarPickerDialog(context, sync);
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _group(
          p,
          children: [
            _prefRow(
              p,
              key: const Key('studioSignOut'),
              icon: CupertinoIcons.square_arrow_left,
              title: context.t('退出登录', 'Sign out'),
              danger: true,
              onTap: () async {
                final ok = await showStudioConfirm(
                  context: context,
                  destructive: true,
                  title: context.t('退出登录', 'Sign out'),
                  message: context.t('退出后本机未同步数据会暂停上传，确认退出吗？', 'Sign out of this device?'),
                  confirmLabel: context.t('退出登录', 'Sign out'),
                );
                if (ok) await sync.logout();
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAppearanceSection(BuildContext context, StudioPalette p, SyncNotesAppState? app, SyncController? sync) {
    final mode = app?.themeMode ?? ThemeMode.system;
    final style = app?.studioStyle ?? StudioStyle.minimal;
    final accent = app?.studioAccent ?? StudioAccent.blue;
    final font = app?.fontPreset ?? FontTokens.activePreset;
    final locale = app?.localeMode ?? AppLocaleMode.zh;
    final frostedPref = app?.frostedEnabled ?? true;
    final isWindowsNative = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 3 refined visual skins
        _group(
          p,
          title: context.t('设计风格', 'DESIGN LANGUAGE'),
          footer: context.t(
            '三种成熟设计语言共享同一套多栏分屏架构，切换时立即生效且不改变任何数据。',
            'All three refined visual skins share the same Master-Detail architecture and apply instantly.',
          ),
          children: [
            Padding(
              key: const Key('studioStyleSwitcher'),
              padding: const EdgeInsets.all(14),
              child: LayoutBuilder(
                builder: (ctx, box) {
                  final wide = box.maxWidth >= 460;
                  final cards = [
                    for (final s in StudioStyle.values)
                      _styleCard(ctx, p, s, selected: style == s, onTap: () => app?.setStudioStyle(s)),
                  ];
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < cards.length; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(child: cards[i]),
                        ],
                      ],
                    );
                  }
                  return Column(
                    children: [
                      for (var i = 0; i < cards.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        cards[i],
                      ],
                    ],
                  );
                },
              ),
            ),
            // Accent color picker
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.t('强调色', 'Accent color'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: p.ink)),
                        const SizedBox(height: 2),
                        Text(studioAccentLabel(accent), style: TextStyle(fontSize: 12, color: p.ink3)),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final a in StudioAccent.values)
                        GestureDetector(
                          key: Key('studioAccent-${a.name}'),
                          onTap: () => app?.setStudioAccent(a),
                          child: Container(
                            width: 24,
                            height: 24,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: accent == a ? studioAccentColor(a, style, Theme.of(context).brightness) : Colors.transparent,
                                width: 1.8,
                              ),
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: studioAccentColor(a, style, Theme.of(context).brightness),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _group(
          p,
          title: context.t('主题、字体与语言', 'THEME, TYPOGRAPHY & LOCALE'),
          children: [
            _prefRow(
              p,
              title: context.t('明暗模式', 'Appearance'),
              trailing: StudioSegmented<ThemeMode>(
                selected: mode,
                onSelected: (v) => app?.setThemeMode(v),
                options: [
                  StudioOption(value: ThemeMode.system, label: context.t('自动', 'Auto')),
                  StudioOption(value: ThemeMode.light, label: context.t('浅色', 'Light')),
                  StudioOption(value: ThemeMode.dark, label: context.t('深色', 'Dark')),
                ],
              ),
            ),
            _prefRow(
              p,
              title: context.t('软件字体', 'Typography'),
              trailing: StudioSegmented<AppFontPreset>(
                selected: font,
                onSelected: (v) => app?.setFontPreset(v),
                options: [
                  StudioOption(value: AppFontPreset.noto, label: context.t('思源黑体', 'Noto')),
                  StudioOption(value: AppFontPreset.wenkai, label: context.t('霞鹜文楷', 'WenKai')),
                  StudioOption(value: AppFontPreset.system, label: context.t('系统', 'System')),
                ],
              ),
            ),
            _prefRow(
              p,
              title: context.t('界面语言', 'Language'),
              trailing: StudioSegmented<AppLocaleMode>(
                selected: locale,
                onSelected: (v) => app?.setLocaleMode(v),
                options: [
                  const StudioOption(value: AppLocaleMode.zh, label: '中文'),
                  const StudioOption(value: AppLocaleMode.en, label: 'English'),
                  StudioOption(value: AppLocaleMode.system, label: context.t('系统', 'Auto')),
                ],
              ),
            ),
            _prefRow(
              p,
              key: const Key('studioFrostedSwitch'),
              title: context.t('毛玻璃浮层效果', 'Frosted glass bars'),
              subtitle: isWindowsNative
                  ? context.t('Windows 端自动保持实色哑光，确保雪花屏防护稳定', 'Always opaque matte on Windows to preserve rendering stability')
                  : context.t('为底部栏与局部浮层启用柔和的高斯模糊', 'Subtle Gaussian blur on mobile bar and floating overlays'),
              trailing: Switch.adaptive(
                value: !isWindowsNative && frostedPref,
                onChanged: isWindowsNative ? null : (v) => app?.setFrostedEnabled(v),
              ),
            ),
            if (sync != null && !kIsWeb)
              _prefRow(
                p,
                title: context.t('背景壁纸', 'Wallpaper'),
                subtitle: sync.appSettings.wallpaperPath == null
                    ? context.t('未设置', 'None')
                    : sync.appSettings.wallpaperPath!.split(RegExp(r'[/\\]')).last,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (sync.appSettings.wallpaperPath != null)
                      StudioButton(
                        variant: StudioBtnVariant.ghost,
                        height: 28,
                        label: context.t('清除', 'Clear'),
                        onPressed: () async {
                          await sync.appSettings.setWallpaper(null);
                          app?.notifyWallpaperChanged();
                          if (mounted) setState(() {});
                        },
                      ),
                    StudioButton(
                      variant: StudioBtnVariant.subtle,
                      height: 28,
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
        const SizedBox(height: 18),
        _group(
          p,
          title: context.t('兼容选项', 'COMPATIBILITY'),
          children: [
            _prefRow(
              p,
              key: const Key('studioSwitchLegacyRow'),
              icon: CupertinoIcons.arrow_counterclockwise,
              title: context.t('切换到经典旧版界面', 'Switch to Legacy UI'),
              subtitle: context.t('仅用于临时对照旧版界面，需要二次确认', 'Requires confirmation; only for fallback comparison'),
              onTap: () => unawaited(_switchLegacy(app)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _styleCard(
    BuildContext context,
    StudioPalette p,
    StudioStyle style, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final previewPal = StudioPalette.resolve(Theme.of(context).brightness, style: style);
    return Material(
      key: Key('studioStyle-${style.name}'),
      color: selected ? p.selected : p.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.cardRadius),
        side: BorderSide(color: selected ? p.accent : p.border, width: selected ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: p.hover,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Miniature architectural wireframe preview
              Container(
                height: 44,
                decoration: BoxDecoration(
                  color: previewPal.canvas,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: previewPal.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  children: [
                    Container(
                      width: 18,
                      color: previewPal.sidebar,
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        children: [
                          Container(height: 3, decoration: BoxDecoration(color: previewPal.accent, borderRadius: BorderRadius.circular(2))),
                          const SizedBox(height: 3),
                          Container(height: 3, decoration: BoxDecoration(color: previewPal.border, borderRadius: BorderRadius.circular(2))),
                          const SizedBox(height: 3),
                          Container(height: 3, decoration: BoxDecoration(color: previewPal.border, borderRadius: BorderRadius.circular(2))),
                        ],
                      ),
                    ),
                    Container(width: 1, color: previewPal.divider),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(height: 4, width: 34, decoration: BoxDecoration(color: previewPal.ink.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(2))),
                            const SizedBox(height: 5),
                            Container(
                              height: 10,
                              width: 44,
                              decoration: BoxDecoration(
                                color: previewPal.accentSoft,
                                borderRadius: BorderRadius.circular(previewPal.pillButtons ? 99 : previewPal.controlRadius * 0.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OpticalText(
                      studioStyleLabel(style),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink),
                    ),
                  ),
                  if (selected) Icon(CupertinoIcons.checkmark_circle_fill, size: 15, color: p.accent),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                studioStyleDesc(style),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.ink3, height: 1.35),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDataSection(BuildContext context, StudioPalette p, SyncController? sync) {
    if (sync == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _group(
          p,
          title: context.t('通知与同步偏好', 'NOTIFICATIONS & SYNC'),
          children: [
            _prefRow(
              p,
              icon: CupertinoIcons.bell,
              title: context.t('本地提醒通知', 'Local reminders'),
              trailing: Switch.adaptive(
                value: sync.appSettings.notificationsEnabled,
                onChanged: (v) async {
                  await sync.appSettings.setNotificationsEnabled(v);
                  if (mounted) setState(() {});
                },
              ),
            ),
            _prefRow(
              p,
              icon: CupertinoIcons.envelope_open,
              title: context.t('跨设备同步已读状态', 'Global read state'),
              trailing: Switch.adaptive(
                value: sync.appSettings.globalRead,
                onChanged: (v) async {
                  await sync.appSettings.setGlobalRead(v);
                  if (mounted) setState(() {});
                },
              ),
            ),
            if (isDesktop) ...[
              _prefRow(
                p,
                icon: CupertinoIcons.tray,
                title: context.t('关闭按钮最小化到托盘', 'Close to system tray'),
                trailing: Switch.adaptive(
                  value: sync.appSettings.closeToTray,
                  onChanged: (v) async {
                    await sync.appSettings.setCloseToTray(v);
                    if (v) await DesktopShell.instance.ensureTray();
                    await DesktopShell.instance.applyClosePolicy();
                    if (mounted) setState(() {});
                  },
                ),
              ),
              _prefRow(
                p,
                icon: CupertinoIcons.power,
                title: context.t('开机自动启动', 'Launch at login'),
                trailing: Switch.adaptive(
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
          ],
        ),
        const SizedBox(height: 18),
        _group(
          p,
          title: context.t('备份、导出与缓存', 'BACKUP, EXPORT & CACHE'),
          children: [
            _prefRow(
              p,
              icon: CupertinoIcons.cloud_download,
              title: context.t('备份全部数据', 'Backup account'),
              subtitle: context.t('打包完整账号数据到本地 zip', 'Save full account archive to device'),
              onTap: () => unawaited(_backup(sync)),
            ),
            _prefRow(
              p,
              icon: CupertinoIcons.share,
              title: context.t('导出本地快照', 'Export local snapshot'),
              onTap: () => unawaited(_export(sync)),
            ),
            _prefRow(
              p,
              icon: CupertinoIcons.arrow_counterclockwise_circle,
              title: context.t('从备份恢复', 'Restore backup'),
              onTap: () => unawaited(_restore(sync)),
            ),
            _prefRow(
              p,
              icon: CupertinoIcons.archivebox,
              title: context.t('导入 v0.8 备份', 'Import v0.8 backup'),
              onTap: () => unawaited(_importV08(sync)),
            ),
            _prefRow(
              p,
              icon: CupertinoIcons.arrow_2_circlepath,
              title: context.t('清理本地缓存并重新同步', 'Clear cache & resync'),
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
      ],
    );
  }

  Widget _buildSecuritySection(BuildContext context, StudioPalette p, SyncController? sync) {
    if (sync == null) return const SizedBox.shrink();
    final lock = AppLock(sync.prefs);
    return _group(
      p,
      title: context.t('安全与隐私', 'SECURITY & PRIVACY'),
      children: [
        _prefRow(
          p,
          icon: CupertinoIcons.lock,
          title: context.t('设备应用锁 PIN', 'Device App Lock PIN'),
          trailing: Switch.adaptive(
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
          _prefRow(
            p,
            icon: CupertinoIcons.number_square,
            title: context.t('修改应用锁 PIN', 'Change App Lock PIN'),
            onTap: () async {
              final changed = await showAppLockDialog(
                context,
                lock: lock,
                action: AppLockAction.change,
              );
              if (changed && mounted) setState(() {});
            },
          ),
        _prefRow(
          p,
          icon: CupertinoIcons.lock_rotation,
          title: context.t('修改登录密码', 'Change password'),
          onTap: () => unawaited(_changePassword(sync)),
        ),
        _prefRow(
          p,
          icon: CupertinoIcons.doc_checkmark,
          title: context.t('重新生成恢复码', 'Regenerate recovery code'),
          subtitle: context.t('旧恢复码会立即失效', 'Invalidates previous recovery code'),
          onTap: () => unawaited(_newRecoveryCode(sync)),
        ),
        _prefRow(
          p,
          icon: CupertinoIcons.shield,
          title: context.t('服务器传输指纹 (TOFU)', 'Transport fingerprint'),
          subtitle: sync.session?.transportPin ?? '—',
          trailing: sync.pinChallenge != null
              ? StudioButton(
                  height: 28,
                  label: context.t('信任新指纹', 'Trust'),
                  onPressed: sync.acceptNewPin,
                )
              : StudioButton(
                  variant: StudioBtnVariant.danger,
                  height: 28,
                  label: context.t('重置', 'Reset'),
                  onPressed: () => unawaited(_clearPin(sync)),
                ),
        ),
      ],
    );
  }

  Widget _buildAboutSection(BuildContext context, StudioPalette p, SyncController? sync) {
    return ListenableBuilder(
      listenable: UpdateService.instance,
      builder: (ctx, _) {
        final up = UpdateService.instance;
        final downloading = up.phase == UpdatePhase.downloading;
        final pct = (up.progress * 100).clamp(0, 100).round();
        return _group(
          p,
          title: context.t('版本与更新', 'VERSION & UPDATES'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.arrow_down_circle, size: 18, color: p.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('SyncNotes v$appVersion', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
                            const SizedBox(height: 2),
                            Text(
                              up.message ?? context.t('优先通过当前服务器高速热更新', 'Fast updates via your server or GitHub'),
                              style: TextStyle(fontSize: 12, color: p.ink3),
                            ),
                          ],
                        ),
                      ),
                      if (downloading)
                        StudioButton(
                          variant: StudioBtnVariant.subtle,
                          height: 30,
                          label: up.progress > 0 ? '$pct%' : context.t('下载中…', 'Downloading…'),
                          onPressed: null,
                        )
                      else if (up.phase == UpdatePhase.available)
                        StudioButton(
                          height: 30,
                          label: context.t('更新 v${up.available!.version}', 'Update'),
                          onPressed: () => unawaited(up.applyUpdate()),
                        )
                      else
                        StudioButton(
                          variant: StudioBtnVariant.outline,
                          height: 30,
                          label: up.phase == UpdatePhase.checking
                              ? context.t('检查中…', 'Checking…')
                              : context.t('检查更新', 'Check'),
                          onPressed: up.phase == UpdatePhase.checking
                              ? null
                              : () => unawaited(up.checkForUpdates(serverUrl: sync?.session?.serverUrl)),
                        ),
                    ],
                  ),
                  if (downloading) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        backgroundColor: p.fill,
                        color: p.accent,
                        value: up.progress > 0 ? up.progress : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    final sync = AppScope.maybeOf(context);
    final compact = StudioTokens.isCompact(context);

    final sections = <(_SettingsSection, IconData, String)>[
      (_SettingsSection.appearance, CupertinoIcons.paintbrush, context.t('外观与风格', 'Appearance')),
      if (sync != null) (_SettingsSection.account, CupertinoIcons.person, context.t('账号与同步', 'Account')),
      if (sync != null) (_SettingsSection.data, CupertinoIcons.tray_2, context.t('通知与数据', 'Notifications & Data')),
      if (sync != null) (_SettingsSection.security, CupertinoIcons.lock, context.t('安全与隐私', 'Security')),
      (_SettingsSection.about, CupertinoIcons.info_circle, context.t('关于与更新', 'Updates')),
    ];

    final activeSection = sections.any((s) => s.$1 == _section) ? _section : _SettingsSection.appearance;

    return LayoutBuilder(
      builder: (context, box) {
        final twoColumn = box.maxWidth >= 760;

        if (!twoColumn) {
          return Column(
            key: const Key('studioPageSettings'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact) StudioPaneHeader(title: context.t('设置', 'Settings')),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(14, 14, 14, compact ? 84 : 32),
                  children: [
                    if (sync != null) ...[
                      _buildAccountSection(context, p, sync),
                      const SizedBox(height: 22),
                    ],
                    _buildAppearanceSection(context, p, app, sync),
                    if (sync != null) ...[
                      const SizedBox(height: 22),
                      _buildDataSection(context, p, sync),
                      const SizedBox(height: 22),
                      _buildSecuritySection(context, p, sync),
                    ],
                    const SizedBox(height: 22),
                    _buildAboutSection(context, p, sync),
                  ],
                ),
              ),
            ],
          );
        }

        final activeLabel = sections.firstWhere((s) => s.$1 == activeSection).$3;
        return Column(
          key: const Key('studioPageSettings'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioPaneHeader(title: context.t('设置', 'Settings'), subtitle: activeLabel),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 208,
                    decoration: BoxDecoration(
                      color: p.listPane,
                      border: Border(right: BorderSide(color: p.divider)),
                    ),
                    child: ListView(
                      padding: const EdgeInsets.all(10),
                      children: [
                        for (final (sec, icon, label) in sections)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Material(
                              color: sec == activeSection ? p.selected : Colors.transparent,
                              borderRadius: BorderRadius.circular(p.controlRadius),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: Key('studioSettingsTab-${sec.name}'),
                                hoverColor: p.hover,
                                onTap: () => setState(() => _section = sec),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  child: Row(
                                    children: [
                                      Icon(icon, size: 15, color: sec == activeSection ? p.accent : p.ink2),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: OpticalText(
                                          label,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: sec == activeSection ? FontWeight.w600 : FontWeight.w500,
                                            color: sec == activeSection ? p.ink : p.ink2,
                                            height: 1.25,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(32, 24, 32, 48),
                      children: [
                        Align(
                          alignment: Alignment.topLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 620),
                            child: switch (activeSection) {
                              _SettingsSection.appearance => _buildAppearanceSection(context, p, app, sync),
                              _SettingsSection.account => _buildAccountSection(context, p, sync),
                              _SettingsSection.data => _buildDataSection(context, p, sync),
                              _SettingsSection.security => _buildSecuritySection(context, p, sync),
                              _SettingsSection.about => _buildAboutSection(context, p, sync),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StudioChangePasswordDialog extends StatefulWidget {
  const _StudioChangePasswordDialog();

  @override
  State<_StudioChangePasswordDialog> createState() => _StudioChangePasswordDialogState();
}

class _StudioChangePasswordDialogState extends State<_StudioChangePasswordDialog> {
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

  void _submit() => Navigator.pop(context, (oldPassword: _oldCtl.text, newPassword: _newCtl.text));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.t('修改密码', 'Change password')),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _oldCtl,
              obscureText: _obscureOld,
              autofocus: true,
              decoration: InputDecoration(
                hintText: context.t('当前密码', 'Current password'),
                suffixIcon: IconButton(
                  icon: Icon(_obscureOld ? CupertinoIcons.eye : CupertinoIcons.eye_slash, size: 17),
                  onPressed: () => setState(() => _obscureOld = !_obscureOld),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _newCtl,
              obscureText: _obscureNew,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: context.t('新密码（至少 8 位）', 'New password (8+ chars)'),
                suffixIcon: IconButton(
                  icon: Icon(_obscureNew ? CupertinoIcons.eye : CupertinoIcons.eye_slash, size: 17),
                  onPressed: () => setState(() => _obscureNew = !_obscureNew),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        StudioButton(variant: StudioBtnVariant.ghost, label: context.t('取消', 'Cancel'), onPressed: () => Navigator.pop(context)),
        const SizedBox(width: 6),
        StudioButton(label: context.t('确认修改', 'Update'), onPressed: _submit),
      ],
    );
  }
}

class _StudioRecoveryPwdDialog extends StatefulWidget {
  const _StudioRecoveryPwdDialog();

  @override
  State<_StudioRecoveryPwdDialog> createState() => _StudioRecoveryPwdDialogState();
}

class _StudioRecoveryPwdDialogState extends State<_StudioRecoveryPwdDialog> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _ctl.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.t('重新生成恢复码', 'Regenerate recovery code')),
      content: SizedBox(
        width: 340,
        child: TextField(
          controller: _ctl,
          obscureText: true,
          autofocus: true,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(hintText: context.t('输入当前密码确认', 'Enter current password')),
        ),
      ),
      actions: [
        StudioButton(variant: StudioBtnVariant.ghost, label: context.t('取消', 'Cancel'), onPressed: () => Navigator.pop(context)),
        const SizedBox(width: 6),
        StudioButton(label: context.t('生成', 'Generate'), onPressed: _submit),
      ],
    );
  }
}
