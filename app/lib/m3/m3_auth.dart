import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../sync/api.dart';
import '../sync/app_lock.dart';
import '../sync/controller.dart';
import '../sync/transport.dart';
import '../version.dart';
import '../widgets/ui.dart';
import 'm3_components.dart';
import 'm3_theme.dart';

/// Material 3 Expressive sign-in, registration, and recovery-code auth experience.
class M3AuthPage extends StatefulWidget {
  const M3AuthPage({super.key, required this.controller});

  final SyncController controller;

  @override
  State<M3AuthPage> createState() => _M3AuthPageState();
}

enum _AuthMode { login, register, recover }

class _M3AuthPageState extends State<M3AuthPage> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _recovery = TextEditingController();
  final _newPassword = TextEditingController();
  _AuthMode _mode = _AuthMode.login;
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final saved = widget.controller.prefs.getString('syncnotes9.last_server') ??
        widget.controller.prefs.getString('auth.last_server');
    if (saved != null && saved.trim().isNotEmpty) {
      _server.text = saved.trim();
    } else if (kIsWeb) {
      final origin = Uri.base.origin;
      if (origin.startsWith('http://') || origin.startsWith('https://')) {
        _server.text = origin;
      }
    }
  }

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _password.dispose();
    _recovery.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final server = _server.text.trim();
    final user = _user.text.trim();
    if (server.isEmpty) {
      setState(() => _error = context.t('请输入服务器地址', 'Enter a server URL'));
      return;
    }
    if (user.isEmpty) {
      setState(() => _error = context.t('请输入用户名', 'Enter a username'));
      return;
    }
    if (_mode != _AuthMode.recover && _password.text.isEmpty) {
      setState(() => _error = context.t('请输入密码', 'Enter a password'));
      return;
    }
    if (_mode == _AuthMode.register && _password.text.length < 8) {
      setState(() => _error = context.t('密码至少需要 8 位字符', 'Password must be at least 8 characters'));
      return;
    }
    if (_mode == _AuthMode.recover && (_recovery.text.trim().isEmpty || _newPassword.text.length < 8)) {
      setState(
        () => _error = context.t('请输入恢复码和至少 8 位的新密码', 'Enter recovery code and a new password (8+ chars)'),
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    await widget.controller.prefs.setString('syncnotes9.last_server', server);
    try {
      await _runAuth(server, user, acceptNewPin: false);
    } on PinMismatch catch (pin) {
      if (!mounted) return;
      final trust = await showM3ConfirmDialog(
        context: context,
        icon: Icons.verified_user_outlined,
        title: context.t('服务器指纹已变更', 'Server fingerprint changed'),
        message: context.t(
          '旧指纹：${pin.pinned}\n新指纹：${pin.current}\n\n确认这是你的服务器吗？',
          'Previous: ${pin.pinned}\nNew: ${pin.current}\n\nTrust this new fingerprint?',
        ),
        confirmLabel: context.t('信任并继续', 'Trust & continue'),
      );
      if (trust && mounted) {
        try {
          await _runAuth(server, user, acceptNewPin: true);
        } catch (e) {
          if (mounted) setState(() => _error = _formatError(e));
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = _formatError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatError(Object e) {
    if (e is ApiError && e.message.isNotEmpty) return e.message;
    return e.toString();
  }

  Future<void> _runAuth(String server, String user, {required bool acceptNewPin}) {
    return switch (_mode) {
      _AuthMode.login => widget.controller.login(
        server: server,
        username: user,
        password: _password.text,
        acceptNewPin: acceptNewPin,
      ),
      _AuthMode.register => widget.controller.register(
        server: server,
        username: user,
        password: _password.text,
        acceptNewPin: acceptNewPin,
      ),
      _AuthMode.recover => widget.controller.recover(
        server: server,
        username: user,
        recoveryCode: _recovery.text.trim(),
        newPassword: _newPassword.text,
        acceptNewPin: acceptNewPin,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= 820;
    final app = context.findAncestorStateOfType<SyncNotesAppState>();

    final brandPanel = Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: scheme.brightness == Brightness.dark ? 0.32 : 0.48),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(Icons.auto_awesome_mosaic_rounded, color: scheme.onPrimary, size: 28),
              ),
              const SizedBox(height: 24),
              Text('SyncNotes', style: tt.displaySmall?.copyWith(color: scheme.onSurface)),
              const SizedBox(height: 10),
              Text(
                context.t(
                  '为多设备打造的端到端加密工作空间，将日程、倒计时、任务、文档与文件无缝融合。',
                  'End-to-end encrypted workspace unifying schedule, countdowns, tasks, documents, and files.',
                ),
                style: tt.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 28),
              _FeatureRow(
                icon: Icons.today_rounded,
                text: context.t('今日总览、实时倒计时与周期订阅账本', 'Today briefing, live countdowns & subscriptions'),
              ),
              const SizedBox(height: 12),
              _FeatureRow(
                icon: Icons.article_outlined,
                text: context.t('块文档编辑器、快速消息流与加密大文件传输', 'Block editor, quick stream & resumable encrypted files'),
              ),
              const SizedBox(height: 12),
              _FeatureRow(
                icon: Icons.shield_outlined,
                text: context.t('自建服务器零信任传输，离线可用自动同步', 'Self-hosted encrypted sync with full offline support'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(
              'Material 3 Expressive · v$appVersion',
              style: tt.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );

    final formPanel = Padding(
      padding: EdgeInsets.all(wide ? 32 : 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (!wide) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.auto_awesome_mosaic_rounded, color: scheme.onPrimary, size: 22),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      switch (_mode) {
                        _AuthMode.login => context.t('登录 SyncNotes', 'Sign in to SyncNotes'),
                        _AuthMode.register => context.t('创建新账号', 'Create account'),
                        _AuthMode.recover => context.t('使用恢复码重置密码', 'Reset with recovery code'),
                      },
                      style: tt.headlineSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.t('连接到你的自建服务器（兼容 0.8 账号迁移）', 'Connect to your SyncNotes server'),
                      style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  final next = context.isEn ? AppLocaleMode.zh : AppLocaleMode.en;
                  app?.setLocaleMode(next);
                },
                icon: const Icon(Icons.translate_rounded, size: 16),
                label: OpticalText(context.isEn ? '中文' : 'English'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: M3EConnectedButtonGroup<_AuthMode>(
              selected: _mode,
              tonal: true,
              onSelected: (m) {
                if (_busy) return;
                setState(() {
                  _mode = m;
                  _error = null;
                });
              },
              options: [
                M3EButtonOption(value: _AuthMode.login, label: context.t('登录', 'Sign in')),
                M3EButtonOption(value: _AuthMode.register, label: context.t('注册', 'Register')),
                M3EButtonOption(value: _AuthMode.recover, label: context.t('恢复', 'Recover')),
              ],
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            key: const Key('m3ServerField'),
            controller: _server,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: context.t('服务器地址', 'Server URL'),
              hintText: 'https://syncnotes.example.com',
              prefixIcon: const Icon(Icons.dns_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('m3UsernameField'),
            controller: _user,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: context.t('用户名', 'Username'),
              prefixIcon: const Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 12),
          if (_mode != _AuthMode.recover)
            TextField(
              key: const Key('m3PasswordField'),
              controller: _password,
              enabled: !_busy,
              obscureText: _obscure,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: context.t('密码', 'Password'),
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            )
          else ...[
            TextField(
              key: const Key('m3RecoveryField'),
              controller: _recovery,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: context.t('恢复码', 'Recovery code'),
                prefixIcon: const Icon(Icons.vpn_key_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('m3NewPasswordField'),
              controller: _newPassword,
              enabled: !_busy,
              obscureText: _obscure,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: context.t('新密码（至少 8 位）', 'New password (8+ chars)'),
                prefixIcon: const Icon(Icons.lock_reset_rounded),
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _error!,
                style: tt.bodySmall?.copyWith(color: scheme.onErrorContainer),
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('m3AuthSubmit'),
            onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: _busy
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: scheme.onPrimary),
                  )
                : OpticalText(
                    switch (_mode) {
                      _AuthMode.login => context.t('登录', 'Sign in'),
                      _AuthMode.register => context.t('注册新账号', 'Create account'),
                      _AuthMode.recover => context.t('重置并登录', 'Reset & sign in'),
                    },
                  ),
          ),
        ],
      ),
    );

    return Scaffold(
      key: const Key('m3AuthPage'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 880 : 440),
              child: M3ExpressiveCard(
                padding: EdgeInsets.zero,
                borderRadius: BorderRadius.circular(M3Tokens.rHero),
                child: wide
                    ? IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 5, child: brandPanel),
                            Expanded(flex: 6, child: formPanel),
                          ],
                        ),
                      )
                    : formPanel,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
          ),
        ),
      ],
    );
  }
}

/// Shows the one-time recovery code after new account registration.
Future<void> showM3RecoveryCodeDialog(BuildContext context, String code) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final tt = Theme.of(ctx).textTheme;
      var copied = false;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          icon: Icon(Icons.vpn_key_rounded, size: 28, color: scheme.primary),
          title: Text(ctx.t('请妥善保存恢复码', 'Save your recovery code')),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  ctx.t(
                    '恢复码仅显示这一次，用于忘记密码时重置账号。请复制到安全位置保存。',
                    'Shown only once. Store it safely to reset your password if forgotten.',
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SelectableText(
                    code,
                    textAlign: TextAlign.center,
                    style: tt.titleMedium?.copyWith(
                      fontFamily: 'monospace',
                      letterSpacing: 1.1,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (ctx.mounted) setState(() => copied = true);
                  },
                  icon: Icon(copied ? Icons.check_rounded : Icons.copy_rounded, size: 18),
                  label: OpticalText(copied ? ctx.t('已复制恢复码', 'Copied') : ctx.t('复制恢复码', 'Copy code')),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              key: const Key('m3RecoveryConfirm'),
              onPressed: () => Navigator.pop(ctx),
              child: OpticalText(ctx.t('我已保存', 'I saved it')),
            ),
          ],
        ),
      );
    },
  );
}

/// Material 3 Expressive App Lock gate.
///
/// Keeps [child] permanently mounted inside a [Stack] so locking on background
/// never disposes open editors or discards unsaved work.
class M3AppLockGate extends StatefulWidget {
  const M3AppLockGate({
    super.key,
    required this.lock,
    required this.child,
    this.initiallyLocked,
    this.onLockChanged,
  });

  final AppLock lock;
  final Widget child;
  final bool? initiallyLocked;
  final ValueChanged<bool>? onLockChanged;

  @override
  State<M3AppLockGate> createState() => _M3AppLockGateState();
}

class _M3AppLockGateState extends State<M3AppLockGate> with WidgetsBindingObserver {
  final _pin = TextEditingController();
  bool _locked = false;
  bool _checking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _locked = widget.initiallyLocked ?? widget.lock.enabled;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pin.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused || state == AppLifecycleState.hidden) &&
        widget.lock.enabled &&
        !_locked) {
      setState(() {
        _locked = true;
        _pin.clear();
        _error = null;
      });
      widget.onLockChanged?.call(true);
    }
  }

  Future<void> _unlock() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final ok = await widget.lock.verify(_pin.text.trim());
    if (!mounted) return;
    if (ok) {
      setState(() {
        _checking = false;
        _locked = false;
        _pin.clear();
        _error = null;
      });
      widget.onLockChanged?.call(false);
    } else {
      setState(() {
        _checking = false;
        _error = context.t('PIN 不正确', 'Incorrect PIN');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: _locked,
          child: AbsorbPointer(
            absorbing: _locked,
            child: widget.child,
          ),
        ),
        if (_locked)
          Positioned.fill(
            child: Scaffold(
              key: const Key('m3AppLockScreen'),
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: M3ExpressiveCard(
                        borderRadius: BorderRadius.circular(M3Tokens.rHero),
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Icon(Icons.lock_rounded, size: 28, color: scheme.onPrimaryContainer),
                            ),
                            const SizedBox(height: 16),
                            Text(context.t('SyncNotes 已锁定', 'SyncNotes Locked'), style: tt.headlineSmall),
                            const SizedBox(height: 6),
                            Text(
                              context.t('输入设备 PIN 以继续', 'Enter your device PIN to continue'),
                              style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 20),
                            TextField(
                              controller: _pin,
                              enabled: !_checking,
                              obscureText: true,
                              autofocus: true,
                              keyboardType: TextInputType.number,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              textAlign: TextAlign.center,
                              onSubmitted: (_) => _unlock(),
                              decoration: InputDecoration(
                                hintText: context.t('输入 PIN', 'Enter PIN'),
                                errorText: _error,
                              ),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                onPressed: _checking ? null : _unlock,
                                child: OpticalText(
                                  _checking
                                      ? context.t('验证中…', 'Checking…')
                                      : context.t('解锁', 'Unlock'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
