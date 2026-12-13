import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../tasks/quick_add.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

/// One-line task entry that recognises 明天 / 下周五 / 下午3点 / p1–p4 / 每天…
Future<QuickTask?> promptQuickTask(BuildContext context) {
  return showOverlayCard<QuickTask>(
    context: context,
    builder: (context) => const OverlayCard(child: _QuickTaskCard()),
  );
}

class _QuickTaskCard extends StatefulWidget {
  const _QuickTaskCard();

  @override
  State<_QuickTaskCard> createState() => _QuickTaskCardState();
}

class _QuickTaskCardState extends State<_QuickTaskCard> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit() {
    final q = parseQuickTask(_ctl.text);
    if (q.title.isEmpty) return;
    Navigator.of(context).pop(q);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final preview = parseQuickTask(_ctl.text);
    return Padding(
      padding: const EdgeInsets.all(Space.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('新建任务', 'New Task'), style: AppText.title.style.copyWith(color: colors.text)),
          const SizedBox(height: Space.m),
          TextField(
            key: const Key('taskTitleField'),
            controller: _ctl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: tr('标题', 'Title'),
              hintText: tr('例如：明天下午3点 交周报 p1', 'e.g. Tomorrow 3pm weekly report p1'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: Space.s),
          Wrap(
            key: const Key('taskQuickHints'),
            spacing: Space.xs,
            runSpacing: Space.xs,
            children: [
              if (preview.hints.isEmpty)
                Text(
                  tr(
                    '可写：今天 / 明天 / 下周五 / 3月5日、下午3点、p1–p4（紧急到低）、每天 / 每周 / 每月',
                    'Supports natural dates/times, priority p1–p4 (urgent to low), and daily / weekly / monthly repeats',
                  ),
                  style: AppText.caption.style.copyWith(color: colors.text3),
                )
              else
                for (final hint in preview.hints) Chip(label: Text(hint), visualDensity: VisualDensity.compact),
            ],
          ),
          const SizedBox(height: Space.m),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('取消', 'Cancel'))),
              const SizedBox(width: Space.s),
              FilledButton(
                key: const Key('taskCreateSubmit'),
                onPressed: preview.title.isEmpty ? null : _submit,
                child: Text(tr('创建', 'Create')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
