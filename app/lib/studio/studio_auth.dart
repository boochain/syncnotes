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
import 'studio_primitives.dart';
import 'studio_theme.dart';

/// Clean, restrained Linear / Things 3-grade Auth screen.
class StudioAuthPage extends StatefulWidget {
  const StudioAuthPage({super.key, required this.controller});

  final SyncController controller;

  @override
  State<StudioAuthPage> createState() => _StudioAuthPageState();
}

enum _AuthMode { login, register, recover }

class _StudioAuthPageState extends State<StudioAuthPage> {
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
      setState(() => _error = context.t('请输入服务器地址', 'Enter server URL'));
      return;
    }
    if (user.isEmpty) {
      setState(() => _error = context.t('请输入用户名', 'Enter username'));
      return;
    }
    if (_mode != _AuthMode.recover && _password.text.isEmpty) {
      setState(() => _error = context.t('请输入密码', 'Enter password'));
      return;
    }
    if (_mode == _AuthMode.register && _password.text.length < 8) {
      setState(() => _error = context.t('密码至少 8 位', 'Password must be at least 8 characters'));
      return;
    }
    if (_mode == _AuthMode.recover && (_recovery.text.trim().isEmpty || _newPassword.text.length < 8)) {
      setState(() => _error = context.t('请输入恢复码与至少 8 位新密码', 'Enter recovery code and 8+ char password'));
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
      final trust = await showStudioConfirm(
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
          if (mounted) setState(() => _error = e is ApiError && e.message.isNotEmpty ? e.message : '$e');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiError && e.message.isNotEmpty ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    final p = StudioPalette.of(context);
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    return Scaffold(
      key: const Key('studioAuthPage'),
      backgroundColor: p.sidebar,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 388),
              child: Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: p.canvas,
                  borderRadius: BorderRadius.circular(p.cardRadius + 4),
                  border: Border.all(color: p.border),
                  boxShadow: p.isDark
                      ? null
                      : const [BoxShadow(color: Color(0x0B000000), blurRadius: 24, offset: Offset(0, 8))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: p.accent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(CupertinoIcons.doc_text, size: 17, color: p.onAccent),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('SyncNotes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.ink)),
                              Text('v$appVersion', style: TextStyle(fontSize: 11.5, color: p.ink3)),
                            ],
                          ),
                        ),
                        StudioButton(
                          variant: StudioBtnVariant.ghost,
                          height: 28,
                          label: context.isEn ? '中文' : 'EN',
                          onPressed: () => app?.setLocaleMode(context.isEn ? AppLocaleMode.zh : AppLocaleMode.en),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    StudioSegmented<_AuthMode>(
                      expand: true,
                      height: 34,
                      selected: _mode,
                      onSelected: (m) {
                        if (_busy) return;
                        setState(() {
                          _mode = m;
                          _error = null;
                        });
                      },
                      options: [
                        StudioOption(value: _AuthMode.login, label: context.t('登录', 'Sign in')),
                        StudioOption(value: _AuthMode.register, label: context.t('注册', 'Register')),
                        StudioOption(value: _AuthMode.recover, label: context.t('恢复', 'Recover')),
                      ],
                    ),
                    const SizedBox(height: 18),
                    OpticalText(
                      context.t('服务器地址', 'Server URL'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.ink2),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('studioServerField'),
                      controller: _server,
                      enabled: !_busy,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(hintText: 'https://syncnotes.example.com'),
                    ),
                    const SizedBox(height: 12),
                    OpticalText(
                      context.t('用户名', 'Username'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.ink2),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('studioUsernameField'),
                      controller: _user,
                      enabled: !_busy,
                      decoration: InputDecoration(hintText: context.t('输入用户名', 'Enter username')),
                    ),
                    const SizedBox(height: 12),
                    if (_mode != _AuthMode.recover) ...[
                      OpticalText(
                        context.t('密码', 'Password'),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.ink2),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const Key('studioPasswordField'),
                        controller: _password,
                        enabled: !_busy,
                        obscureText: _obscure,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          hintText: context.t('输入密码', 'Enter password'),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash, size: 16),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                    ] else ...[
                      OpticalText(
                        context.t('恢复码', 'Recovery code'),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.ink2),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const Key('studioRecoveryField'),
                        controller: _recovery,
                        enabled: !_busy,
                        decoration: InputDecoration(hintText: context.t('输入保存的恢复码', 'Enter saved recovery code')),
                      ),
                      const SizedBox(height: 12),
                      OpticalText(
                        context.t('新密码（至少 8 位）', 'New password (8+ chars)'),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: p.ink2),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const Key('studioNewPasswordField'),
                        controller: _newPassword,
                        enabled: !_busy,
                        obscureText: _obscure,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          hintText: context.t('设置新密码', 'Enter new password'),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash, size: 16),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: p.dangerSoft,
                          borderRadius: BorderRadius.circular(p.controlRadius),
                        ),
                        child: Text(_error!, style: TextStyle(fontSize: 12.5, color: p.danger)),
                      ),
                    ],
                    const SizedBox(height: 18),
                    StudioButton(
                      key: const Key('studioAuthSubmit'),
                      expand: true,
                      height: 38,
                      label: _busy
                          ? context.t('正在连接…', 'Connecting…')
                          : switch (_mode) {
                              _AuthMode.login => context.t('登录', 'Sign in'),
                              _AuthMode.register => context.t('创建账号', 'Create account'),
                              _AuthMode.recover => context.t('重置并登录', 'Reset & sign in'),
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

Future<void> showStudioRecoveryDialog(BuildContext context, String code) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final p = StudioPalette.of(ctx);
      var copied = false;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(ctx.t('保存你的恢复码', 'Save recovery code')),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  ctx.t(
                    '此恢复码仅显示一次，忘记密码时可用于找回账号，请务必妥善保存。',
                    'Shown only once. Keep it safe to recover your account if you forget your password.',
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.fill,
                    borderRadius: BorderRadius.circular(p.controlRadius),
                    border: Border.all(color: p.border),
                  ),
                  child: SelectableText(
                    code,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w600, color: p.ink),
                  ),
                ),
                const SizedBox(height: 10),
                StudioButton(
                  variant: StudioBtnVariant.outline,
                  expand: true,
                  icon: copied ? CupertinoIcons.checkmark : CupertinoIcons.doc_on_doc,
                  label: copied ? ctx.t('已复制', 'Copied') : ctx.t('复制恢复码', 'Copy code'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (ctx.mounted) setState(() => copied = true);
                  },
                ),
              ],
            ),
          ),
          actions: [
            StudioButton(
              key: const Key('studioRecoveryConfirm'),
              label: ctx.t('我已保存', 'I saved it'),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
      );
    },
  );
}

/// Stack-based App Lock Gate (preserves mounted editors & unsaved state).
class StudioAppLockGate extends StatefulWidget {
  const StudioAppLockGate({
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
  State<StudioAppLockGate> createState() => _StudioAppLockGateState();
}

class _StudioAppLockGateState extends State<StudioAppLockGate> with WidgetsBindingObserver {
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
    final p = StudioPalette.of(context);
    return Stack(
      children: [
        ExcludeSemantics(excluding: _locked, child: AbsorbPointer(absorbing: _locked, child: widget.child)),
        if (_locked)
          Positioned.fill(
            child: Scaffold(
              key: const Key('studioAppLockScreen'),
              backgroundColor: p.sidebar,
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: p.canvas,
                      borderRadius: BorderRadius.circular(p.cardRadius + 2),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.lock, size: 26, color: p.accent),
                        const SizedBox(height: 12),
                        OpticalText(
                          context.t('SyncNotes 已锁定', 'SyncNotes Locked'),
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.ink),
                        ),
                        const SizedBox(height: 16),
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
                            hintText: context.t('输入设备 PIN', 'Enter PIN'),
                            errorText: _error,
                          ),
                        ),
                        const SizedBox(height: 14),
                        StudioButton(
                          expand: true,
                          height: 36,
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
      ],
    );
  }
}
