import 'dart:async';

import 'package:flutter/cupertino.dart';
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
import 'apple_components.dart';
import 'apple_theme.dart';

/// Authentic Apple-style sign-in, registration, and recovery-code experience.
class AppleAuthPage extends StatefulWidget {
  const AppleAuthPage({super.key, required this.controller});

  final SyncController controller;

  @override
  State<AppleAuthPage> createState() => _AppleAuthPageState();
}

enum _AppleAuthMode { login, register, recover }

class _AppleAuthPageState extends State<AppleAuthPage> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _recovery = TextEditingController();
  final _newPassword = TextEditingController();
  _AppleAuthMode _mode = _AppleAuthMode.login;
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
    if (_mode != _AppleAuthMode.recover && _password.text.isEmpty) {
      setState(() => _error = context.t('请输入密码', 'Enter a password'));
      return;
    }
    if (_mode == _AppleAuthMode.register && _password.text.length < 8) {
      setState(() => _error = context.t('密码至少需要 8 位字符', 'Password must be at least 8 characters'));
      return;
    }
    if (_mode == _AppleAuthMode.recover && (_recovery.text.trim().isEmpty || _newPassword.text.length < 8)) {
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
      final trust = await showAppleConfirmDialog(
        context: context,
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
      _AppleAuthMode.login => widget.controller.login(
        server: server,
        username: user,
        password: _password.text,
        acceptNewPin: acceptNewPin,
      ),
      _AppleAuthMode.register => widget.controller.register(
        server: server,
        username: user,
        password: _password.text,
        acceptNewPin: acceptNewPin,
      ),
      _AppleAuthMode.recover => widget.controller.recover(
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
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final app = context.findAncestorStateOfType<SyncNotesAppState>();

    return Scaffold(
      key: const Key('appleAuthPage'),
      backgroundColor: pal.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AppleCard(
                padding: const EdgeInsets.all(28),
                borderRadius: BorderRadius.circular(AppleTokens.rSheet),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        AppleIconBadge(
                          icon: CupertinoIcons.doc_text_fill,
                          color: pal.accent,
                          size: 46,
                          iconSize: 24,
                        ),
                        AppleButton(
                          tone: AppleButtonTone.plain,
                          icon: CupertinoIcons.globe,
                          label: context.isEn ? '中文' : 'English',
                          onPressed: () => app?.setLocaleMode(
                            context.isEn ? AppLocaleMode.zh : AppLocaleMode.en,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      switch (_mode) {
                        _AppleAuthMode.login => context.t('登录 SyncNotes', 'Sign in to SyncNotes'),
                        _AppleAuthMode.register => context.t('创建 SyncNotes 账号', 'Create Account'),
                        _AppleAuthMode.recover => context.t('使用恢复码重置密码', 'Recover Account'),
                      },
                      style: tt.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.t('连接到你的自建加密服务器 · v$appVersion', 'Connect to your private server · v$appVersion'),
                      style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
                    ),
                    const SizedBox(height: 18),
                    AppleSlidingSegmented<_AppleAuthMode>(
                      expand: true,
                      selected: _mode,
                      onSelected: (m) {
                        if (_busy) return;
                        setState(() {
                          _mode = m;
                          _error = null;
                        });
                      },
                      options: [
                        AppleSegmentOption(value: _AppleAuthMode.login, label: context.t('登录', 'Sign in')),
                        AppleSegmentOption(value: _AppleAuthMode.register, label: context.t('注册', 'Register')),
                        AppleSegmentOption(value: _AppleAuthMode.recover, label: context.t('恢复', 'Recover')),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      key: const Key('appleServerField'),
                      controller: _server,
                      enabled: !_busy,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: context.t('服务器地址', 'Server URL'),
                        hintText: 'https://syncnotes.example.com',
                        prefixIcon: const Icon(CupertinoIcons.globe, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('appleUsernameField'),
                      controller: _user,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: context.t('用户名', 'Username'),
                        prefixIcon: const Icon(CupertinoIcons.person, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_mode != _AppleAuthMode.recover)
                      TextField(
                        key: const Key('applePasswordField'),
                        controller: _password,
                        enabled: !_busy,
                        obscureText: _obscure,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: context.t('密码', 'Password'),
                          prefixIcon: const Icon(CupertinoIcons.lock, size: 18),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash, size: 18),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      )
                    else ...[
                      TextField(
                        key: const Key('appleRecoveryField'),
                        controller: _recovery,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: context.t('恢复码', 'Recovery code'),
                          prefixIcon: const Icon(CupertinoIcons.shield, size: 18),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('appleNewPasswordField'),
                        controller: _newPassword,
                        enabled: !_busy,
                        obscureText: _obscure,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: context.t('新密码（至少 8 位）', 'New password (8+ chars)'),
                          prefixIcon: const Icon(CupertinoIcons.lock_rotation, size: 18),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash, size: 18),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: pal.red.withValues(alpha: pal.isDark ? 0.22 : 0.10),
                          borderRadius: BorderRadius.circular(AppleTokens.rControl),
                        ),
                        child: Text(_error!, style: tt.bodySmall?.copyWith(color: pal.red)),
                      ),
                    ],
                    const SizedBox(height: 20),
                    AppleButton(
                      key: const Key('appleAuthSubmit'),
                      expand: true,
                      height: 44,
                      label: _busy
                          ? context.t('请稍候…', 'Please wait…')
                          : switch (_mode) {
                              _AppleAuthMode.login => context.t('登录', 'Sign in'),
                              _AppleAuthMode.register => context.t('创建账号', 'Create account'),
                              _AppleAuthMode.recover => context.t('重置并登录', 'Reset & sign in'),
                            },
                      onPressed: _busy ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showAppleRecoveryCodeDialog(BuildContext context, String code) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final pal = ApplePalette.of(ctx);
      final tt = Theme.of(ctx).textTheme;
      var copied = false;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(ctx.t('请妥善保存恢复码', 'Save Your Recovery Code')),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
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
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: pal.fill,
                    borderRadius: BorderRadius.circular(AppleTokens.rControl),
                  ),
                  child: SelectableText(
                    code,
                    textAlign: TextAlign.center,
                    style: tt.titleMedium?.copyWith(fontFamily: 'monospace', letterSpacing: 1.0),
                  ),
                ),
                const SizedBox(height: 12),
                AppleButton(
                  tone: AppleButtonTone.tinted,
                  expand: true,
                  icon: copied ? CupertinoIcons.checkmark : CupertinoIcons.doc_on_doc,
                  label: copied ? ctx.t('已复制恢复码', 'Copied') : ctx.t('复制恢复码', 'Copy code'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (ctx.mounted) setState(() => copied = true);
                  },
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              key: const Key('appleRecoveryConfirm'),
              onPressed: () => Navigator.pop(ctx),
              child: OpticalText(ctx.t('我已保存', 'I saved it')),
            ),
          ],
        ),
      );
    },
  );
}

/// Apple App Lock Gate — keeps [child] mounted inside a [Stack] so locking
/// never disposes open editors or loses unsaved text.
class AppleAppLockGate extends StatefulWidget {
  const AppleAppLockGate({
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
  State<AppleAppLockGate> createState() => _AppleAppLockGateState();
}

class _AppleAppLockGateState extends State<AppleAppLockGate> with WidgetsBindingObserver {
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
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: _locked,
          child: AbsorbPointer(absorbing: _locked, child: widget.child),
        ),
        if (_locked)
          Positioned.fill(
            child: Scaffold(
              key: const Key('appleAppLockScreen'),
              backgroundColor: pal.canvas,
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: AppleCard(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppleIconBadge(icon: CupertinoIcons.lock_fill, color: pal.accent, size: 48, iconSize: 22),
                            const SizedBox(height: 14),
                            Text(context.t('SyncNotes 已锁定', 'SyncNotes Locked'), style: tt.titleLarge),
                            const SizedBox(height: 4),
                            Text(
                              context.t('输入设备 PIN 以继续', 'Enter device PIN to unlock'),
                              style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
                            ),
                            const SizedBox(height: 18),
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
                            const SizedBox(height: 14),
                            AppleButton(
                              expand: true,
                              height: 40,
                              label: _checking ? context.t('验证中…', 'Checking…') : context.t('解锁', 'Unlock'),
                              onPressed: _checking ? null : _unlock,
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
