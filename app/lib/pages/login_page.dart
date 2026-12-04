import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sync/api.dart';
import '../sync/controller.dart';
import '../sync/transport.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.controller});

  final SyncController controller;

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

  Future<void> _run(
    Future<void> Function({required bool acceptNewPin}) action,
  ) async {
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
                '服务器公钥已变更',
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              const SizedBox(height: Space.s),
              Text(
                '本地固定指纹：${e.pinned}\n当前指纹：${e.current}\n\n如果这是你刚重启的开发服务器，可以接受新指纹。生产环境请先确认服务器没有被替换。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('取消'),
                  ),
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
      backgroundColor: colors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final margin = PageInsets.of(context);
            return SingleChildScrollView(
              padding: margin,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - margin.vertical,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Material(
                      key: const Key('pageLogin'),
                      color: colors.elevated,
                      elevation: Elevation.level1,
                      shadowColor: Colors.transparent,
                      borderRadius: BorderRadius.circular(Radii.card),
                      child: Padding(
                        padding: const EdgeInsets.all(Space.l),
                        child: AutofillGroup(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'SyncNotes',
                                style: AppText.headline.style.copyWith(
                                  color: colors.text,
                                ),
                              ),
                              const SizedBox(height: Space.s),
                              Text(
                                '创建账号或登录，然后即可在这台设备上同步一条最小记录。',
                                style: AppText.body.style.copyWith(
                                  color: colors.text2,
                                ),
                              ),
                              const SizedBox(height: Space.l),
                              TextField(
                                key: const Key('loginServer'),
                                controller: _server,
                                enabled: !_busy,
                                decoration: const InputDecoration(
                                  labelText: '服务器',
                                  hintText: 'http://127.0.0.1:7700',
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
                                ),
                                autofillHints: const [AutofillHints.password],
                              ),
                              if (_recovering) ...[
                                const SizedBox(height: Space.m),
                                TextField(
                                  key: const Key('loginRecoveryCode'),
                                  controller: _recovery,
                                  enabled: !_busy,
                                  decoration: const InputDecoration(
                                    labelText: '恢复码',
                                  ),
                                ),
                                const SizedBox(height: Space.m),
                                TextField(
                                  key: const Key('loginNewPassword'),
                                  controller: _newPassword,
                                  enabled: !_busy,
                                  obscureText: true,
                                  decoration: const InputDecoration(
                                    labelText: '新密码',
                                  ),
                                ),
                              ],
                              if (_error != null) ...[
                                const SizedBox(height: Space.m),
                                Text(
                                  _error!,
                                  key: const Key('loginError'),
                                  style: AppText.caption.style.copyWith(
                                    color: colors.danger,
                                  ),
                                ),
                              ],
                              const SizedBox(height: Space.l),
                              if (_busy)
                                const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(Space.s),
                                    child: CircularProgressIndicator(),
                                  ),
                                ),
                              if (!_busy && !_recovering) ...[
                                FilledButton(
                                  key: const Key('loginSubmit'),
                                  onPressed: () => _run(
                                    ({required acceptNewPin}) =>
                                        widget.controller.login(
                                          server: _server.text,
                                          username: _username.text,
                                          password: _password.text,
                                          acceptNewPin: acceptNewPin,
                                        ),
                                  ),
                                  child: const Text('登录'),
                                ),
                                const SizedBox(height: Space.s),
                                OutlinedButton(
                                  key: const Key('registerSubmit'),
                                  onPressed: () =>
                                      _run(({required acceptNewPin}) async {
                                        await widget.controller.register(
                                          server: _server.text,
                                          username: _username.text,
                                          password: _password.text,
                                          acceptNewPin: acceptNewPin,
                                        );
                                      }),
                                  child: const Text('注册'),
                                ),
                                TextButton(
                                  key: const Key('showRecover'),
                                  onPressed: () =>
                                      setState(() => _recovering = true),
                                  child: const Text('用恢复码重置密码'),
                                ),
                              ],
                              if (!_busy && _recovering) ...[
                                FilledButton(
                                  key: const Key('recoverSubmit'),
                                  onPressed: () => _run(
                                    ({required acceptNewPin}) =>
                                        widget.controller.recover(
                                          server: _server.text,
                                          username: _username.text,
                                          recoveryCode: _recovery.text,
                                          newPassword: _newPassword.text,
                                          acceptNewPin: acceptNewPin,
                                        ),
                                  ),
                                  child: const Text('重置并登录'),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      setState(() => _recovering = false),
                                  child: const Text('返回登录'),
                                ),
                              ],
                            ],
                          ),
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
            Text(
              '请立刻保存恢复码',
              style: AppText.title.style.copyWith(color: colors.text),
            ),
            const SizedBox(height: Space.s),
            Text(
              '这是找回账号的唯一方式。只显示一次，请抄写或复制到安全的地方。',
              style: AppText.body.style.copyWith(color: colors.text2),
            ),
            const SizedBox(height: Space.m),
            SelectableText(
              key: const Key('recoveryCodeValue'),
              code,
              style: AppText.title.style.copyWith(
                color: colors.text,
                letterSpacing: 1.2,
              ),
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
