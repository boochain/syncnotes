import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'overlay_card.dart';

Future<bool> showConfirmCard({
  required BuildContext context,
  required String title,
  required String body,
  String? confirmLabel,
  String? cancelLabel,
  bool danger = false,
  Rect? anchor,
  String? confirmKey,
}) async {
  final confirmText = confirmLabel ?? tr('确认', 'Confirm');
  final cancelText = cancelLabel ?? tr('取消', 'Cancel');
  final ok = await showOverlayCard<bool>(
    context: context,
    anchor: anchor,
    builder: (context) {
      final colors = AppColors.ofContext(context);
      return OverlayCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.s),
            Text(body, style: AppText.body.style.copyWith(color: colors.text2)),
            const SizedBox(height: Space.m),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: Text(cancelText)),
                const SizedBox(width: Space.s),
                FilledButton(
                  key: confirmKey == null ? null : Key(confirmKey),
                  style: danger
                      ? FilledButton.styleFrom(backgroundColor: colors.danger, foregroundColor: Colors.white)
                      : null,
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(confirmText),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return ok == true;
}

/// A non-dismissible progress card. [work] reports status text and returns
/// the success message; thrown errors are shown as the failure state.
/// Returns `true` when [work] completed without throwing.
Future<bool> showWorkCard({
  required BuildContext context,
  required String title,
  required Future<String> Function(void Function(String status) report) work,
  String? closeLabel,
}) async {
  final ok = await showOverlayCard<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _WorkCard(
      title: title,
      work: work,
      closeLabel: closeLabel ?? tr('完成', 'Done'),
    ),
  );
  return ok == true;
}

class _WorkCard extends StatefulWidget {
  const _WorkCard({required this.title, required this.work, required this.closeLabel});
  final String title;
  final Future<String> Function(void Function(String status) report) work;
  final String closeLabel;

  @override
  State<_WorkCard> createState() => _WorkCardState();
}

class _WorkCardState extends State<_WorkCard> {
  late String _status = tr('处理中…', 'Working…');
  String? _error;
  String? _success;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  Future<void> _run() async {
    try {
      final message = await widget.work((status) {
        if (mounted) setState(() => _status = status);
      });
      if (mounted) {
        setState(() {
          _success = message;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return OverlayCard(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.m),
            if (_busy) ...[
              const LinearProgressIndicator(key: Key('workProgress')),
              const SizedBox(height: Space.s),
              Text(_status, key: const Key('workStatus'), style: AppText.body.style.copyWith(color: colors.text2)),
            ] else if (_error != null)
              Text(_error!, key: const Key('workError'), style: AppText.body.style.copyWith(color: colors.danger))
            else
              Text(_success ?? tr('完成', 'Done'), key: const Key('workSuccess'), style: AppText.body.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.m),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const Key('workClose'),
                onPressed: _busy ? null : () => Navigator.pop(context, _error == null),
                child: Text(widget.closeLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
