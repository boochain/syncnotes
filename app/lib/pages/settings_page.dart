import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../platform/desktop.dart';
import '../platform/file_pick.dart';
import '../platform/support.dart';
import '../sync/app_lock.dart';
import '../sync/backup.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/settings_prefs.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../update/updater.dart';
import '../version.dart';
import '../widgets/confirm_card.dart';
import '../widgets/item_card.dart';
import '../widgets/overlay_card.dart';
import '../widgets/stage.dart';
import '../widgets/sync_status.dart';
import '../widgets/ui.dart';
import '../widgets/user_avatar.dart';
import 'app_lock_dialog.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => SettingsPageState();
}

class SettingsPageState extends State<SettingsPage> {
  Widget _appLockTile(BuildContext context, AppColors colors) {
    final prefs = AppScope.maybeOf(context)?.prefs;
    if (prefs == null) return const SizedBox.shrink();
    final lock = AppLock(prefs);
    return _SettingRow(
      key: const Key('settingsAppLock'),
      icon: AppIcons.lock,
      tint: 'task',
      title: context.t('应用锁', 'App Lock'),
      subtitle: lock.enabled
          ? context.t('已开启。回到前台时需要输入 PIN。', 'Enabled. Requires PIN when returning to foreground.')
          : context.t('用 4–12 位 PIN 锁住这台设备上的界面（不加密数据）。', 'Lock the UI on this device with a 4–12 digit PIN.'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lock.enabled)
            TextButton(
              key: const Key('settingsAppLockChange'),
              onPressed: () => _appLock(lock, AppLockAction.change),
              child: Text(context.t('修改 PIN', 'Change PIN')),
            ),
          AlignedSwitch(
            key: const Key('settingsAppLockSwitch'),
            value: lock.enabled,
            onChanged: (_) =>
                _appLock(lock, lock.enabled ? AppLockAction.remove : AppLockAction.set),
          ),
        ],
      ),
    );
  }

  Future<void> _appLock(AppLock lock, AppLockAction action) async {
    final changed = await showAppLockDialog(context, lock: lock, action: action);
    if (changed && mounted) setState(() {});
  }

  bool handleBack() => false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    final sync = AppScope.maybeOf(context);
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final narrow = !wide;
    final mode = app?.themeMode ?? ThemeMode.system;
    final fontPreset = app?.fontPreset ?? FontTokens.activePreset;
    final localeMode = app?.localeMode ?? AppLocaleMode.zh;

    Widget toggle({
      required Key key,
      required IconData icon,
      required String tint,
      required String title,
      required String subtitle,
      required bool value,
      required ValueChanged<bool>? onChanged,
    }) {
      return _SettingRow(
        key: key,
        icon: icon,
        tint: tint,
        title: title,
        subtitle: subtitle,
        onTap: onChanged == null ? null : () => onChanged(!value),
        trailing: AlignedSwitch(value: value, onChanged: onChanged),
      );
    }

    Widget action(
      Key key,
      IconData icon,
      String tint,
      String title,
      VoidCallback onTap, {
      String? subtitle,
      bool danger = false,
    }) {
      return _SettingRow(
        key: key,
        icon: icon,
        tint: tint,
        title: title,
        subtitle: subtitle,
        danger: danger,
        onTap: onTap,
        trailing: AlignedChevron(size: 20, color: colors.text3),
      );
    }

    final children = <Widget>[
      if (sync != null) _accountCard(context, colors, sync),
      SectionCard(
        title: context.t('界面风格', 'Interface Style'),
        footer: context.t(
          '可随时在 Material 3 Expressive、Apple 风格与经典旧版之间自由切换（所有数据保持同步）。',
          'Switch freely anytime between Material 3 Expressive, Apple HIG, and Classic UI.',
        ),
        children: [
          _SettingRow(
            key: const Key('legacyUiModeSwitcher'),
            icon: AppIcons.overview,
            tint: 'page',
            title: context.t('界面风格', 'Design System'),
            subtitle: context.t('自由切换谷歌 Material 3、Apple 极简或经典旧版', 'Switch between Material 3, Apple HIG, or Classic'),
            stackTrailing: narrow,
            trailing: PillSegmented<AppUiMode>(
              dense: true,
              selected: app?.uiMode ?? AppUiMode.legacy,
              onChanged: (m) => app?.setUiMode(m),
              segments: [
                Segment(
                  key: const Key('uiMode-m3'),
                  value: AppUiMode.m3Expressive,
                  label: context.t('Material 3', 'Material 3'),
                ),
                Segment(
                  key: const Key('uiMode-apple'),
                  value: AppUiMode.apple,
                  label: context.t('Apple 风格', 'Apple HIG'),
                ),
                Segment(
                  key: const Key('uiMode-legacy'),
                  value: AppUiMode.legacy,
                  label: context.t('经典旧版', 'Classic'),
                ),
              ],
            ),
          ),
        ],
      ),
      SectionCard(
        title: context.t('外观与语言', 'Appearance & Language'),
        footer: context.t(
          '内置思源黑体与霞鹜文楷屏幕版（SIL OFL 1.1 开源字体），切换实时生效。'
          '${sync?.appSettings.wallpaperPath != null ? ' Windows 端自动关闭背景模糊以保证画面稳定。' : ''}',
          'Bundled Noto Sans SC & WenKai Screen (SIL OFL 1.1 open-source fonts) with live switching.'
          '${sync?.appSettings.wallpaperPath != null ? ' Backdrop blur is automatically disabled on Windows.' : ''}',
        ),
        children: [
          _SettingRow(
            icon: AppIcons.themeContrast,
            tint: 'page',
            title: context.t('主题', 'Theme'),
            subtitle: context.t('浅色、深色或跟随系统', 'Light, dark, or follow OS setting'),
            stackTrailing: narrow,
            trailing: PillSegmented<ThemeMode>(
              dense: true,
              selected: mode,
              onChanged: (m) => app?.setThemeMode(m),
              segments: [
                Segment(
                  key: Key('theme-${ThemeMode.system}'),
                  value: ThemeMode.system,
                  label: context.t('跟随系统', 'System'),
                ),
                Segment(
                  key: Key('theme-${ThemeMode.light}'),
                  value: ThemeMode.light,
                  label: context.t('浅色', 'Light'),
                ),
                Segment(
                  key: Key('theme-${ThemeMode.dark}'),
                  value: ThemeMode.dark,
                  label: context.t('深色', 'Dark'),
                ),
              ],
            ),
          ),
          _SettingRow(
            key: const Key('settingsLanguage'),
            icon: AppIcons.translate,
            tint: 'message',
            title: context.t('语言 / Language', 'Language / 语言'),
            subtitle: context.t('支持简体中文与英文界面实时切换', 'Switch between Simplified Chinese and English live'),
            stackTrailing: narrow,
            trailing: PillSegmented<AppLocaleMode>(
              dense: true,
              selected: localeMode,
              onChanged: (m) => app?.setLocaleMode(m),
              segments: [
                const Segment(
                  key: Key('lang-zh'),
                  value: AppLocaleMode.zh,
                  label: '简体中文',
                ),
                const Segment(
                  key: Key('lang-en'),
                  value: AppLocaleMode.en,
                  label: 'English',
                ),
                Segment(
                  key: const Key('lang-system'),
                  value: AppLocaleMode.system,
                  label: context.t('跟随系统', 'System'),
                ),
              ],
            ),
          ),
          _SettingRow(
            key: const Key('settingsFontPreset'),
            icon: AppIcons.textFont,
            tint: 'note',
            title: context.t('软件字体', 'App Font'),
            subtitle: switch (fontPreset) {
              AppFontPreset.noto => context.t('思源黑体（内置现代无衬线）', 'Noto Sans SC (Bundled modern sans)'),
              AppFontPreset.wenkai => context.t('霞鹜文楷（内置温润人文楷书 · SIL OFL）', 'WenKai Screen (Bundled humanist book · SIL OFL)'),
              AppFontPreset.system => context.t('系统原生界面字体', 'OS native system UI font'),
            },
            stackTrailing: narrow,
            trailing: PillSegmented<AppFontPreset>(
              dense: true,
              selected: fontPreset,
              onChanged: (p) => app?.setFontPreset(p),
              segments: [
                Segment(
                  key: const Key('font-noto'),
                  value: AppFontPreset.noto,
                  label: context.t('思源黑体', 'Noto Sans'),
                ),
                Segment(
                  key: const Key('font-wenkai'),
                  value: AppFontPreset.wenkai,
                  label: context.t('霞鹜文楷', 'WenKai'),
                ),
                Segment(
                  key: const Key('font-system'),
                  value: AppFontPreset.system,
                  label: context.t('系统原生', 'System'),
                ),
              ],
            ),
          ),
          if (sync != null && !kIsWeb)
            _SettingRow(
              icon: AppIcons.wallpaper,
              tint: 'image',
              title: context.t('壁纸', 'Wallpaper'),
              subtitle: sync.appSettings.wallpaperPath == null
                  ? context.t('未设置 · 窗口背景使用纯色', 'None · Solid tonal canvas')
                  : _baseName(sync.appSettings.wallpaperPath!),
              stackTrailing: narrow,
              trailing: () {
                final btns = <Widget>[
                  if (sync.appSettings.wallpaperPath != null)
                    TextButton(
                      key: const Key('settingsWallpaperClear'),
                      onPressed: () async {
                        await sync.appSettings.setWallpaper(null);
                        if (context.mounted) setState(() {});
                      },
                      child: Text(context.t('去掉壁纸', 'Remove')),
                    ),
                  OutlinedButton(
                    key: const Key('settingsWallpaper'),
                    onPressed: () async {
                      try {
                        final file = await pickSinglePlatformFile(
                          acceptedTypeGroups: [
                            XTypeGroup(
                              label: tr('图片', 'Images'),
                              extensions: const ['png', 'jpg', 'jpeg', 'webp'],
                              mimeTypes: const ['image/*'],
                            ),
                          ],
                        );
                        if (file == null || file.path == null || file.path!.isEmpty) return;
                        final durablePath = await file.persistForApp('wallpapers') ?? file.path;
                        await sync.appSettings.setWallpaper(durablePath);
                        if (context.mounted) setState(() {});
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(content: Text('${tr('选择壁纸失败', 'Could not choose wallpaper')}: $e')),
                          );
                        }
                      }
                    },
                    child: Text(
                      sync.appSettings.wallpaperPath == null
                          ? context.t('选择图片', 'Choose image')
                          : context.t('更换', 'Change'),
                    ),
                  ),
                ];
                return narrow
                    ? Wrap(spacing: Space.s, runSpacing: Space.xs, children: btns)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < btns.length; i++) ...[
                            if (i > 0) const SizedBox(width: Space.s),
                            btns[i],
                          ],
                        ],
                      );
              }(),
            ),
        ],
      ),
      _hotUpdateSection(context, colors, sync, narrow),
      if (sync != null) ...[
        SectionCard(
          title: context.t('通知与已读', 'Notifications & Read State'),
          children: [
            toggle(
              key: const Key('settingsNotifications'),
              icon: AppIcons.notification,
              tint: 'calendar',
              title: context.t('通知', 'Notifications'),
              subtitle: context.t('应用内日程与提醒通知。关闭后不再弹出本地通知。', 'Local reminder alerts. Turn off to silence reminders.'),
              value: sync.appSettings.notificationsEnabled,
              onChanged: (v) async {
                await sync.appSettings.setNotificationsEnabled(v);
                setState(() {});
              },
            ),
            toggle(
              key: const Key('settingsGlobalRead'),
              icon: AppIcons.markRead,
              tint: 'message',
              title: context.t('默认全局已读', 'Sync read state across devices'),
              subtitle: sync.appSettings.globalRead
                  ? context.t('在一台设备上标为已读后，其他设备也会同步。', 'Read state syncs globally across all devices.')
                  : context.t('已读只记在这台设备上（默认）。打开后改为全局同步。', 'Read state stays per-device (default).'),
              value: sync.appSettings.globalRead,
              onChanged: (v) async {
                await sync.appSettings.setGlobalRead(v);
                setState(() {});
              },
            ),
          ],
        ),
        SectionCard(
          title: context.t('同步与数据', 'Sync & Data'),
          children: [
            action(
              const Key('settingsReconnect'),
              AppIcons.sync,
              'task',
              context.t('重新连接服务器', 'Reconnect to server'),
              () => _reconnect(context, sync),
              subtitle: context.t(
                '重新建立加密会话与实时推送通道，并恢复暂停的传输',
                'Re-establish encrypted transport, live WebSocket, and paused transfers',
              ),
            ),
            action(
              const Key('settingsSyncNow'),
              AppIcons.sync,
              'message',
              context.t('立即同步', 'Sync now'),
              () => _syncNow(context, sync),
              subtitle: context.t('上传尚未同步的修改并拉取最新内容', 'Push pending local changes and pull latest updates'),
            ),
            action(
              const Key('settingsBackup'),
              AppIcons.box,
              'file',
              context.t('备份', 'Backup'),
              () => _backup(context, sync),
              subtitle: context.t('打包全部内容，保存到本机', 'Export full account archive to device'),
            ),
            action(
              const Key('settingsExport'),
              AppIcons.share,
              'file',
              context.t('导出', 'Export'),
              () => _export(context, sync),
            ),
            action(
              const Key('settingsRestore'),
              AppIcons.restore,
              'task',
              context.t('恢复', 'Restore'),
              () => _restore(context, sync),
              subtitle: context.t('从备份包恢复内容', 'Restore account items from a backup archive'),
            ),
            action(
              const Key('settingsImportV08'),
              AppIcons.download,
              'folder',
              context.t('导入 0.8 备份', 'Import v0.8 backup'),
              () => _importV08(context, sync),
              subtitle: context.t('服务端已支持启动时自动迁移 0.8 库，也可手动导入 zip', 'Server auto-migrates v0.8 DBs; manual zip import also available'),
            ),
            action(
              const Key('settingsClearCache'),
              AppIcons.clean,
              'note',
              context.t('清缓存重同步', 'Clear cache & resync'),
              () => _clearCache(context, sync),
              subtitle: context.t('清掉本机缓存后从服务器重新下载', 'Clear local cache and re-pull from server'),
            ),
          ],
        ),
        SectionCard(
          title: context.t('安全', 'Security'),
          children: [
            _appLockTile(context, colors),
            action(
              const Key('settingsChangePassword'),
              AppIcons.password,
              'link',
              context.t('修改密码', 'Change password'),
              () => _promptChangePassword(context, sync),
            ),
            action(
              const Key('settingsNewRecovery'),
              AppIcons.key,
              'note',
              context.t('重新生成恢复码', 'Regenerate recovery code'),
              () => _promptNewRecovery(context, sync),
              subtitle: context.t('旧的恢复码会失效', 'Previous recovery code will be invalidated'),
            ),
            _SettingRow(
              key: const Key('settingsTransportPin'),
              icon: AppIcons.fingerprint,
              tint: 'page',
              title: context.t('传输指纹', 'Transport fingerprint'),
              subtitle: sync.session?.transportPin ?? '—',
              mono: true,
              trailing: sync.pinChallenge != null
                  ? FilledButton(
                      key: const Key('settingsAcceptPin'),
                      onPressed: sync.acceptNewPin,
                      child: Text(context.t('接受新指纹并重连', 'Trust new pin')),
                    )
                  : null,
            ),
            action(
              const Key('settingsClearPin'),
              AppIcons.shieldAlert,
              'calendar',
              context.t('清除服务器指纹', 'Reset server fingerprint'),
              () => _clearPin(context, sync),
              danger: true,
            ),
          ],
        ),
      ],
      if (isDesktop)
        SectionCard(
          title: context.t('窗口与托盘', 'Window & System Tray'),
          children: [
            toggle(
              key: const Key('settingsCloseToTray'),
              icon: AppIcons.windowCompact,
              tint: 'file',
              title: context.t('关闭窗口时最小化到托盘', 'Close window to system tray'),
              subtitle: (sync?.appSettings.closeToTray ?? true)
                  ? context.t(
                      '点关闭只是把窗口藏进托盘，程序还在。要退出：右键托盘图标选「退出」，或本页的「退出程序」。',
                      'Closing hides SyncNotes to the system tray so live sync continues.',
                    )
                  : context.t('点关闭会退出 SyncNotes。', 'Closing the window quits SyncNotes.'),
              value: sync?.appSettings.closeToTray ?? true,
              onChanged: sync == null
                  ? null
                  : (v) async {
                      await sync.appSettings.setCloseToTray(v);
                      if (v) await DesktopShell.instance.ensureTray();
                      await DesktopShell.instance.applyClosePolicy();
                      if (mounted) setState(() {});
                    },
            ),
            toggle(
              key: const Key('settingsStartMinimized'),
              icon: AppIcons.windowCompact,
              tint: 'task',
              title: context.t('启动时最小化到托盘', 'Start minimized to tray'),
              subtitle: context.t(
                '登录后启动只留托盘图标。没有托盘时启动仍会显示窗口。',
                'Start quietly in the system tray when launched.',
              ),
              value: sync?.appSettings.startMinimized ?? false,
              onChanged: sync == null
                  ? null
                  : (v) async {
                      await sync.appSettings.setStartMinimized(v);
                      if (mounted) setState(() {});
                    },
            ),
            toggle(
              key: const Key('settingsAutoStart'),
              icon: AppIcons.rocket,
              tint: 'link',
              title: context.t('开机自启', 'Launch at login'),
              subtitle: context.t(
                '登录系统时启动 SyncNotes。是否藏进托盘由「启动时最小化」决定。',
                'Start SyncNotes automatically when you sign in to your computer.',
              ),
              value: sync?.appSettings.autoStart ?? false,
              onChanged: sync == null
                  ? null
                  : (v) async {
                      final ok = await DesktopShell.setAutoStart(v);
                      if (!ok) {
                        if (context.mounted) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(
                              content: Text(context.t('开机自启没有写成功', 'Failed to update startup setting')),
                            ),
                          );
                        }
                        return;
                      }
                      await sync.appSettings.setAutoStart(v);
                      if (mounted) setState(() {});
                    },
            ),
            _SettingRow(
              icon: AppIcons.power,
              tint: 'calendar',
              title: context.t('退出程序', 'Quit SyncNotes'),
              subtitle: context.t(
                '完全结束后台同步进程与窗口。',
                'Exit SyncNotes and stop background sync.',
              ),
              trailing: OutlinedButton(
                key: const Key('settingsQuitApp'),
                onPressed: () => DesktopShell.instance.quit(),
                child: Text(context.t('退出程序', 'Quit')),
              ),
            ),
          ],
        ),
      Padding(
        padding: const EdgeInsets.only(top: Space.xs),
        child: Text(
          context.t(
            'SyncNotes 版本 $appVersion · syncnotes-9 协议（支持服务端自动迁移 v0.8 数据）',
            'SyncNotes v$appVersion · syncnotes-9 protocol (with server v0.8 auto-migration)',
          ),
          style: AppText.caption.style.copyWith(color: colors.text3),
        ),
      ),
    ];

    final hPad = wide ? PageInsets.desktop : PageInsets.mobile;
    return PageFrame(
      pageKey: const Key('pageSettings'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CenteredHeader(
            title: context.t('设置', 'Settings'),
            showTitle: wide,
            status: sync == null
                ? Text(context.t('未登录', 'Signed out'))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StatusDot(
                        color: syncStatusColor(sync.status, colors),
                        size: 7,
                      ),
                      const SizedBox(width: Space.s - 2),
                      Flexible(
                        child: Text(
                          syncStatusLabel(sync.status),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
            controls: const [],
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                hPad,
                wide ? Space.l : Space.m,
                hPad,
                Space.xxl,
              ),
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _hotUpdateSection(
    BuildContext context,
    AppColors colors,
    SyncController? sync,
    bool narrow,
  ) {
    final updater = UpdateService.instance;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final checking = updater.phase == UpdatePhase.checking;
        final downloading = updater.phase == UpdatePhase.downloading;
        final avail = updater.available;
        final subParts = <String>[
          context.t('当前版本 v$appVersion', 'Current v$appVersion'),
          if (updater.serverVersion != null)
            context.t('服务端 v${updater.serverVersion}', 'Server v${updater.serverVersion}'),
          if (updater.message != null) updater.message!,
        ];
        return SectionCard(
          title: context.t('软件更新与热更新', 'Software & Hot Update'),
          children: [
            _SettingRow(
              key: const Key('settingsHotUpdateRow'),
              icon: AppIcons.systemUpdate,
              tint: 'page',
              title: avail != null
                  ? context.t('新版本 v${avail.version} 可用', 'Update v${avail.version} available')
                  : context.t('版本检查与热更新', 'Check & Apply Hot Update'),
              subtitle: subParts.join(' · '),
              stackTrailing: narrow,
              trailing: () {
                final btns = <Widget>[
                  if (kIsWeb)
                    OutlinedButton(
                      key: const Key('settingsWebHotReload'),
                      onPressed: () => unawaited(updater.forceWebCacheReload()),
                      child: Text(context.t('刷新网页缓存', 'Reload web cache')),
                    ),
                  OutlinedButton(
                    key: const Key('settingsCheckUpdate'),
                    onPressed: checking || downloading
                        ? null
                        : () => unawaited(
                              updater.checkForUpdates(
                                serverUrl: sync?.session?.serverUrl,
                              ),
                            ),
                    child: Text(
                      checking
                          ? context.t('检查中…', 'Checking…')
                          : context.t('检查更新', 'Check updates'),
                    ),
                  ),
                  if (avail != null)
                    FilledButton(
                      key: const Key('settingsApplyUpdate'),
                      onPressed: downloading
                          ? null
                          : () async {
                              final res = await updater.applyUpdate();
                              if (!context.mounted) return;
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                SnackBar(content: Text(res.message)),
                              );
                            },
                      child: Text(
                        downloading
                            ? '${(updater.progress * 100).round()}%'
                            : context.t('立即热更新', 'Update now'),
                      ),
                    ),
                ];
                return narrow
                    ? Wrap(spacing: Space.s, runSpacing: Space.xs, children: btns)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < btns.length; i++) ...[
                            if (i > 0) const SizedBox(width: Space.s),
                            btns[i],
                          ],
                        ],
                      );
              }(),
            ),
            if (downloading)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.pill),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        value: updater.totalBytes > 0 ? updater.progress : null,
                      ),
                    ),
                    if (updater.totalBytes > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${formatFileSize(updater.downloadedBytes)} / ${formatFileSize(updater.totalBytes)}',
                        style: AppText.caption.style.copyWith(color: colors.text3),
                      ),
                    ],
                  ],
                ),
              ),
            if (sync != null)
              _SettingRow(
                key: const Key('settingsAutoUpdate'),
                icon: AppIcons.rocket,
                tint: 'task',
                title: context.t('启动时自动检查更新', 'Auto-check updates on startup'),
                subtitle: context.t(
                  '优先检查已连接的 SyncNotes 服务器镜像，再回退到 GitHub Release。',
                  'Checks your SyncNotes server mirror first, falling back to GitHub Releases.',
                ),
                onTap: () async {
                  await sync.appSettings.setAutoUpdateCheck(
                    !sync.appSettings.autoUpdateCheck,
                  );
                  setState(() {});
                },
                trailing: AlignedSwitch(
                  value: sync.appSettings.autoUpdateCheck,
                  onChanged: (v) async {
                    await sync.appSettings.setAutoUpdateCheck(v);
                    setState(() {});
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  static String _baseName(String path) {
    final parts = path.split(RegExp(r'[\\/]'));
    return parts.isEmpty ? path : parts.last;
  }

  Widget _accountCard(
    BuildContext context,
    AppColors colors,
    SyncController sync,
  ) {
    final name = sync.session?.username ?? '—';
    final status = syncStatusLabel(sync.status);
    final detail = syncStatusDetailLabel(sync.statusDetail);
    final dot = syncStatusColor(sync.status, colors);
    final compactAccount = MediaQuery.sizeOf(context).width < 560;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.l),
      child: SurfaceCard(
        child: Padding(
          padding: const EdgeInsets.all(Space.m + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  UserAvatar(
                    key: const Key('settingsAvatarButton'),
                    username: name,
                    avatarBytes: sync.userAvatarBytes,
                    avatarColorHex: sync.userAvatarColor,
                    size: 46,
                    showEditBadge: true,
                    onTap: () => showAvatarPickerDialog(context, sync),
                  ),
                  const SizedBox(width: Space.m + 2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.headline.style.copyWith(
                            color: colors.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sync.session?.serverUrl ?? '—',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.style.copyWith(color: colors.text2),
                        ),
                        const SizedBox(height: Space.xs),
                        Row(
                          children: [
                            StatusDot(color: dot),
                            const SizedBox(width: Space.xs + 2),
                            Flexible(
                              child: Text(
                                detail ?? status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.style.copyWith(
                                  color: colors.text2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!compactAccount) ...[
                    const SizedBox(width: Space.m),
                    if (sync.status == SyncStatus.offline && sync.pinChallenge == null && !sync.authExpired) ...[
                      FilledButton.icon(
                        key: const Key('settingsReconnectButton'),
                        onPressed: () => unawaited(sync.reconnect(manual: true)),
                        icon: Icon(AppIcons.sync, size: 15),
                        label: Text(context.t('立即重连', 'Reconnect')),
                      ),
                      const SizedBox(width: Space.s),
                    ],
                    OutlinedButton(
                      key: const Key('settingsEditAvatar'),
                      onPressed: () => showAvatarPickerDialog(context, sync),
                      child: Text(context.t('设置头像', 'Avatar')),
                    ),
                    const SizedBox(width: Space.s),
                    OutlinedButton.icon(
                      key: const Key('settingsLogout'),
                      onPressed: sync.logout,
                      icon: Icon(AppIcons.logout, size: 15),
                      label: Text(context.t('退出登录', 'Sign out')),
                    ),
                  ],
                ],
              ),
              if (compactAccount) ...[
                const SizedBox(height: Space.m),
                Padding(
                  padding: const EdgeInsets.only(left: 46 + Space.m + 2),
                  child: Wrap(
                    spacing: Space.s,
                    runSpacing: Space.xs,
                    children: [
                      if (sync.status == SyncStatus.offline && sync.pinChallenge == null && !sync.authExpired)
                        FilledButton.icon(
                          key: const Key('settingsReconnectButton'),
                          onPressed: () => unawaited(sync.reconnect(manual: true)),
                          icon: Icon(AppIcons.sync, size: 16),
                          label: Text(context.t('立即重连', 'Reconnect')),
                        ),
                      OutlinedButton(
                        key: const Key('settingsEditAvatar'),
                        onPressed: () => showAvatarPickerDialog(context, sync),
                        child: Text(context.t('设置头像', 'Avatar')),
                      ),
                      OutlinedButton.icon(
                        key: const Key('settingsLogout'),
                        onPressed: sync.logout,
                        icon: Icon(AppIcons.logout, size: 16),
                        label: Text(context.t('退出登录', 'Sign out')),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reconnect(BuildContext context, SyncController sync) async {
    await showWorkCard(
      context: context,
      title: context.t('重新连接服务器', 'Reconnect to server'),
      work: (report) async {
        report(tr('正在重新握手并同步…', 'Re-handshaking and syncing…'));
        final result = await sync.reconnect(manual: true);
        if (!result.ok) throw StateError(result.message);
        return tr('已重新连接并完成同步', 'Reconnected and synced');
      },
    );
  }

  Future<void> _syncNow(BuildContext context, SyncController sync) async {
    await showWorkCard(
      context: context,
      title: context.t('立即同步', 'Sync now'),
      work: (report) async {
        report(context.t('正在上传尚未同步的修改…', 'Syncing pending changes…'));
        final result = sync.status == SyncStatus.offline
            ? await sync.reconnect(manual: true)
            : await sync.syncNow();
        if (!result.ok) throw StateError(result.message);
        return result.message;
      },
    );
  }

  Future<void> _clearCache(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      title: context.t('清缓存重同步', 'Clear cache & resync'),
      body: context.t(
        '将清空本机缓存并从服务器重新拉取。尚未同步的修改会保留并在之后上传。',
        'Clears local cache and pulls fresh data from the server. Unsynced local edits are preserved.',
      ),
      confirmLabel: context.t('重新同步', 'Resync'),
      confirmKey: 'settingsClearCacheConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: context.t('清缓存重同步', 'Clear cache & resync'),
      work: (report) async {
        report(context.t('正在清空缓存并拉取…', 'Clearing cache and pulling…'));
        await sync.clearCacheAndResync(keepOutbox: true);
        if (!sync.signedIn) throw StateError(tr('已退出登录', 'Signed out'));
        return sync.lastError == null
            ? tr('已重新同步', 'Resynced')
            : sync.statusDetail ?? tr('同步未完成', 'Sync incomplete');
      },
    );
  }

  Future<void> _backup(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      title: context.t('备份', 'Backup'),
      body: context.t(
        '将先同步尚未上传的修改，再打包当前账号（含回收站和本地队列）。备份文件本身不加密。',
        'Syncs pending edits first, then packs your entire account (including trash and attachments) into an unencrypted zip.',
      ),
      confirmLabel: context.t('开始备份', 'Start backup'),
      confirmKey: 'settingsBackupConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: context.t('备份', 'Backup'),
      work: (report) async {
        report(tr('正在同步并打包…', 'Syncing and packing…'));
        final pack = await sync.createBackup(syncFirst: true);
        report(tr('正在保存备份文件…', 'Saving backup file…'));
        final path = await sync.savePack(pack.bytes, pack.filename);
        if (path == null) throw StateError(tr('已取消保存', 'Save cancelled'));
        return '${tr('备份已保存', 'Backup saved')}：$path';
      },
    );
  }

  Future<void> _export(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      title: context.t('导出', 'Export'),
      body: context.t(
        '将打包本机当前数据（含回收站和尚未同步的修改）。不会强制先同步。格式与备份相同（$backupFormat）。',
        'Packs current local data without requiring an online sync first ($backupFormat).',
      ),
      confirmLabel: context.t('导出', 'Export'),
      confirmKey: 'settingsExportConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: context.t('导出', 'Export'),
      work: (report) async {
        report(tr('正在打包…', 'Packing…'));
        final pack = await sync.createExport();
        report(tr('正在保存…', 'Saving…'));
        final path = await sync.savePack(pack.bytes, pack.filename);
        if (path == null) throw StateError(tr('已取消保存', 'Save cancelled'));
        return '${tr('已导出', 'Exported')}：$path';
      },
    );
  }

  Future<void> _restore(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      title: context.t('恢复备份', 'Restore backup'),
      body: context.t(
        '将用备份替换当前已登录账号中的数据。用户名和密码不会改变。建议先保存一份恢复前备份。',
        'Replaces items in the signed-in account with the backup archive. Username and password stay unchanged.',
      ),
      confirmLabel: context.t('继续', 'Continue'),
      confirmKey: 'settingsRestoreConfirm',
    );
    if (!ok || !context.mounted) return;
    final saveFirst = await showConfirmCard(
      context: context,
      title: context.t('保存恢复前备份？', 'Save pre-restore backup?'),
      body: context.t(
        '恢复会改写当前账号。先在本机保存一份当前数据，以便出问题后还可以回来。',
        'Save a safety snapshot of your current data locally before restoring?',
      ),
      confirmLabel: context.t('先保存备份', 'Save backup first'),
      cancelLabel: context.t('跳过', 'Skip'),
      confirmKey: 'settingsRestorePreBackup',
    );
    if (!context.mounted) return;
    if (saveFirst) {
      final backedUp = await showWorkCard(
        context: context,
        title: context.t('恢复前备份', 'Pre-restore backup'),
        work: (report) async {
          report(context.t('正在打包当前账号…', 'Packing current account…'));
          final pack = await sync.createBackup(syncFirst: true);
          final path = await sync.savePack(pack.bytes, pack.filename);
          if (path == null) {
            throw StateError(tr('没有保存恢复前备份，已取消', 'Cancelled'));
          }
          return '${tr('备份已保存', 'Backup saved')}：$path';
        },
      );
      if (!backedUp) return;
    }
    if (!context.mounted) return;
    final picked = await sync.backupIo.pickZip();
    if (picked == null) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.t('已取消选择备份文件', 'Cancelled'))),
        );
      }
      return;
    }
    if (!context.mounted) return;
    await showWorkCard(
      context: context,
      title: context.t('恢复备份', 'Restore backup'),
      work: (report) async {
        report(context.t('正在检查备份…', 'Verifying backup…'));
        final pack = decodeBackupZip(picked.bytes);
        if (pack.manifest.format != backupFormat) {
          throw BackupException(tr('不支持的备份格式', 'Unsupported backup format'));
        }
        report(context.t('正在上传并替换当前账号…', 'Uploading and restoring…'));
        await sync.restoreFromBytes(picked.bytes);
        return tr(
          '已恢复 ${pack.items.length} 条，正在同步到这台设备。',
          'Restored ${pack.items.length} items.',
        );
      },
    );
  }

  Future<void> _importV08(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      title: context.t('导入 0.8 备份', 'Import v0.8 backup'),
      body: context.t(
        '这会把一份 v0.8 的 syncnotes-export zip 转成当前账号的数据。v0.9 备份请用「恢复」。',
        'Converts a legacy v0.8 syncnotes-export zip into your current account. For v0.9 backups, use Restore.',
      ),
      confirmLabel: context.t('选择 zip', 'Choose zip'),
      confirmKey: 'settingsImportV08Confirm',
    );
    if (!ok || !context.mounted) return;
    final picked = await sync.backupIo.pickZip();
    if (picked == null) return;
    final format = zipManifestFormat(picked.bytes);
    if (format == backupFormat) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(context.t('这是 v0.9 备份，请使用「恢复」', 'This is a v0.9 backup; use Restore instead')),
          ),
        );
      }
      return;
    }
    if (format != 'syncnotes-export' && format != 'syncnotes-backup') {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.t('不是 v0.8 的备份 zip', 'Not a valid v0.8 export zip'))),
        );
      }
      return;
    }
    if (!context.mounted) return;
    await showWorkCard(
      context: context,
      title: context.t('导入 0.8 备份', 'Import v0.8 backup'),
      work: (report) async {
        report(context.t('正在导入…', 'Importing…'));
        await sync.importV08Bytes(picked.bytes);
        return tr('已导入到当前账号，正在重新同步。', 'Imported into current account.');
      },
    );
  }

  Future<void> _clearPin(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      title: context.t('清除服务器指纹', 'Reset server fingerprint'),
      body: context.t(
        '将清除已保存的服务器传输指纹，并重新连接。连接成功后会固定当前指纹。',
        'Clears the pinned server public-key fingerprint and reconnects.',
      ),
      confirmLabel: context.t('清除并重连', 'Reset & reconnect'),
      confirmKey: 'settingsClearPinConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: context.t('清除服务器指纹', 'Reset server fingerprint'),
      work: (report) async {
        report(context.t('正在重连…', 'Reconnecting…'));
        await sync.clearServerPin();
        return tr('已重新连接并固定当前指纹。', 'Reconnected and pinned new server key.');
      },
    );
  }
}

Future<void> _promptChangePassword(
  BuildContext context,
  SyncController sync,
) async {
  final result = await showOverlayCard<({String current, String next})>(
    context: context,
    builder: (context) => const _ChangePasswordCard(),
  );
  if (result == null) return;
  try {
    await sync.changePassword(
      currentPassword: result.current,
      newPassword: result.next,
    );
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(tr('密码已修改', 'Password updated'))),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('${tr('修改密码失败', 'Failed to change password')}：$e')),
      );
    }
  }
}

class _ChangePasswordCard extends StatefulWidget {
  const _ChangePasswordCard();

  @override
  State<_ChangePasswordCard> createState() => _ChangePasswordCardState();
}

class _ChangePasswordCardState extends State<_ChangePasswordCard> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  void _submit() {
    final cur = _current.text;
    final nxt = _next.text;
    if (cur.isEmpty) {
      setState(() => _error = tr('请输入当前密码', 'Enter your current password'));
      return;
    }
    if (nxt.length < 8) {
      setState(() => _error = tr('新密码至少需要 8 个字符', 'New password must be at least 8 characters'));
      return;
    }
    if (nxt == cur) {
      setState(() => _error = tr('新密码不能与当前密码相同', 'New password must differ from current password'));
      return;
    }
    Navigator.pop(context, (current: cur, next: nxt));
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return OverlayCard(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.t('修改密码', 'Change password'),
            style: AppText.title.style.copyWith(color: colors.text),
          ),
          const SizedBox(height: Space.m),
          TextField(
            key: const Key('changePasswordCurrent'),
            controller: _current,
            obscureText: true,
            autofocus: true,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: context.t('当前密码', 'Current password'),
            ),
          ),
          const SizedBox(height: Space.s),
          TextField(
            key: const Key('changePasswordNext'),
            controller: _next,
            obscureText: true,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: context.t('新密码（至少 8 位）', 'New password (min 8 chars)'),
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.s),
            Text(
              _error!,
              key: const Key('changePasswordError'),
              style: AppText.caption.style.copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: Space.m),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.t('取消', 'Cancel')),
              ),
              const SizedBox(width: Space.xs),
              FilledButton(
                key: const Key('changePasswordSubmit'),
                onPressed: _submit,
                child: Text(context.t('保存', 'Save')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _promptNewRecovery(
  BuildContext context,
  SyncController sync,
) async {
  final password = await showOverlayCard<String>(
    context: context,
    builder: (context) => const _NewRecoveryCard(),
  );
  if (password == null || !context.mounted) return;
  final String code;
  try {
    code = await sync.newRecoveryCode(password);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('${tr('生成恢复码失败', 'Failed to regenerate recovery code')}：$e')),
      );
    }
    return;
  }
  if (!context.mounted) return;
  var copied = false;
  await showOverlayCard<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      final colors = AppColors.ofContext(context);
      return StatefulBuilder(
        builder: (context, setState) => OverlayCard(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.t('请立刻保存新的恢复码', 'Save your new recovery code now'),
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              const SizedBox(height: Space.xs + 2),
              Text(
                context.t('旧恢复码已失效。请妥善保存这份新恢复码，关闭后不再显示。', 'Your old code is invalidated. Save this new recovery code safely.'),
                style: AppText.caption.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.m),
                decoration: BoxDecoration(
                  color: colors.fill,
                  borderRadius: BorderRadius.circular(Radii.small),
                  border: Border.all(color: colors.separator),
                ),
                child: SelectableText(
                  code,
                  key: const Key('newRecoveryValue'),
                  textAlign: TextAlign.center,
                  style: AppText.title.style.copyWith(
                    color: colors.text,
                    fontFamily: FontTokens.mono,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: Space.l),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: code));
                      if (context.mounted) setState(() => copied = true);
                    },
                    icon: Icon(copied ? AppIcons.check : AppIcons.copy, size: 15),
                    label: Text(copied ? context.t('已复制', 'Copied') : context.t('复制', 'Copy')),
                  ),
                  const SizedBox(width: Space.s),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.t('已保存', 'I saved it')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _NewRecoveryCard extends StatefulWidget {
  const _NewRecoveryCard();

  @override
  State<_NewRecoveryCard> createState() => _NewRecoveryCardState();
}

class _NewRecoveryCardState extends State<_NewRecoveryCard> {
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (_password.text.isEmpty) {
      setState(() => _error = tr('请输入当前密码', 'Enter your current password'));
      return;
    }
    Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return OverlayCard(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.t('重新生成恢复码', 'Regenerate recovery code'),
            style: AppText.title.style.copyWith(color: colors.text),
          ),
          const SizedBox(height: Space.s),
          Text(
            context.t('旧恢复码将立即失效。请输入当前密码。', 'Your old recovery code will stop working immediately. Enter your current password.'),
            style: AppText.body.style.copyWith(color: colors.text2),
          ),
          const SizedBox(height: Space.m),
          TextField(
            key: const Key('newRecoveryPassword'),
            controller: _password,
            obscureText: true,
            autofocus: true,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: context.t('当前密码', 'Current password'),
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.s),
            Text(
              _error!,
              key: const Key('newRecoveryError'),
              style: AppText.caption.style.copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: Space.m),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.t('取消', 'Cancel')),
              ),
              const SizedBox(width: Space.xs),
              FilledButton(
                key: const Key('newRecoverySubmit'),
                onPressed: _submit,
                child: Text(context.t('生成', 'Generate')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    super.key,
    required this.icon,
    required this.tint,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.danger = false,
    this.mono = false,
    this.stackTrailing = false,
  });

  final IconData icon;
  final String tint;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  final bool mono;
  final bool stackTrailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final hasSub = subtitle != null && subtitle!.isNotEmpty;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: RowText.title(
            context,
          ).copyWith(color: danger ? colors.danger : colors.text),
        ),
        if (hasSub) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: RowText.secondary(context).copyWith(
              color: colors.text2,
              fontFamilyFallback: mono
                  ? const ['Cascadia Mono', 'Consolas', 'monospace']
                  : null,
            ),
          ),
        ],
      ],
    );
    final head = Row(
      children: [
        SizedBox.square(
          dimension: m.leadTile,
          child: Center(
            child: Icon(
              icon,
              size: m.leadGlyph,
              color: danger ? colors.danger : colors.text2,
            ),
          ),
        ),
        SizedBox(width: m.leadGap),
        Expanded(child: text),
        if (trailing != null && !stackTrailing) ...[
          const SizedBox(width: Space.m),
          trailing!,
        ],
      ],
    );
    final body = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: hasSub ? m.rowTwoLine : m.rowOneLine,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: m.rowPadH,
          vertical: m.rowPadV,
        ),
        child: stackTrailing && trailing != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  head,
                  const SizedBox(height: Space.s),
                  Padding(
                    padding: EdgeInsets.only(left: m.leadTile + m.leadGap),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: trailing is Wrap
                          ? trailing!
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: trailing!,
                            ),
                    ),
                  ),
                ],
              )
            : head,
      ),
    );
    if (onTap == null) return body;
    return InkWell(onTap: onTap, child: body);
  }
}
