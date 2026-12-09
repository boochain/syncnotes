import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/discovery.dart';
import '../sync/api.dart';
import '../sync/controller.dart';
import '../sync/transport.dart';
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
  final _server = TextEditingController(text: 'http://127.0.0.1:7700');
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _recovery = TextEditingController();
  final _newPassword = TextEditingController();
  bool _recovering = false;
  bool _busy = false;
  String? _error;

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
      await action(acceptNewPin: false);
    } on PinMismatch catch (e) {
      final accept = await _confirmPin(e);
      if (accept == true) {
        await action(acceptNewPin: true);
      } else {
        rethrow;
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
        setState(() => _error = '局域网里没有找到 SyncNotes 服务器，仍可手动填写地址');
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
                Text('局域网中的服务器', style: AppText.title.style.copyWith(color: colors.text)),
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
              Text('服务器公钥已变更', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '本地固定指纹：${e.pinned}\n当前指纹：${e.current}\n\n如果这是你刚重启的开发服务器，可以接受新指纹。生产环境请先确认服务器没有被替换。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                  FilledButton(
                    key: const Key('acceptNewPin'),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('接受新指纹'),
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
                    constraints: BoxConstraints(maxWidth: split ? 840 : 440),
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
                                    SizedBox(width: 320, child: _brand(colors, split: true)),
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
    const onBrand = Colors.white;
    Widget feature(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: Space.m),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(Radii.small),
            ),
            child: Icon(icon, size: 16, color: onBrand),
          ),
          const SizedBox(width: Space.m),
          Expanded(
            child: Text(text, style: AppText.body.style.copyWith(color: onBrand)),
          ),
        ],
      ),
    );
    final start = colors.isDark ? const Color(0xFF1E4F8F) : const Color(0xFF0F5FA8);
    final end = colors.isDark ? const Color(0xFF3B2F7A) : const Color(0xFF4B3BA8);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [start, end]),
      ),
      child: Padding(
        padding: EdgeInsets.all(split ? Space.xxl : Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(Radii.medium + 2),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
              ),
              child: Icon(Icons.menu_book_rounded, color: start, size: 24),
            ),
            const SizedBox(height: Space.l),
            Text('SyncNotes', style: AppText.display.style.copyWith(color: onBrand)),
            const SizedBox(height: Space.s),
            Text(
              '在这台设备上登录。消息、笔记和任务与你的服务器同步。',
              style: AppText.body.style.copyWith(color: onBrand.withValues(alpha: 0.9)),
            ),
            if (split) ...[
              const SizedBox(height: Space.l),
              feature(Icons.bolt_rounded, '消息、笔记和文件，一个收件箱'),
              feature(Icons.cloud_sync_outlined, '自建服务器同步，离线可用'),
              feature(Icons.devices_rounded, 'Windows · Android · 网页'),
              const Spacer(),
              const SizedBox(height: Space.xl),
              Text('v$appVersion', style: AppText.caption.style.copyWith(color: onBrand.withValues(alpha: 0.75))),
            ],
          ],
        ),
      ),
    );
  }

  Widget _form(AppColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxl, Space.xxl, Space.xl),
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_recovering ? '重置密码' : '登录', style: AppText.headline.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.xs),
            Text(
              _recovering ? '输入注册时保存的恢复码，并设置新密码。' : '连接到你的 SyncNotes 服务器。',
              style: AppText.caption.style.copyWith(color: colors.text2),
            ),
            const SizedBox(height: Space.xl),
            TextField(
              key: const Key('loginServer'),
              controller: _server,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: '服务器',
                hintText: 'http://127.0.0.1:7700',
                prefixIcon: const Icon(Icons.dns_outlined, size: 18),
                suffixIcon: IconButton(
                  key: const Key('discoverLan'),
                  tooltip: '在局域网中查找服务器',
                  onPressed: _busy ? null : _discover,
                  icon: const Icon(Icons.wifi_find_outlined),
                ),
              ),
              keyboardType: TextInputType.url,
              autofillHints: const [AutofillHints.url],
            ),
            const SizedBox(height: Space.m),
            TextField(
              key: const Key('loginUsername'),
              controller: _username,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: '用户名',
                prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
              ),
              autofillHints: const [AutofillHints.username],
            ),
            const SizedBox(height: Space.m),
            TextField(
              key: const Key('loginPassword'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '密码',
                prefixIcon: Icon(Icons.lock_outline_rounded, size: 18),
              ),
              autofillHints: const [AutofillHints.password],
            ),
            if (_recovering) ...[
              const SizedBox(height: Space.m),
              TextField(
                key: const Key('loginRecoveryCode'),
                controller: _recovery,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '恢复码', prefixIcon: Icon(Icons.key_rounded, size: 18)),
              ),
              const SizedBox(height: Space.m),
              TextField(
                key: const Key('loginNewPassword'),
                controller: _newPassword,
                enabled: !_busy,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '新密码',
                  prefixIcon: Icon(Icons.lock_reset_rounded, size: 18),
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
                height: 40,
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
                  child: const Text('登录'),
                ),
              ),
              const SizedBox(height: Space.s),
              SizedBox(
                height: 40,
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
                  child: const Text('注册新账号'),
                ),
              ),
              const SizedBox(height: Space.s),
              Align(
                child: TextButton(
                  key: const Key('showRecover'),
                  onPressed: () => setState(() => _recovering = true),
                  child: const Text('忘记密码？用恢复码重置'),
                ),
              ),
            ],
            if (!_busy && _recovering) ...[
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(40)),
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
                child: const Text('重置并登录'),
              ),
              TextButton(onPressed: () => setState(() => _recovering = false), child: const Text('返回登录')),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> showRecoveryCodeDialog(BuildContext context, String code) {
  if (code.isEmpty) return Future<void>.value();
  return showOverlayCard<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      final colors = AppColors.ofContext(context);
      return OverlayCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('请立刻保存恢复码', style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.s),
            Text('这是找回账号的唯一方式。只显示一次，请抄写或复制到安全的地方。', style: AppText.body.style.copyWith(color: colors.text2)),
            const SizedBox(height: Space.m),
            SelectableText(
              key: const Key('recoveryCodeValue'),
              code,
              style: AppText.title.style.copyWith(color: colors.text, letterSpacing: 1.2),
            ),
            const SizedBox(height: Space.m),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                  },
                  child: const Text('复制'),
                ),
                FilledButton(
                  key: const Key('ackRecoveryCode'),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('已保存'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
