import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../sync/app_lock.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

/// Covers the app with an opaque lock screen until the PIN is entered, at
/// start and whenever the app comes back from the background.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.lock, required this.child});

  final AppLock lock;
  final Widget child;

  @override
  State<AppLockGate> createState() => AppLockGateState();
}

class AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late bool _locked = widget.lock.enabled;
  final _pin = TextEditingController();
  String? _error;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pin.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (widget.lock.enabled && !_locked) setState(() => _locked = true);
    }
  }

  Future<void> _unlock() async {
    if (_checking) return;
    setState(() => _checking = true);
    final ok = await widget.lock.verify(_pin.text);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _error = ok ? null : tr('PIN 不对', 'Incorrect PIN');
      if (ok) {
        _locked = false;
        _pin.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Stack(
      children: [
        widget.child,
        if (_locked)
          Positioned.fill(
            child: Material(
              key: const Key('appLockScreen'),
              color: colors.background,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_outline, size: 40, color: colors.text2),
                        const SizedBox(height: Space.m),
                        Text(tr('SyncNotes 已锁定', 'SyncNotes Locked'), style: AppText.title.style.copyWith(color: colors.text)),
                        const SizedBox(height: Space.m),
                        TextField(
                          key: const Key('appLockPinField'),
                          controller: _pin,
                          autofocus: true,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          textAlign: TextAlign.center,
                          decoration: InputDecoration(
                            hintText: tr('输入 PIN', 'Enter PIN'),
                            errorText: _error,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
                          ),
                          onSubmitted: (_) => _unlock(),
                        ),
                        const SizedBox(height: Space.m),
                        FilledButton(
                          key: const Key('appLockUnlock'),
                          onPressed: _checking ? null : _unlock,
                          child: Text(tr('解锁', 'Unlock')),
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
