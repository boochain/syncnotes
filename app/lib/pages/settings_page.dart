import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../platform/desktop.dart';
import '../platform/support.dart';
import '../sync/app_lock.dart';
import '../sync/backup.dart';
import '../sync/controller.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../version.dart';
import '../widgets/confirm_card.dart';
import 'app_lock_dialog.dart';
import '../widgets/overlay_card.dart';
import '../widgets/stage.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => SettingsPageState();
}

class SettingsPageState extends State<SettingsPage> {
  Widget _appLockTile(AppColors colors) {
    final prefs = AppScope.maybeOf(context)?.prefs;
    if (prefs == null) return const SizedBox.shrink();
    final lock = AppLock(prefs);
    return ListTile(
      key: const Key('settingsAppLock'),
      contentPadding: EdgeInsets.zero,
      title: Text('应用锁', style: AppText.body.style.copyWith(color: colors.text)),
      subtitle: Text(
        lock.enabled ? '已开启。回到前台时需要输入 PIN。' : '用 4–12 位 PIN 锁住这台设备上的界面（不加密数据）。',
        style: AppText.caption.style.copyWith(color: colors.text3),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lock.enabled)
            TextButton(
              key: const Key('settingsAppLockChange'),
              onPressed: () => _appLock(lock, AppLockAction.change),
              child: const Text('修改 PIN'),
            ),
          Switch(
            key: const Key('settingsAppLockSwitch'),
            value: lock.enabled,
            onChanged: (_) => _appLock(lock, lock.enabled ? AppLockAction.remove : AppLockAction.set),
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
    return PageFrame(
      pageKey: const Key('pageSettings'),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
        children: [
              _sectionLabel(colors, '外观'),
              Text(
                '材质只用普通毛玻璃。可以换一张壁纸，没有液态玻璃、流体背景或折射。',
                style: AppText.caption.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.s),
              _themeRow(context, app, colors),
              if (sync != null) ...[
                const SizedBox(height: Space.s),
                Wrap(
                  spacing: Space.s,
                  children: [
                    OutlinedButton(
                      key: const Key('settingsWallpaper'),
                      onPressed: () async {
                        final file = await openFile(
                          acceptedTypeGroups: const [
                            XTypeGroup(label: '图片', extensions: ['png', 'jpg', 'jpeg', 'webp']),
                          ],
                        );
                        if (file == null) return;
                        await sync.appSettings.setWallpaper(file.path);
                        if (context.mounted) setState(() {});
                      },
                      child: const Text('自定义壁纸'),
                    ),
                    TextButton(
                      key: const Key('settingsWallpaperClear'),
                      onPressed: () async {
                        await sync.appSettings.setWallpaper(null);
                        if (context.mounted) setState(() {});
                      },
                      child: const Text('去掉壁纸'),
                    ),
                  ],
                ),
                if (sync.appSettings.wallpaperPath != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(
                      '壁纸只作背景。毛玻璃仍是普通模糊，Windows 上不使用背景模糊。',
                      style: AppText.caption.style.copyWith(color: colors.text3),
                    ),
                  ),
              ],
              if (sync != null) ...[
                const SizedBox(height: Space.l),
                Text('通知与已读', style: AppText.title.style.copyWith(color: colors.text)),
                SwitchListTile(
                  key: const Key('settingsNotifications'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('通知', style: AppText.body.style.copyWith(color: colors.text)),
                  subtitle: Text('应用内提醒。关闭后不再弹出本地通知。', style: AppText.caption.style.copyWith(color: colors.text3)),
                  value: sync.appSettings.notificationsEnabled,
                  onChanged: (v) async {
                    await sync.appSettings.setNotificationsEnabled(v);
                    setState(() {});
                  },
                ),
                SwitchListTile(
                  key: const Key('settingsGlobalRead'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('默认全局已读', style: AppText.body.style.copyWith(color: colors.text)),
                  subtitle: Text(
                    sync.appSettings.globalRead ? '在一台设备上标为已读后，其他设备也会同步。' : '已读只记在这台设备上（默认）。打开后改为全局同步。',
                    style: AppText.caption.style.copyWith(color: colors.text3),
                  ),
                  value: sync.appSettings.globalRead,
                  onChanged: (v) async {
                    await sync.appSettings.setGlobalRead(v);
                    setState(() {});
                  },
                ),
                _appLockTile(colors),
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
                const SizedBox(height: Space.s),
                _actionGroup(colors, [
                  _action(colors, const Key('settingsSyncNow'), '立即同步', () => _syncNow(context, sync)),
                  _action(colors, const Key('settingsBackup'), '备份', () => _backup(context, sync)),
                  _action(colors, const Key('settingsExport'), '导出', () => _export(context, sync)),
                  _action(colors, const Key('settingsRestore'), '恢复', () => _restore(context, sync)),
                  _action(colors, const Key('settingsImportV08'), '导入 0.8 备份', () => _importV08(context, sync)),
                  _action(colors, const Key('settingsClearCache'), '清缓存重同步', () => _clearCache(context, sync)),
                  _action(colors, const Key('settingsChangePassword'), '修改密码', () => _promptChangePassword(context, sync)),
                  _action(colors, const Key('settingsNewRecovery'), '重新生成恢复码', () => _promptNewRecovery(context, sync)),
                  _action(colors, const Key('settingsClearPin'), '清除服务器指纹', () => _clearPin(context, sync)),
                ]),
                const SizedBox(height: Space.s),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    key: const Key('settingsLogout'),
                    onPressed: sync.logout,
                    child: const Text('退出登录'),
                  ),
                ),
              ],
              if (isDesktop) ...[
                const SizedBox(height: Space.l),
                Text('窗口与托盘', style: AppText.title.style.copyWith(color: colors.text)),
                SwitchListTile(
                  key: const Key('settingsCloseToTray'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('关闭窗口时最小化到托盘', style: AppText.body.style.copyWith(color: colors.text)),
                  subtitle: Text(
                    (sync?.appSettings.closeToTray ?? true)
                        ? '点关闭只是把窗口藏进托盘，程序还在。要退出：右键托盘图标选「退出」，或本页的「退出程序」。没有托盘图标时，关闭仍会退出。'
                        : '点关闭会退出 SyncNotes。',
                    style: AppText.caption.style.copyWith(color: colors.text3),
                  ),
                  value: sync?.appSettings.closeToTray ?? true,
                  onChanged: sync == null
                      ? null
                      : (v) async {
                          await sync.appSettings.setCloseToTray(v);
                          if (v) await DesktopShell.instance.ensureTray();
                          await DesktopShell.instance.applyClosePolicy();
                          setState(() {});
                        },
                ),
                SwitchListTile(
                  key: const Key('settingsStartMinimized'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('启动时最小化到托盘', style: AppText.body.style.copyWith(color: colors.text)),
                  subtitle: Text(
                    '登录后启动只留托盘图标。开机自启也遵守这个开关。没有托盘时启动仍会显示窗口。',
                    style: AppText.caption.style.copyWith(color: colors.text3),
                  ),
                  value: sync?.appSettings.startMinimized ?? false,
                  onChanged: sync == null
                      ? null
                      : (v) async {
                          await sync.appSettings.setStartMinimized(v);
                          setState(() {});
                        },
                ),
                SwitchListTile(
                  key: const Key('settingsAutoStart'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('开机自启', style: AppText.body.style.copyWith(color: colors.text)),
                  subtitle: Text(
                    '登录系统时启动 SyncNotes。不会附加 --hidden，是否藏进托盘由「启动时最小化」决定。',
                    style: AppText.caption.style.copyWith(color: colors.text3),
                  ),
                  value: sync?.appSettings.autoStart ?? false,
                  onChanged: sync == null
                      ? null
                      : (v) async {
                          final ok = await DesktopShell.setAutoStart(v);
                          if (!ok) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('开机自启没有写成功')));
                            }
                            return;
                          }
                          await sync.appSettings.setAutoStart(v);
                          setState(() {});
                        },
                ),
                const SizedBox(height: Space.s),
                OutlinedButton(
                  key: const Key('settingsQuitApp'),
                  onPressed: () => DesktopShell.instance.quit(),
                  child: const Text('退出程序'),
                ),
                Text(
                  '结束 SyncNotes。打开「关闭窗口时最小化到托盘」后，点窗口的关闭按钮不会退出。',
                  style: AppText.caption.style.copyWith(color: colors.text3),
                ),
              ],
              const SizedBox(height: Space.xl),
              Text(
                '版本 $appVersion · 全新重写，不兼容 0.8',
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
            ],
          ),
    );
  }

  Widget _sectionLabel(AppColors colors, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xs),
      child: Text(text, style: AppText.title.style.copyWith(color: colors.text)),
    );
  }

  Widget _themeRow(BuildContext context, SyncNotesAppState? app, AppColors colors) {
    Widget chip(ThemeMode mode, String label) {
      final selected = (app?.themeMode ?? ThemeMode.system) == mode;
      return Expanded(
        child: SelectMark(
          key: Key('theme-$mode'),
          label: label,
          selected: selected,
          expand: true,
          onTap: app == null ? () {} : () => app.setThemeMode(mode),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(Radii.small),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.xs),
        child: Row(
          children: [
            chip(ThemeMode.system, '跟随系统'),
            chip(ThemeMode.light, '浅色'),
            chip(ThemeMode.dark, '深色'),
          ],
        ),
      ),
    );
  }

  Widget _actionGroup(AppColors colors, List<Widget> rows) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.fill,
        borderRadius: BorderRadius.circular(Radii.small),
      ),
      child: Column(children: rows),
    );
  }

  Widget _action(AppColors colors, Key key, String label, VoidCallback onTap) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: SizedBox(
        height: Sizes.bar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.m),
          child: Row(
            children: [
              Expanded(child: Text(label, style: AppText.body.style.copyWith(color: colors.text))),
              Icon(Icons.chevron_right, size: 16, color: colors.text3),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _syncNow(BuildContext context, SyncController sync) async {
    final anchor = globalRectOf(context);
    await showWorkCard(
      context: context,
      title: '立即同步',
      work: (report) async {
        report('正在上传尚未同步的修改…');
        final result = await sync.syncNow();
        if (!result.ok) throw StateError(result.message);
        return result.message;
      },
    );
    // anchor reserved so the card could later grow from the button; showWorkCard is centered.
    assert(anchor == null || true);
  }

  Future<void> _clearCache(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      anchor: globalRectOf(context),
      title: '清缓存重同步',
      body: '将清空本机缓存并从服务器重新拉取。尚未同步的修改会保留并在之后上传。这不会把已经同步过的内容再发一遍。',
      confirmLabel: '重新同步',
      confirmKey: 'settingsClearCacheConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: '清缓存重同步',
      work: (report) async {
        report('正在清空缓存并拉取…');
        await sync.clearCacheAndResync(keepOutbox: true);
        if (!sync.signedIn) throw StateError('已退出登录');
        return sync.lastError == null ? '已重新同步' : sync.statusDetail ?? '同步未完成';
      },
    );
  }

  Future<void> _backup(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      anchor: globalRectOf(context),
      title: '备份',
      body: '将先同步尚未上传的修改，再打包当前账号（含回收站和本地队列）。备份文件本身不加密。在线时会向服务器取一份完整导出，再叠加上尚未推送的本地更改。',
      confirmLabel: '开始备份',
      confirmKey: 'settingsBackupConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: '备份',
      work: (report) async {
        report('正在同步并打包…');
        final pack = await sync.createBackup(syncFirst: true);
        report('正在保存备份文件…');
        final path = await sync.savePack(pack.bytes, pack.filename);
        if (path == null) throw StateError('已取消保存');
        return '备份已保存：$path';
      },
    );
  }

  Future<void> _export(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      anchor: globalRectOf(context),
      title: '导出',
      body: '将打包本机当前数据（含回收站和尚未同步的修改）。不会强制先同步。格式与备份相同（$backupFormat）。文件本身不加密。',
      confirmLabel: '导出',
      confirmKey: 'settingsExportConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: '导出',
      work: (report) async {
        report('正在打包…');
        final pack = await sync.createExport();
        report('正在保存…');
        final path = await sync.savePack(pack.bytes, pack.filename);
        if (path == null) throw StateError('已取消保存');
        return '已导出：$path';
      },
    );
  }

  Future<void> _restore(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      anchor: globalRectOf(context),
      title: '恢复备份',
      body: '将用备份替换当前已登录账号中的数据。用户名和密码不会改变。建议先保存一份恢复前备份。',
      confirmLabel: '继续',
      confirmKey: 'settingsRestoreConfirm',
    );
    if (!ok || !context.mounted) return;
    final saveFirst = await showConfirmCard(
      context: context,
      title: '保存恢复前备份？',
      body: '恢复会改写当前账号。先在本机保存一份当前数据，以便出问题后还可以回来。',
      confirmLabel: '先保存备份',
      cancelLabel: '跳过',
      confirmKey: 'settingsRestorePreBackup',
    );
    if (!context.mounted) return;
    if (saveFirst) {
      await showWorkCard(
        context: context,
        title: '恢复前备份',
        work: (report) async {
          report('正在打包当前账号…');
          final pack = await sync.createBackup(syncFirst: true);
          final path = await sync.savePack(pack.bytes, pack.filename);
          if (path == null) throw StateError('没有保存恢复前备份，已取消');
          return '备份已保存：$path';
        },
      );
    }
    if (!context.mounted) return;
    final picked = await sync.backupIo.pickZip();
    if (picked == null) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('已取消选择备份文件')));
      }
      return;
    }
    if (!context.mounted) return;
    await showWorkCard(
      context: context,
      title: '恢复备份',
      work: (report) async {
        report('正在检查备份…');
        final pack = decodeBackupZip(picked.bytes);
        if (pack.manifest.format != backupFormat) {
          throw BackupException('不支持的备份格式');
        }
        report('正在上传并替换当前账号…');
        await sync.restoreFromBytes(picked.bytes);
        return '已恢复 ${pack.items.length} 条，正在同步到这台设备。';
      },
    );
  }

  Future<void> _importV08(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      anchor: globalRectOf(context),
      title: '导入 0.8 备份',
      body: '这会把一份 v0.8 的 syncnotes-export zip 转成当前账号的数据。不会自动迁移，也不会打开 v0.8 的数据目录。v0.9 备份请用「恢复」。',
      confirmLabel: '选择 zip',
      confirmKey: 'settingsImportV08Confirm',
    );
    if (!ok || !context.mounted) return;
    final picked = await sync.backupIo.pickZip();
    if (picked == null) return;
    final format = zipManifestFormat(picked.bytes);
    if (format == backupFormat) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('这是 v0.9 备份，请使用「恢复」')));
      }
      return;
    }
    if (format != 'syncnotes-export' && format != 'syncnotes-backup') {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('不是 v0.8 的备份 zip')));
      }
      return;
    }
    if (!context.mounted) return;
    await showWorkCard(
      context: context,
      title: '导入 0.8 备份',
      work: (report) async {
        report('正在导入…');
        await sync.importV08Bytes(picked.bytes);
        return '已导入到当前账号，正在重新同步。';
      },
    );
  }

  Future<void> _clearPin(BuildContext context, SyncController sync) async {
    final ok = await showConfirmCard(
      context: context,
      anchor: globalRectOf(context),
      title: '清除服务器指纹',
      body: '将清除已保存的服务器传输指纹，并重新连接。连接成功后会固定当前指纹。',
      confirmLabel: '清除并重连',
      confirmKey: 'settingsClearPinConfirm',
    );
    if (!ok || !context.mounted) return;
    await showWorkCard(
      context: context,
      title: '清除服务器指纹',
      work: (report) async {
        report('正在重连…');
        await sync.clearServerPin();
        return '已重新连接并固定当前指纹。';
      },
    );
  }
}

Future<void> _promptChangePassword(BuildContext context, SyncController sync) async {
  final current = TextEditingController();
  final next = TextEditingController();
  try {
    final ok = await showOverlayCard<bool>(
      context: context,
      anchor: globalRectOf(context),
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
      anchor: globalRectOf(context),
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
