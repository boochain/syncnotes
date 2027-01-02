import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../sync/app_lock.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

enum AppLockAction { set, change, remove }

/// Ask for a new PIN (twice) or the current PIN to turn the lock off.
Future<bool> showAppLockDialog(BuildContext context, {required AppLock lock, required AppLockAction action}) async {
  final ok = await showOverlayCard<bool>(
    context: context,
    builder: (context) => OverlayCard(width: 390, child: _AppLockForm(lock: lock, action: action)),
  );
  return ok ?? false;
}

class _AppLockForm extends StatefulWidget {
  const _AppLockForm({required this.lock, required this.action});
  final AppLock lock;
  final AppLockAction action;

  @override
  State<_AppLockForm> createState() => _AppLockFormState();
}

class _AppLockFormState extends State<_AppLockForm> {
  final _current = TextEditingController();
  final _pin = TextEditingController();
  final _again = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _pin.dispose();
    _again.dispose();
    super.dispose();
  }

  bool get _needsCurrent => widget.action != AppLockAction.set;

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    if (_needsCurrent && !await widget.lock.verify(_current.text)) {
      error = tr('当前 PIN 不对', 'Incorrect current PIN');
    } else if (widget.action != AppLockAction.remove) {
      if (!AppLock.validPin(_pin.text)) {
        error = tr('PIN 需要 4–12 位数字', 'PIN must be 4–12 digits');
      } else if (_pin.text != _again.text) {
        error = tr('两次输入的 PIN 不一样', 'PINs do not match');
      }
    }
    if (error == null) {
      if (widget.action == AppLockAction.remove) {
        await widget.lock.clear();
      } else {
        await widget.lock.setPin(_pin.text);
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error == null) Navigator.of(context).pop(true);
  }

  Widget _field(String key, TextEditingController ctl, String label, {bool submit = false}) => Padding(
        padding: const EdgeInsets.only(bottom: Space.s),
        child: TextField(
          key: Key(key),
          controller: ctl,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: label,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
          ),
          onSubmitted: submit ? (_) => _submit() : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final title = switch (widget.action) {
      AppLockAction.set => tr('设置应用锁 PIN', 'Set App Lock PIN'),
      AppLockAction.change => tr('修改应用锁 PIN', 'Change App Lock PIN'),
      AppLockAction.remove => tr('关闭应用锁', 'Disable App Lock'),
    };
    return PopScope(
      canPop: !_busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppText.title.style.copyWith(color: colors.text)),
          const SizedBox(height: Space.xs + 2),
          Text(
            tr(
              '只锁住这台设备上的界面，不加密本地数据。忘了 PIN 只能清除本应用数据后重新登录。',
              'Locks the UI on this device only. If you forget the PIN, clear app data and sign in again.',
            ),
            style: AppText.caption.style.copyWith(color: colors.text3),
          ),
          const SizedBox(height: Space.m),
          if (_needsCurrent) _field('appLockCurrent', _current, tr('当前 PIN', 'Current PIN'), submit: widget.action == AppLockAction.remove),
          if (widget.action != AppLockAction.remove) ...[
            _field('appLockNew', _pin, tr('新 PIN（4–12 位数字）', 'New PIN (4–12 digits)')),
            _field('appLockAgain', _again, tr('再输入一次', 'Confirm new PIN'), submit: true),
          ],
          if (_error != null)
            Text(_error!, key: const Key('appLockError'), style: AppText.caption.style.copyWith(color: colors.danger)),
          const SizedBox(height: Space.m),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                child: Text(tr('取消', 'Cancel')),
              ),
              const SizedBox(width: Space.s),
              FilledButton(
                key: const Key('appLockSave'),
                onPressed: _busy ? null : _submit,
                child: Text(widget.action == AppLockAction.remove ? tr('关闭', 'Disable') : tr('保存', 'Save')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
