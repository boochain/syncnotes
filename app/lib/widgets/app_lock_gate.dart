import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../sync/app_lock.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'ui.dart';

/// Covers the app with an opaque lock screen until the PIN is entered, at
/// start and whenever the app comes back from the background.
class AppLockGate extends StatefulWidget {
  const AppLockGate({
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
  State<AppLockGate> createState() => AppLockGateState();
}

class AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late bool _locked = widget.initiallyLocked ?? widget.lock.enabled;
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
      if (widget.lock.enabled && !_locked) {
        setState(() => _locked = true);
        widget.onLockChanged?.call(true);
      }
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
    if (ok) widget.onLockChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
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
            child: Material(
              key: const Key('appLockScreen'),
              color: colors.canvas,
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(Space.xl),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: SurfaceCard(
                        padding: const EdgeInsets.all(Space.xxl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 48,
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: colors.accentContainer,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(AppIcons.lock, size: 22, color: colors.onAccentContainer),
                              ),
                            ),
                            const SizedBox(height: Space.m),
                            Text(
                              tr('SyncNotes 已锁定', 'SyncNotes Locked'),
                              textAlign: TextAlign.center,
                              style: AppText.title.style.copyWith(color: colors.text),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tr('输入设备 PIN 以继续', 'Enter your device PIN to continue'),
                              textAlign: TextAlign.center,
                              style: AppText.caption.style.copyWith(color: colors.text2),
                            ),
                            const SizedBox(height: Space.l),
                            TextField(
                              key: const Key('appLockPinField'),
                              controller: _pin,
                              autofocus: true,
                              obscureText: true,
                              keyboardType: TextInputType.number,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              textAlign: TextAlign.center,
                              style: AppText.title.style.copyWith(color: colors.text, letterSpacing: 4),
                              decoration: InputDecoration(
                                hintText: tr('输入 PIN', 'Enter PIN'),
                                errorText: _error,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
                              ),
                              onSubmitted: (_) => _unlock(),
                            ),
                            const SizedBox(height: Space.m),
                            SizedBox(
                              height: 38,
                              child: FilledButton(
                                key: const Key('appLockUnlock'),
                                onPressed: _checking ? null : _unlock,
                                child: Text(tr('解锁', 'Unlock')),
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
