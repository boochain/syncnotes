import 'package:flutter/material.dart';

import '../calendar/dates.dart';
import '../calendar/model.dart';
import '../l10n/strings.dart';
import '../tasks/model.dart';
import '../tasks/quick_add.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../widgets/ui.dart';

/// Structured task creation card with free visual pickers (date, priority,
/// repeat) PLUS optional natural-language recognition ("明天 15:00 交周报 p1").
Future<QuickTask?> promptQuickTask(BuildContext context) {
  return showOverlayCard<QuickTask>(
    context: context,
    builder: (context) => const OverlayCard(width: 460, child: _QuickTaskCard()),
  );
}

class _QuickTaskCard extends StatefulWidget {
  const _QuickTaskCard();

  @override
  State<_QuickTaskCard> createState() => _QuickTaskCardState();
}

class _QuickTaskCardState extends State<_QuickTaskCard> {
  final _ctl = TextEditingController();
  DateTime? _manualDue;
  bool _dueTouched = false;
  TaskImportance? _manualImportance;
  RecurFreq? _manualRecur;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  QuickTask _resolved({bool openEditor = true}) {
    final parsed = parseQuickTask(_ctl.text);
    final int? dueAt;
    final bool allDay;
    if (_dueTouched) {
      dueAt = _manualDue?.millisecondsSinceEpoch;
      allDay = true;
    } else {
      dueAt = parsed.dueAt;
      allDay = parsed.allDay;
    }
    final importance = _manualImportance ?? parsed.importance;
    final RecurRule? recur;
    if (_manualRecur != null) {
      recur = _manualRecur == RecurFreq.none ? null : RecurRule(freq: _manualRecur!);
    } else {
      recur = parsed.recur;
    }
    return QuickTask(
      title: parsed.title,
      dueAt: dueAt,
      allDay: allDay,
      importance: importance,
      recur: recur,
      hints: parsed.hints,
      openEditor: openEditor,
    );
  }

  void _submit({bool openEditor = true}) {
    final q = _resolved(openEditor: openEditor);
    if (q.title.isEmpty) return;
    Navigator.of(context).pop(q);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final initial = _manualDue ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dueTouched = true;
      _manualDue = dateOnly(picked);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final resolved = _resolved();
    final today = dateOnly(DateTime.now());
    final tomorrow = addDays(today, 1);
    final nextWeek = addDays(today, 7);
    final activeDue = resolved.dueAt == null
        ? null
        : dateOnly(DateTime.fromMillisecondsSinceEpoch(resolved.dueAt!));

    Widget dueChip({
      required String label,
      required bool selected,
      required VoidCallback onTap,
      IconData? icon,
    }) {
      return ChoiceChip(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        showCheckmark: false,
        avatar: icon == null ? null : Icon(icon, size: 13, color: selected ? colors.onAccentContainer : colors.text3),
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      );
    }

    final isCustomDue =
        activeDue != null && !sameDay(activeDue, today) && !sameDay(activeDue, tomorrow) && !sameDay(activeDue, nextWeek);

    return Column(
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
            labelText: tr('任务标题', 'Title'),
            hintText: tr('输入标题，或直接选择下方日期与优先级', 'Enter a title, or pick date & priority below'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(openEditor: true),
        ),
        const SizedBox(key: Key('taskQuickHints'), height: Space.m),
        Text(tr('截止日期', 'Due date'), style: AppText.caption.style.copyWith(color: colors.text2)),
        const SizedBox(height: Space.xs + 2),
        Wrap(
          spacing: Space.xs + 2,
          runSpacing: Space.xs,
          children: [
            dueChip(
              label: tr('无', 'None'),
              selected: activeDue == null,
              onTap: () => setState(() {
                _dueTouched = true;
                _manualDue = null;
              }),
            ),
            dueChip(
              label: tr('今天', 'Today'),
              selected: activeDue != null && sameDay(activeDue, today),
              onTap: () => setState(() {
                _dueTouched = true;
                _manualDue = today;
              }),
            ),
            dueChip(
              label: tr('明天', 'Tomorrow'),
              selected: activeDue != null && sameDay(activeDue, tomorrow),
              onTap: () => setState(() {
                _dueTouched = true;
                _manualDue = tomorrow;
              }),
            ),
            dueChip(
              label: tr('下周', 'Next week'),
              selected: activeDue != null && sameDay(activeDue, nextWeek),
              onTap: () => setState(() {
                _dueTouched = true;
                _manualDue = nextWeek;
              }),
            ),
            dueChip(
              label: isCustomDue ? formatIsoDate(activeDue) : tr('自选日期', 'Pick date'),
              icon: AppIcons.calendar(),
              selected: isCustomDue,
              onTap: () => _pickDate(),
            ),
          ],
        ),
        const SizedBox(height: Space.m),
        Text(tr('优先级', 'Priority'), style: AppText.caption.style.copyWith(color: colors.text2)),
        const SizedBox(height: Space.xs + 2),
        Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: PillSegmented<TaskImportance>(
              dense: true,
              selected: resolved.importance,
              onChanged: (p) => setState(() => _manualImportance = p),
              segments: [
                for (final p in TaskImportance.values)
                  Segment(value: p, label: importanceLabel(p)),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.m),
        Text(tr('重复', 'Repeat'), style: AppText.caption.style.copyWith(color: colors.text2)),
        const SizedBox(height: Space.xs + 2),
        Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: PillSegmented<RecurFreq>(
              dense: true,
              selected: resolved.recur?.freq ?? RecurFreq.none,
              onChanged: (f) => setState(() => _manualRecur = f),
              segments: [
                Segment(value: RecurFreq.none, label: tr('不重复', 'Never')),
                Segment(value: RecurFreq.daily, label: tr('每天', 'Daily')),
                Segment(value: RecurFreq.weekly, label: tr('每周', 'Weekly')),
                Segment(value: RecurFreq.monthly, label: tr('每月', 'Monthly')),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.l),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('取消', 'Cancel')),
            ),
            const SizedBox(width: Space.xs),
            OutlinedButton(
              key: const Key('taskCreateDirect'),
              onPressed: resolved.title.isEmpty ? null : () => _submit(openEditor: false),
              child: Text(tr('直接添加', 'Quick add')),
            ),
            const SizedBox(width: Space.s),
            FilledButton(
              key: const Key('taskCreateSubmit'),
              onPressed: resolved.title.isEmpty ? null : () => _submit(openEditor: true),
              child: Text(tr('创建并编辑', 'Create')),
            ),
          ],
        ),
      ],
    );
  }
}
