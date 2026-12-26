import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../calendar/billing.dart';
import '../calendar/colors.dart';
import '../calendar/countdown.dart';
import '../calendar/dates.dart';
import '../calendar/model.dart';
import '../l10n/strings.dart';
import 'inbox_actions.dart';
import 'trash_page.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/countdown_widgets.dart';
import '../widgets/overlay_card.dart';
import '../widgets/ui.dart';

class CalendarEditor extends StatefulWidget {
  const CalendarEditor({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;

  @override
  State<CalendarEditor> createState() => CalendarEditorState();
}

class CalendarEditorState extends State<CalendarEditor> {
  late CalendarEntry _entry;
  late final TextEditingController _title;
  late final TextEditingController _notes;
  late final TextEditingController _category;
  late final TextEditingController _timezone;
  late final TextEditingController _amount;
  late final TextEditingController _currency;
  late final TextEditingController _url;
  final FocusNode _titleFocus = FocusNode();
  bool _titleAutoSelected = false;
  bool _timezoneExpanded = false;
  bool _dirty = false;
  bool _saving = false;
  Timer? _debounce;

  static const _defaultTitles = <String>{
    '新的日程',
    '新的倒计时',
    '新的倒数日',
    '新的订阅',
    '新的重要日期',
    'New event',
    'New countdown',
    'New subscription',
    'New important date',
  };

  @override
  void initState() {
    super.initState();
    _entry = _fromLatest();
    _title = TextEditingController(text: _entry.title);
    _notes = TextEditingController(text: _entry.notes ?? '');
    _category = TextEditingController(text: _entry.category ?? '');
    _timezone = TextEditingController(text: _entry.timezone);
    _amount = TextEditingController(text: _entry.billing?.amount?.toString() ?? '');
    _currency = TextEditingController(text: _entry.billing?.currency ?? 'CNY');
    _url = TextEditingController(text: _entry.billing?.url ?? '');
    _title.addListener(_onText);
    _notes.addListener(_onText);
    _category.addListener(_onText);
    _timezone.addListener(_onText);
    _amount.addListener(_onText);
    _currency.addListener(_onText);
    _url.addListener(_onText);
    _titleFocus.addListener(() {
      if (_titleFocus.hasFocus && !_titleAutoSelected && _defaultTitles.contains(_title.text.trim())) {
        _titleAutoSelected = true;
        _title.selection = TextSelection(baseOffset: 0, extentOffset: _title.text.length);
      }
    });
  }

  @override
  void didUpdateWidget(covariant CalendarEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _reload();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _titleFocus.dispose();
    _title.dispose();
    _notes.dispose();
    _category.dispose();
    _timezone.dispose();
    _amount.dispose();
    _currency.dispose();
    _url.dispose();
    super.dispose();
  }

  CalendarEntry _fromLatest() {
    final item = widget.sync.items[widget.item.id] ?? widget.item;
    return CalendarEntry.fromItem(item) ??
        CalendarEntry(id: item.id, title: item.title, role: CalendarRole.event, item: item);
  }

  void _reload() {
    _debounce?.cancel();
    _entry = _fromLatest();
    _title.text = _entry.title;
    _notes.text = _entry.notes ?? '';
    _category.text = _entry.category ?? '';
    _timezone.text = _entry.timezone;
    _amount.text = _entry.billing?.amount?.toString() ?? '';
    _currency.text = _entry.billing?.currency ?? 'CNY';
    _url.text = _entry.billing?.url ?? '';
    setState(() {});
  }

  void _onText() => _scheduleSave();

  void _scheduleSave({bool rebuild = false}) {
    final becameDirty = !_dirty;
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(flush());
    });
    if ((rebuild || becameDirty) && mounted) setState(() {});
  }

  CalendarEntry _draft() {
    final amount = double.tryParse(_amount.text.trim());
    final currency = _currency.text.trim().isEmpty ? null : _currency.text.trim().toUpperCase();
    final url = _url.text.trim().isEmpty ? null : _url.text.trim();
    var billing = _entry.billing;
    if (_entry.role == CalendarRole.subscription) {
      billing = (billing ?? const BillingInfo()).copyWith(
        amount: amount,
        currency: currency,
        url: url,
        clearAmount: amount == null,
        clearCurrency: currency == null,
        clearUrl: url == null,
      );
    }
    return _entry.copyWith(
      title: _title.text.trim(),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      category: _category.text.trim().isEmpty ? null : _category.text.trim(),
      timezone: _timezone.text.trim().isEmpty ? CalendarEntry.defaultTimezone : _timezone.text.trim(),
      billing: billing,
      clearNotes: _notes.text.trim().isEmpty,
      clearCategory: _category.text.trim().isEmpty,
      clearBilling: _entry.role != CalendarRole.subscription,
    );
  }

  Future<void> flush() async {
    _debounce?.cancel();
    final latest = widget.sync.items[_entry.id];
    if (latest == null) return;
    if (mounted && !_saving) setState(() => _saving = true);
    try {
      final draft = _draft();
      _entry = draft;
      await widget.sync.enqueueUpdate(draft.id, payload: {
        'title': draft.title,
        'text': draft.title,
        ...draft.toPayload(),
      });
      _dirty = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> close() async {
    await flush();
    if (mounted) widget.onClose();
  }

  Future<void> _delete() async {
    final ok = await showOverlayCard<bool>(
      context: context,
      builder: (context) => OverlayCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('删除此条目？', 'Delete this entry?'), style: AppText.title.style),
            const SizedBox(height: Space.s),
            Text(tr('将移入回收站，不会写入系统日历。', 'Moves to Trash. Never modifies OS calendar.'), style: AppText.body.style),
            const SizedBox(height: Space.l),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('取消', 'Cancel'))),
                const SizedBox(width: Space.s),
                FilledButton(
                  key: const Key('calendarDeleteConfirm'),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('删除', 'Delete')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await widget.sync.trashItem(_entry.id);
    if (mounted) showTrashUndoBar(context, widget.sync, [_entry.id]);
    if (mounted) widget.onClose();
  }

  Future<void> _pickDate({required bool end}) async {
    final current = end ? (_entry.endDate ?? _entry.startDate) : _entry.startDate;
    final initial = current ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    setState(() {
      if (end) {
        _entry = _entry.copyWith(endDate: dateOnly(date));
      } else {
        _entry = _entry.copyWith(startDate: dateOnly(date));
        if (_entry.endDate != null && _entry.endDate!.isBefore(dateOnly(date))) {
          _entry = _entry.copyWith(endDate: dateOnly(date));
        }
      }
    });
    unawaited(flush());
  }

  Future<void> _pickTime({required bool end}) async {
    final raw = end ? _entry.endTime : _entry.startTime;
    final hm = parseHm(raw) ?? (9, 0);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hm.$1, minute: hm.$2),
    );
    if (time == null || !mounted) return;
    final value = formatHm(time.hour, time.minute);
    setState(() {
      _entry = end ? _entry.copyWith(endTime: value) : _entry.copyWith(startTime: value);
    });
    unawaited(flush());
  }

  Future<void> _pickUntil() async {
    final initial = _entry.recur.until ?? _entry.startDate ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    setState(() => _entry = _entry.copyWith(recur: RecurRule(freq: _entry.recur.freq, interval: _entry.recur.interval, until: dateOnly(date), lunar: _entry.recur.lunar)));
    unawaited(flush());
  }

  Future<void> _addCustomReminder() async {
    final raw = await promptText(
      context: context,
      title: tr('自定义提前提醒', 'Custom reminder'),
      label: tr('提前天数', 'Days before'),
      fieldKey: const Key('calendarReminderDays'),
      submitKey: const Key('calendarReminderSubmit'),
    );
    if (raw == null || !mounted) return;
    final n = int.tryParse(raw.trim());
    if (n == null || n < 0 || n > 3650) return;
    final next = {..._entry.reminders, n}.toList()..sort();
    setState(() => _entry = _entry.copyWith(reminders: next));
    unawaited(flush());
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final color = calendarColor(_entry.color, _entry.role, colors);
    final today = DateTime.now();
    final nextCharge = _entry.role == CalendarRole.subscription ? subscriptionNextCharge(_entry, today) : null;
    final status = _entry.role == CalendarRole.subscription ? subscriptionStatus(_entry, today) : null;
    final count = _entry.countdownEnabled ? countDisplay(_entry, today) : null;
    final size = MediaQuery.sizeOf(context);
    final m = Metrics.of(context);
    final desktop = m == Metrics.desktop;
    final hPad = PageInsets.marginFor(size);
    final btnSide = desktop ? m.control : m.hitTarget;
    final iconSize = m.icon + (desktop ? 2 : 0);
    final topBtnStyle = IconButton.styleFrom(
      minimumSize: Size.square(m.hitTarget),
      fixedSize: Size.square(btnSide),
      padding: EdgeInsets.zero,
      foregroundColor: colors.text2,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => unawaited(close()),
      },
      child: Focus(
        autofocus: false,
        child: Material(
          color: colors.canvas,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.background,
                    border: Border(bottom: BorderSide(color: colors.separator)),
                  ),
                  child: SizedBox(
                    height: desktop ? 52 : m.appBar,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: desktop ? Space.m : Space.s),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          IconButton(
                            key: const Key('calendarEditorBack'),
                            tooltip: tr('返回', 'Back'),
                            onPressed: () => unawaited(close()),
                            icon: Icon(AppIcons.back, size: iconSize),
                            style: topBtnStyle,
                          ),
                          const SizedBox(width: Space.s),
                          Container(
                            width: 4,
                            height: 16,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(Radii.pill),
                            ),
                          ),
                          const SizedBox(width: Space.s),
                          Expanded(
                            child: OpticalText(
                              calendarRoleLabel(_entry.role),
                              style: AppText.title.buttonStyle.copyWith(color: colors.text),
                            ),
                          ),
                          OpticalText(
                            _saving || _dirty ? tr('保存中…', 'Saving…') : tr('已保存', 'Saved'),
                            softWrap: false,
                            overflow: TextOverflow.visible,
                            style: AppText.caption.buttonStyle.copyWith(color: colors.text3),
                          ),
                          const SizedBox(width: Space.xs),
                          IconButton(
                            key: const Key('calendarDelete'),
                            tooltip: tr('删除', 'Delete'),
                            onPressed: () => unawaited(_delete()),
                            icon: Icon(AppIcons.trash(), size: iconSize),
                            style: topBtnStyle,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(hPad, Space.l, hPad, Space.xxxl),
                        children: [
                          EditorCard(
                            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
                            children: [
                              TextField(
                                key: const Key('calendarTitleField'),
                                controller: _title,
                                focusNode: _titleFocus,
                                style: AppText.headline.style.copyWith(color: colors.text),
                                decoration: InputDecoration(
                                  hintText: tr('标题', 'Title'),
                                  hintStyle: AppText.headline.style.copyWith(color: colors.text3),
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 2),
                                ),
                              ),
                              if (count != null && !_entry.countdownEnabled) ...[
                                const SizedBox(height: Space.xs),
                                Text(
                                  count.age == null ? count.label : '${count.label} · ${ageLabel(count.age!)}',
                                  style: AppText.body.style.copyWith(color: color),
                                ),
                              ],
                              if (status != null) ...[
                                const SizedBox(height: Space.xs),
                                Text(
                                  [
                                    billingStatusLabel(status),
                                    if (nextCharge != null) '${tr('下次', 'Next')} ${formatIsoDate(nextCharge)}',
                                    if (_entry.billing?.amount != null)
                                      formatMoney(_entry.billing!.amount!, _entry.billing!.currency ?? '—'),
                                  ].join(' · '),
                                  style: AppText.caption.style.copyWith(color: colors.text2),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: Space.m),
                          EditorCard(
                            children: [
                              () {
                                final narrow = size.width < 560;
                                final rolePicker = PillSegmented<CalendarRole>(
                                  dense: true,
                                  selected: _entry.role,
                                  onChanged: (nextRole) {
                                    setState(() {
                                      _entry = _entry.copyWith(
                                        role: nextRole,
                                        pinned: nextRole == CalendarRole.important ? true : _entry.pinned,
                                        billing: nextRole == CalendarRole.subscription
                                            ? (_entry.billing ?? const BillingInfo(cycle: BillingCycle.monthly, currency: 'CNY'))
                                            : _entry.billing,
                                        clearBilling: nextRole != CalendarRole.subscription,
                                        count: (nextRole == CalendarRole.countdown || nextRole == CalendarRole.important)
                                            ? (_entry.count ?? const CountInfo(enabled: true)).copyWith(enabled: true)
                                            : _entry.count,
                                      );
                                    });
                                    unawaited(flush());
                                  },
                                  segments: [
                                    Segment(key: const Key('calendarEditRole-event'), value: CalendarRole.event, label: tr('日程', 'Event')),
                                    Segment(key: const Key('calendarEditRole-countdown'), value: CalendarRole.countdown, label: tr('倒计时', 'Countdown')),
                                    Segment(key: const Key('calendarEditRole-important'), value: CalendarRole.important, label: tr('重要日', 'Important')),
                                    Segment(key: const Key('calendarEditRole-subscription'), value: CalendarRole.subscription, label: tr('订阅', 'Sub')),
                                  ],
                                );
                                if (narrow) {
                                  return Padding(
                                    padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(tr('类型', 'Type'), style: AppText.body.style.copyWith(color: colors.text)),
                                        const SizedBox(height: Space.s),
                                        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: rolePicker),
                                      ],
                                    ),
                                  );
                                }
                                return EditorRow(label: tr('类型', 'Type'), trailing: rolePicker);
                              }(),
                              _toggle(
                                colors,
                                label: tr('全天', 'All day'),
                                value: _entry.allDay,
                                onChanged: (v) {
                                  setState(() {
                                    if (!v && _entry.startTime == null) {
                                      final now = DateTime.now();
                                      final isToday = _entry.startDate != null && sameDay(_entry.startDate!, now);
                                      final startH = isToday ? (now.hour + 1).clamp(0, 23) : 9;
                                      final endH = (startH + 1).clamp(0, 23);
                                      _entry = _entry.copyWith(
                                        allDay: false,
                                        startTime: formatHm(startH, 0),
                                        endTime: _entry.endTime ?? formatHm(endH, 0),
                                      );
                                    } else {
                                      _entry = _entry.copyWith(allDay: v);
                                    }
                                  });
                                  unawaited(flush());
                                },
                              ),
                              _dateRow(colors, tr('开始', 'Start'), _entry.startDate, () => _pickDate(end: false)),
                              _dateRow(
                                colors,
                                tr('结束', 'End'),
                                _entry.endDate,
                                () => _pickDate(end: true),
                                empty: _entry.role == CalendarRole.subscription
                                    ? tr('长期（无结束日）', 'Ongoing (no end date)')
                                    : tr('与开始同一天', 'Same as start'),
                                onClear: _entry.role == CalendarRole.subscription && _entry.endDate != null
                                    ? () {
                                        setState(() => _entry = _entry.copyWith(clearEnd: true));
                                        unawaited(flush());
                                      }
                                    : null,
                              ),
                              if (!_entry.allDay) ...[
                                _actionRow(colors, tr('开始时间', 'Start time'), _entry.startTime ?? tr('未设置', 'Not set'), () => _pickTime(end: false)),
                                _actionRow(colors, tr('结束时间', 'End time'), _entry.endTime ?? tr('未设置', 'Not set'), () => _pickTime(end: true)),
                              ],
                            ],
                          ),
                          const SizedBox(height: Space.m),
                          _countdownCard(colors),
                          const SizedBox(height: Space.m),
                          EditorCard(
                            children: [
                              EditorRow(
                                label: tr('颜色', 'Color'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final name in const ['blue', 'orange', 'red', 'purple', 'green', 'gray']) ...[
                                      if (name != 'blue') const SizedBox(width: Space.s),
                                      _colorDot(name, colors),
                                    ],
                                  ],
                                ),
                              ),
                              _toggle(
                                colors,
                                label: tr('图钉标记', 'Pin'),
                                value: _entry.pinned,
                                onChanged: (v) {
                                  setState(() => _entry = _entry.copyWith(pinned: v));
                                  unawaited(flush());
                                },
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      tr('本地提醒（应用通知，不写入系统日历）', 'Local reminders (in-app notifications only)'),
                                      style: AppText.caption.style.copyWith(color: colors.text2),
                                    ),
                                    const SizedBox(height: Space.s),
                                    Wrap(
                                      spacing: Space.s,
                                      runSpacing: Space.xs,
                                      children: [
                                        for (final days in const [0, 1, 3, 7, 30])
                                          FilterChip(
                                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            visualDensity: VisualDensity.compact,
                                            label: Text(days == 0 ? tr('当天', 'Same day') : tr('$days 天前', '${days}d before')),
                                            selected: _entry.reminders.contains(days),
                                            onSelected: (on) {
                                              final next = [..._entry.reminders];
                                              if (on) {
                                                if (!next.contains(days)) next.add(days);
                                              } else {
                                                next.remove(days);
                                              }
                                              next.sort();
                                              setState(() => _entry = _entry.copyWith(reminders: next));
                                              unawaited(flush());
                                            },
                                          ),
                                        ActionChip(
                                          key: const Key('calendarReminderCustom'),
                                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          visualDensity: VisualDensity.compact,
                                          label: Text(tr('自定义', 'Custom')),
                                          onPressed: _addCustomReminder,
                                        ),
                                        for (final d in _entry.reminders)
                                          if (![0, 1, 3, 7, 30].contains(d))
                                            InputChip(
                                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              visualDensity: VisualDensity.compact,
                                              label: Text(tr('$d 天前', '${d}d before')),
                                              onDeleted: () {
                                                final next = [..._entry.reminders]..remove(d);
                                                setState(() => _entry = _entry.copyWith(reminders: next));
                                                unawaited(flush());
                                              },
                                            ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (_entry.role == CalendarRole.event) ..._eventRecurRows(colors),
                            ],
                          ),
                          if (_entry.role == CalendarRole.subscription) ...[
                            const SizedBox(height: Space.m),
                            _billingCard(colors, status),
                          ],
                          const SizedBox(height: Space.m),
                          EditorCard(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(Space.l, Space.s + 2, Space.l, Space.s + 2),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text(tr('分类', 'Category'), style: AppText.body.style.copyWith(color: colors.text)),
                                    const SizedBox(width: Space.l),
                                    Expanded(
                                      child: TextField(
                                        controller: _category,
                                        textAlign: TextAlign.end,
                                        style: AppText.body.style.copyWith(color: colors.text2),
                                        decoration: InputDecoration(
                                          hintText: tr('工作、生活、纪念日…', 'Work, Personal…'),
                                          hintStyle: AppText.body.style.copyWith(color: colors.text3),
                                          filled: false,
                                          isDense: true,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(tr('备注', 'Notes'), style: AppText.caption.style.copyWith(color: colors.text3)),
                                    const SizedBox(height: Space.xs),
                                    TextField(
                                      controller: _notes,
                                      minLines: 3,
                                      maxLines: 8,
                                      style: AppText.body.style.copyWith(color: colors.text),
                                      decoration: InputDecoration(
                                        hintText: tr('添加备注…', 'Add notes…'),
                                        hintStyle: AppText.body.style.copyWith(color: colors.text3),
                                        filled: false,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _actionRow(
                                colors,
                                tr('时区', 'Timezone'),
                                _timezone.text.trim().isEmpty ? CalendarEntry.defaultTimezone : _timezone.text.trim(),
                                () => setState(() => _timezoneExpanded = !_timezoneExpanded),
                              ),
                              if (_timezoneExpanded)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.m),
                                  child: TextField(
                                    controller: _timezone,
                                    decoration: InputDecoration(
                                      hintText: tr('IANA 时区，例如 Asia/Shanghai', 'IANA timezone, e.g. Asia/Shanghai'),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: Space.m),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                            child: Text(
                              tr('提醒仅通过应用内通知发送，不写入系统日历。', 'Reminders use local in-app notifications only.'),
                              style: AppText.caption.style.copyWith(color: colors.text3),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _eventRecurRows(AppColors colors) {
    final narrow = MediaQuery.sizeOf(context).width < 560;
    final picker = PillSegmented<RecurFreq>(
      dense: true,
      selected: _entry.recur.freq,
      onChanged: (freq) {
        setState(() => _entry = _entry.copyWith(
              recur: RecurRule(
                freq: freq,
                interval: _entry.recur.interval,
                until: _entry.recur.until,
                lunar: freq == RecurFreq.yearly && _entry.recur.lunar,
              ),
            ));
        unawaited(flush());
      },
      segments: [
        for (final freq in RecurFreq.values)
          Segment(
            value: freq,
            label: switch (freq) {
              RecurFreq.none => tr('不重复', 'Never'),
              RecurFreq.daily => tr('每天', 'Daily'),
              RecurFreq.weekly => tr('每周', 'Weekly'),
              RecurFreq.monthly => tr('每月', 'Monthly'),
              RecurFreq.yearly => tr('每年', 'Yearly'),
            },
          ),
      ],
    );
    return [
      if (narrow)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('重复', 'Repeat'), style: AppText.body.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: picker),
            ],
          ),
        )
      else
        EditorRow(label: tr('重复', 'Repeat'), trailing: picker),
      if (_entry.recur.freq == RecurFreq.yearly)
        EditorRow(
          key: const Key('calendarLunarBirthday'),
          label: tr('按农历重复', 'Repeat by lunar calendar'),
          subtitle: tr('生日按农历月日计算，不是公历每年同一天', 'Calculates date by lunar month and day each year'),
          trailing: AlignedSwitch(
            value: _entry.recur.lunar,
            onChanged: (value) {
              setState(() => _entry = _entry.copyWith(
                    recur: RecurRule(
                      freq: _entry.recur.freq,
                      interval: _entry.recur.interval,
                      until: _entry.recur.until,
                      lunar: value,
                    ),
                  ));
              unawaited(flush());
            },
          ),
          onTap: () {
            final value = !_entry.recur.lunar;
            setState(() => _entry = _entry.copyWith(
                  recur: RecurRule(
                    freq: _entry.recur.freq,
                    interval: _entry.recur.interval,
                    until: _entry.recur.until,
                    lunar: value,
                  ),
                ));
            unawaited(flush());
          },
        ),
      if (_entry.recur.isRecurring)
        _actionRow(
          colors,
          tr('重复到', 'Repeat until'),
          _entry.recur.until == null ? tr('无限期', 'Forever') : formatIsoDate(_entry.recur.until!),
          _pickUntil,
        ),
    ];
  }

  Widget _billingCard(AppColors colors, BillingStatus? status) {
    final billing = _entry.billing ?? const BillingInfo();
    return EditorCard(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('订阅周期', 'Billing cycle'), style: AppText.caption.style.copyWith(color: colors.text2)),
              const SizedBox(height: Space.s),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.xs,
                children: [
                  for (final cycle in BillingCycle.values)
                    ChoiceChip(
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      label: Text(billingCycleLabel(cycle)),
                      selected: billing.cycle == cycle,
                      onSelected: (_) {
                        setState(() => _entry = _entry.copyWith(billing: billing.copyWith(cycle: cycle)));
                        unawaited(flush());
                      },
                    ),
                ],
              ),
              if (billing.cycle == BillingCycle.custom) ...[
                const SizedBox(height: Space.s),
                Wrap(
                  spacing: Space.s,
                  runSpacing: Space.xs,
                  children: [
                    for (final unit in IntervalUnit.values)
                      ChoiceChip(
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        showCheckmark: false,
                        label: Text(switch (unit) {
                          IntervalUnit.day => tr('按天', 'Days'),
                          IntervalUnit.week => tr('按周', 'Weeks'),
                          IntervalUnit.month => tr('按月', 'Months'),
                          IntervalUnit.year => tr('按年', 'Years'),
                        }),
                        selected: billing.intervalUnit == unit,
                        onSelected: (_) {
                          setState(() => _entry = _entry.copyWith(billing: billing.copyWith(intervalUnit: unit)));
                          unawaited(flush());
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tr('金额', 'Amount'), style: AppText.caption.style.copyWith(color: colors.text2)),
                    const SizedBox(height: Space.xs + 2),
                    TextField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: InputDecoration(hintText: tr('留空表示免费', 'Empty if free')),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tr('货币', 'Currency'), style: AppText.caption.style.copyWith(color: colors.text2)),
                    const SizedBox(height: Space.xs + 2),
                    TextField(
                      controller: _currency,
                      decoration: const InputDecoration(hintText: 'CNY / USD'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _toggle(
          colors,
          label: tr('自动续费', 'Auto-renew'),
          value: billing.autoRenew,
          onChanged: (v) {
            setState(() => _entry = _entry.copyWith(billing: billing.copyWith(autoRenew: v)));
            unawaited(flush());
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('状态', 'Status'), style: AppText.caption.style.copyWith(color: colors.text2)),
              const SizedBox(height: Space.s),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.xs,
                children: [
                  for (final s in BillingStatus.values)
                    ChoiceChip(
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      label: Text(billingStatusLabel(s)),
                      selected: billing.status == s,
                      onSelected: (_) {
                        setState(() => _entry = _entry.copyWith(billing: billing.copyWith(status: s)));
                        unawaited(flush());
                      },
                    ),
                ],
              ),
              if (status != null && status != billing.status)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text(
                    tr('当前显示为「${billingStatusLabel(status)}」', 'Currently shown as "${billingStatusLabel(status)}"'),
                    style: AppText.caption.style.copyWith(color: colors.text2),
                  ),
                ),
            ],
          ),
        ),
        _dateAction(
          colors,
          tr('试用结束', 'Trial ends'),
          billing.trialEnds,
          () async {
            final date = await showDatePicker(context: context, initialDate: billing.trialEnds ?? DateTime.now(), firstDate: DateTime(1900), lastDate: DateTime(2100));
            if (date == null || !mounted) return;
            setState(() => _entry = _entry.copyWith(billing: billing.copyWith(trialEnds: dateOnly(date))));
            unawaited(flush());
          },
        ),
        _dateAction(
          colors,
          tr('上次付款', 'Last paid'),
          billing.lastPaid,
          () async {
            final date = await showDatePicker(context: context, initialDate: billing.lastPaid ?? _entry.startDate ?? DateTime.now(), firstDate: DateTime(1900), lastDate: DateTime(2100));
            if (date == null || !mounted) return;
            setState(() => _entry = _entry.copyWith(billing: billing.copyWith(lastPaid: dateOnly(date))));
            unawaited(flush());
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('管理网址', 'Management URL'), style: AppText.caption.style.copyWith(color: colors.text2)),
              const SizedBox(height: Space.xs + 2),
              TextField(
                controller: _url,
                decoration: InputDecoration(hintText: tr('官网或取消订阅入口（https://…）', 'Website or cancel link (https://…)')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _countdownCard(AppColors colors) {
    final enabled = _entry.countdownEnabled;
    final count = _entry.count ??
        CountInfo(
          enabled: enabled,
          mode: _entry.role == CalendarRole.event ? CountMode.countdown : CountMode.both,
          repeatYearly: _entry.recur.freq == RecurFreq.yearly,
        );
    return EditorCard(
      children: [
        _toggle(
          colors,
          key: const Key('calendarCountdownToggle'),
          label: tr('开启倒计时', 'Enable countdown'),
          subtitle: tr('在日历主页和倒计时页面实时显示剩余时间', 'Show live countdown on Calendar Home and Countdowns'),
          value: enabled,
          onChanged: (v) {
            setState(() {
              _entry = _entry.copyWith(
                count: count.copyWith(
                  enabled: v,
                  repeatYearly: _entry.recur.freq == RecurFreq.yearly || count.repeatYearly,
                ),
              );
            });
            unawaited(flush());
          },
        ),
        if (enabled) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
            child: CountdownEditorPreview(entry: _entry),
          ),
          () {
            final narrow = MediaQuery.sizeOf(context).width < 560;
            final picker = PillSegmented<CountMode>(
              dense: true,
              selected: count.mode,
              onChanged: (mode) {
                setState(() => _entry = _entry.copyWith(count: count.copyWith(enabled: true, mode: mode)));
                unawaited(flush());
              },
              segments: [
                for (final mode in CountMode.values)
                  Segment(
                    value: mode,
                    label: switch (mode) {
                      CountMode.both => tr('倒数与累计', 'Both'),
                      CountMode.countdown => tr('倒计时', 'Countdown'),
                      CountMode.countup => tr('累计', 'Elapsed'),
                    },
                  ),
              ],
            );
            if (narrow) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('倒计时方式', 'Countdown mode'), style: AppText.body.style.copyWith(color: colors.text)),
                    const SizedBox(height: Space.s),
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: picker),
                  ],
                ),
              );
            }
            return EditorRow(label: tr('倒计时方式', 'Countdown mode'), trailing: picker);
          }(),
          if (_entry.role != CalendarRole.event)
            _toggle(
              colors,
              label: tr('每年重复', 'Repeat yearly'),
              value: count.repeatYearly || _entry.recur.freq == RecurFreq.yearly,
              onChanged: (v) {
                setState(() {
                  _entry = _entry.copyWith(
                    count: count.copyWith(enabled: true, repeatYearly: v),
                    recur: v ? const RecurRule(freq: RecurFreq.yearly) : const RecurRule(),
                  );
                });
                unawaited(flush());
              },
            ),
          _toggle(
            colors,
            label: tr('显示岁数', 'Show age / years'),
            value: count.showAge,
            onChanged: (v) {
              setState(() => _entry = _entry.copyWith(count: count.copyWith(enabled: true, showAge: v)));
              unawaited(flush());
            },
          ),
        ],
      ],
    );
  }

  Widget _colorDot(String name, AppColors colors) {
    final selected = (_entry.color ?? calendarRoleWire(_entry.role)) == name ||
        (_entry.color == null &&
            ((name == 'blue' && _entry.role == CalendarRole.event) ||
                (name == 'orange' && _entry.role == CalendarRole.subscription) ||
                (name == 'red' && _entry.role == CalendarRole.important) ||
                (name == 'purple' && _entry.role == CalendarRole.countdown)));
    return InkWell(
      onTap: () {
        setState(() => _entry = _entry.copyWith(color: name));
        unawaited(flush());
      },
      customBorder: const CircleBorder(),
      child: Container(
        width: 24,
        height: 24,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: selected ? colors.text : Colors.transparent, width: 1.5),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: calendarColor(name, _entry.role, colors),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }

  Widget _toggle(
    AppColors colors, {
    Key? key,
    required String label,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return EditorRow(
      key: key,
      label: label,
      subtitle: subtitle,
      trailing: AlignedSwitch(value: value, onChanged: onChanged),
      onTap: () => onChanged(!value),
    );
  }

  Widget _dateRow(AppColors colors, String label, DateTime? date, VoidCallback onTap, {String? empty, VoidCallback? onClear}) {
    final value = date == null ? (empty ?? tr('未设置', 'Not set')) : formatIsoDate(date);
    if (onClear == null) return _actionRow(colors, label, value, onTap);
    return EditorRow(
      label: label,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: AppText.body.style.copyWith(color: colors.text2)),
          const SizedBox(width: Space.xs),
          IconButton(
            key: const Key('calendarEndClear'),
            tooltip: tr('清除结束日', 'Clear end date'),
            icon: Icon(AppIcons.close, size: 15, color: colors.text3),
            style: IconButton.styleFrom(
              minimumSize: const Size.square(24),
              fixedSize: const Size.square(24),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: onClear,
          ),
        ],
      ),
      onTap: onTap,
    );
  }

  Widget _dateAction(AppColors colors, String label, DateTime? date, VoidCallback onTap) {
    return _actionRow(colors, label, date == null ? tr('未设置', 'Not set') : formatIsoDate(date), onTap);
  }

  Widget _actionRow(AppColors colors, String label, String value, VoidCallback onTap) {
    return EditorRow(
      label: label,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: AppText.body.style.copyWith(color: colors.text2)),
          const SizedBox(width: 2),
          AlignedChevron(size: 16, color: colors.text3),
        ],
      ),
      onTap: onTap,
    );
  }
}
