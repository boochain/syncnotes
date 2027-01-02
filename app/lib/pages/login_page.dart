import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../platform/discovery.dart';
import '../sync/api.dart';
import '../sync/controller.dart';
import '../sync/transport.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../version.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.controller, this.discover});

  final SyncController controller;

  /// Override LAN discovery in tests. The real lookup never accepts a new fingerprint.
  final Future<List<DiscoveredServer>> Function()? discover;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final TextEditingController _server = TextEditingController(text: _initialServerUrl());
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _recovery = TextEditingController();
  final _newPassword = TextEditingController();
  bool _recovering = false;
  bool _busy = false;
  String? _error;

  String _initialServerUrl() {
    final saved = widget.controller.prefs.getString('syncnotes9.last_server');
    if (saved != null && saved.trim().isNotEmpty) return saved.trim();
    if (kIsWeb) {
      final origin = Uri.base.origin;
      if (origin.startsWith('http://') || origin.startsWith('https://')) {
        return origin;
      }
    }
    return 'http://127.0.0.1:7700';
  }

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    _recovery.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function({required bool acceptNewPin}) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      try {
        await action(acceptNewPin: false);
      } on PinMismatch catch (e) {
        if (!mounted) return;
        final accept = await _confirmPin(e);
        if (accept == true) {
          await action(acceptNewPin: true);
        } else {
          if (mounted) setState(() => _error = e.toString());
        }
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _error = e.message.isEmpty ? e.toString() : e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _discover() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final found = await (widget.discover ?? discoverLanServers)();
      if (!mounted) return;
      if (found.isEmpty) {
        setState(() => _error = tr('局域网里没有找到 SyncNotes 服务器，仍可手动填写地址', 'No SyncNotes server found on LAN; enter URL manually'));
        return;
      }
      if (found.length == 1) {
        _server.text = found.single.url;
        return;
      }
      final picked = await showOverlayCard<DiscoveredServer>(
        context: context,
        builder: (context) {
          final colors = AppColors.ofContext(context);
          return OverlayCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.t('局域网中的服务器', 'Servers on LAN'),
                  style: AppText.title.style.copyWith(color: colors.text),
                ),
                const SizedBox(height: Space.s),
                for (final server in found)
                  ListTile(
                    key: Key('discovered-${server.url}'),
                    title: Text(server.name),
                    subtitle: Text(server.url),
                    onTap: () => Navigator.pop(context, server),
                  ),
              ],
            ),
          );
        },
      );
      if (picked != null) _server.text = picked.url;
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirmPin(PinMismatch e) {
    return showOverlayCard<bool>(
      context: context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t('服务器公钥已变更', 'Server Public Key Changed'),
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              const SizedBox(height: Space.s),
              Text(
                context.t(
                  '本地固定指纹：${e.pinned}\n当前指纹：${e.current}\n\n如果这是你刚重启或升级的服务器，可以接受新指纹。生产环境请先确认服务器没有被替换。',
                  'Pinned fingerprint: ${e.pinned}\nCurrent fingerprint: ${e.current}\n\nTrust the new key if you restarted or upgraded your server.',
                ),
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(context.t('取消', 'Cancel')),
                  ),
                  FilledButton(
                    key: const Key('acceptNewPin'),
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(context.t('接受新指纹', 'Trust new key')),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Scaffold(
      backgroundColor: colors.sidebar,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final margin = PageInsets.of(context);
            final split = constraints.maxWidth >= 720;
            return SingleChildScrollView(
              padding: margin,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight - margin.vertical),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: split ? 800 : 420),
                    // No outline: a soft layered shadow separates the card
                    // from the base (Refactoring UI / Fluent shadow16).
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(Radii.large),
                        boxShadow: colors.isDark
                            ? const [BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, 8))]
                            : const [
                                BoxShadow(color: Color(0x0A000000), blurRadius: 2),
                                BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, 8)),
                              ],
                      ),
                      child: Material(
                        key: const Key('pageLogin'),
                        color: colors.elevated,
                        surfaceTintColor: Colors.transparent,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.large)),
                        clipBehavior: Clip.antiAlias,
                        child: split
                            ? IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(width: 324, child: _brand(colors, split: true)),
                                    Expanded(child: _form(colors)),
                                  ],
                                ),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [_brand(colors, split: false), _form(colors)],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _brand(AppColors colors, {required bool split}) {
    final panelBg = colors.isDark ? const Color(0xFF14161D) : const Color(0xFFF3F6FB);
    final borderSide = BorderSide(color: colors.separator);
    Widget feature(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: Space.m),
      child: Row(
        children: [
          Icon(icon, size: 17, color: colors.accent),
          const SizedBox(width: Space.m),
          Expanded(
            child: Text(text, style: AppText.body.style.copyWith(color: colors.text2)),
          ),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: panelBg,
        border: split ? Border(right: borderSide) : Border(bottom: borderSide),
      ),
      child: Padding(
        padding: EdgeInsets.all(split ? Space.xxl : Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: colors.accentFill,
                borderRadius: BorderRadius.circular(Radii.medium),
              ),
              child: Icon(AppIcons.note, color: Colors.white, size: 22),
            ),
            const SizedBox(height: Space.l),
            Text('SyncNotes', style: AppText.display.style.copyWith(color: colors.text, fontSize: 24)),
            const SizedBox(height: Space.xs + 2),
            Text(
              context.t('在这台设备上登录。消息、笔记、任务与日历实时同步。', 'Sign in on this device. Messages, notes, tasks, and calendar stay in sync.'),
              style: AppText.body.style.copyWith(color: colors.text2),
            ),
            if (split) ...[
              const SizedBox(height: Space.l),
              feature(AppIcons.overview, context.t('总览仪表盘，一站直达日程、任务与倒计时', 'Unified overview for schedule, tasks & countdowns')),
              feature(AppIcons.inbox(), context.t('消息、笔记和文件，一个收件箱', 'Messages, notes & files in one inbox')),
              feature(AppIcons.sync, context.t('自建服务器端到端同步，离线可用', 'Self-hosted sync, offline-first')),
              const Spacer(),
              const SizedBox(height: Space.xl),
              Text('v$appVersion', style: AppText.caption.style.copyWith(color: colors.text3)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _form(AppColors colors) {
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xl, Space.xxl, Space.xl),
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _recovering
                        ? context.t('重置密码', 'Reset password')
                        : context.t('登录', 'Sign in'),
                    style: AppText.headline.style.copyWith(color: colors.text),
                  ),
                ),
                if (app != null)
                  TextButton.icon(
                    key: const Key('loginLangToggle'),
                    onPressed: () => app.setLocaleMode(
                      context.isEn ? AppLocaleMode.zh : AppLocaleMode.en,
                    ),
                    icon: Icon(AppIcons.translate, size: 15),
                    label: Text(context.isEn ? '中文' : 'English'),
                  ),
              ],
            ),
            const SizedBox(height: Space.xs),
            Text(
              _recovering
                  ? context.t('输入注册时保存的恢复码，并设置新密码。', 'Enter your recovery code and choose a new password.')
                  : context.t('连接到你的 SyncNotes 服务器（旧版 0.8 账号密码可直接登录）。', 'Connect to your SyncNotes server.'),
              style: AppText.caption.style.copyWith(color: colors.text2),
            ),
            const SizedBox(height: Space.xxl),
            TextField(
              key: const Key('loginServer'),
              controller: _server,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: context.t('服务器', 'Server URL'),
                hintText: 'http://127.0.0.1:7700',
                prefixIcon: Icon(AppIcons.server, size: 18),
                suffixIcon: (!kIsWeb || widget.discover != null)
                    ? IconButton(
                        key: const Key('discoverLan'),
                        tooltip: context.t('在局域网中查找服务器', 'Discover LAN servers'),
                        onPressed: _busy ? null : _discover,
                        icon: Icon(AppIcons.wifiSearch),
                      )
                    : null,
              ),
              keyboardType: TextInputType.url,
              autofillHints: const [AutofillHints.url],
            ),
            const SizedBox(height: Space.l),
            TextField(
              key: const Key('loginUsername'),
              controller: _username,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: context.t('用户名', 'Username'),
                prefixIcon: Icon(AppIcons.person, size: 18),
              ),
              autofillHints: const [AutofillHints.username],
            ),
            if (!_recovering) ...[
              const SizedBox(height: Space.l),
              TextField(
                key: const Key('loginPassword'),
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: context.t('密码', 'Password'),
                  prefixIcon: Icon(AppIcons.lock, size: 18),
                ),
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: _busy
                    ? null
                    : (_) => _run(
                        ({required acceptNewPin}) => widget.controller.login(
                          server: _server.text,
                          username: _username.text,
                          password: _password.text,
                          acceptNewPin: acceptNewPin,
                        ),
                      ),
              ),
            ],
            if (_recovering) ...[
              const SizedBox(height: Space.l),
              TextField(
                key: const Key('loginRecoveryCode'),
                controller: _recovery,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: context.t('恢复码', 'Recovery code'),
                  prefixIcon: Icon(AppIcons.key, size: 18),
                ),
              ),
              const SizedBox(height: Space.l),
              TextField(
                key: const Key('loginNewPassword'),
                controller: _newPassword,
                enabled: !_busy,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: context.t('新密码', 'New password'),
                  prefixIcon: Icon(AppIcons.lockReset, size: 18),
                ),
                textInputAction: TextInputAction.done,
                onSubmitted: _busy
                    ? null
                    : (_) => _run(
                        ({required acceptNewPin}) => widget.controller.recover(
                          server: _server.text,
                          username: _username.text,
                          recoveryCode: _recovery.text,
                          newPassword: _newPassword.text,
                          acceptNewPin: acceptNewPin,
                        ),
                      ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: Space.m),
              Text(
                _error!,
                key: const Key('loginError'),
                style: AppText.caption.style.copyWith(color: colors.danger),
              ),
            ],
            const SizedBox(height: Space.l),
            if (_busy)
              const Center(
                child: Padding(padding: EdgeInsets.all(Space.s), child: CircularProgressIndicator()),
              ),
            if (!_busy && !_recovering) ...[
              SizedBox(
                height: 36,
                child: FilledButton(
                  key: const Key('loginSubmit'),
                  onPressed: () => _run(
                    ({required acceptNewPin}) => widget.controller.login(
                      server: _server.text,
                      username: _username.text,
                      password: _password.text,
                      acceptNewPin: acceptNewPin,
                    ),
                  ),
                  child: Text(context.t('登录', 'Sign in')),
                ),
              ),
              const SizedBox(height: Space.s),
              SizedBox(
                height: 36,
                child: OutlinedButton(
                  key: const Key('registerSubmit'),
                  onPressed: () => _run(({required acceptNewPin}) async {
                    await widget.controller.register(
                      server: _server.text,
                      username: _username.text,
                      password: _password.text,
                      acceptNewPin: acceptNewPin,
                    );
                  }),
                  child: Text(context.t('注册新账号', 'Create account')),
                ),
              ),
              const SizedBox(height: Space.xs),
              Align(
                child: TextButton(
                  key: const Key('showRecover'),
                  onPressed: () => setState(() => _recovering = true),
                  child: Text(context.t('忘记密码？用恢复码重置', 'Forgot password? Use recovery code')),
                ),
              ),
            ],
            if (!_busy && _recovering) ...[
              SizedBox(
                height: 36,
                child: FilledButton(
                  key: const Key('recoverSubmit'),
                  onPressed: () => _run(
                    ({required acceptNewPin}) => widget.controller.recover(
                      server: _server.text,
                      username: _username.text,
                      recoveryCode: _recovery.text,
                      newPassword: _newPassword.text,
                      acceptNewPin: acceptNewPin,
                    ),
                  ),
                  child: Text(context.t('重置并登录', 'Reset & sign in')),
                ),
              ),
              const SizedBox(height: Space.s),
              Align(
                child: TextButton(
                  onPressed: () => setState(() => _recovering = false),
                  child: Text(context.t('返回登录', 'Back to sign in')),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> showRecoveryCodeDialog(BuildContext context, String code) {
  if (code.isEmpty) return Future<void>.value();
  var copied = false;
  return showOverlayCard<void>(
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
                context.t('请立刻保存恢复码', 'Save your recovery code now'),
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              const SizedBox(height: Space.xs + 2),
              Text(
                context.t('这是找回账号的唯一方式。只显示一次，请抄写或复制到安全的地方。', 'This is the only way to recover your account. Shown only once.'),
                style: AppText.body.style.copyWith(color: colors.text2),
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
                  key: const Key('recoveryCodeValue'),
                  code,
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
                    key: const Key('ackRecoveryCode'),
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
