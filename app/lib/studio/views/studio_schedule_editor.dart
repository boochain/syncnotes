import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../calendar/dates.dart';
import '../../calendar/model.dart';
import '../../l10n/strings.dart';
import '../../sync/controller.dart';
import '../../sync/inbox.dart';
import '../../sync/models.dart';
import '../../widgets/countdown_widgets.dart';
import '../../widgets/ui.dart';
import '../studio_primitives.dart';
import '../studio_theme.dart';

/// Clean, monochrome-first Schedule / Countdown / Milestone / Subscription editor
/// modeled on Apple Calendar & Notion Calendar inspectors.
class StudioScheduleEditor extends StatefulWidget {
  const StudioScheduleEditor({
    super.key,
    required this.sync,
    required this.item,
    required this.onClose,
  });

  final SyncController sync;
  final Item item;
  final VoidCallback onClose;

  @override
  State<StudioScheduleEditor> createState() => StudioScheduleEditorState();
}

class StudioScheduleEditorState extends State<StudioScheduleEditor> {
  static const _stdCurrencies = ['CNY', 'USD', 'HKD', 'EUR', 'GBP', 'JPY', 'TWD'];

  late final CalendarEntry _orig = CalendarEntry.fromItem(widget.item) ??
      CalendarEntry(
        id: widget.item.id,
        title: widget.item.displayTitle,
        role: CalendarRole.event,
        startDate: dateOnly(DateTime.now()),
        allDay: true,
        timezone: CalendarEntry.defaultTimezone,
      );

  late final TextEditingController _title = TextEditingController(text: _orig.title);
  late final TextEditingController _notes = TextEditingController(text: _orig.notes);
  late final TextEditingController _amount = TextEditingController(
    text: _orig.billing?.amount == null ? '' : _orig.billing!.amount!.toString(),
  );

  late CalendarRole _role = _orig.role;
  late DateTime _start = _orig.startDate ?? dateOnly(DateTime.now());
  late DateTime? _end = _orig.endDate;
  late String? _startTime = _orig.startTime;
  late String? _endTime = _orig.endTime;
  late bool _allDay = _orig.allDay;
  late bool _pinned = _orig.pinned;
  late bool _countdownOn = _orig.countdownEnabled;
  late BillingCycle _cycle = _orig.billing?.cycle ?? BillingCycle.monthly;
  late String _currency = (_orig.billing?.currency ?? 'CNY').toUpperCase();

  Timer? _debounce;
  bool _dirty = false;
  bool _closing = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _title.dispose();
    _notes.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _mark() {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted && !_closing) unawaited(flush());
    });
  }

  static TimeOfDay _parseTod(String? hhmm, {int fallbackHour = 9}) {
    if (hhmm != null) {
      final parts = hhmm.split(':');
      if (parts.length == 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
          return TimeOfDay(hour: h, minute: m);
        }
      }
    }
    return TimeOfDay(hour: fallbackHour, minute: 0);
  }

  static String _formatTod(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  CalendarEntry _buildCurrentEntry() {
    final cleanTitle = _title.text.trim().isEmpty ? tr('未命名日程', 'Untitled') : _title.text.trim();
    final cleanNotes = _notes.text.trim();
    final parsedAmt = double.tryParse(_amount.text.trim());
    final effectiveEnd = _role == CalendarRole.subscription
        ? null
        : (_end != null && _end!.isBefore(_start) ? _start : _end);
    final baseCount = _orig.count ??
        CountInfo(
          enabled: _countdownOn,
          mode: CountMode.countdown,
          repeatYearly: _role == CalendarRole.important,
          showAge: _role == CalendarRole.important,
        );
    final nextCount = baseCount.copyWith(enabled: _countdownOn);
    final nextBilling = _role == CalendarRole.subscription
        ? (_orig.billing ?? const BillingInfo()).copyWith(
            cycle: _cycle,
            amount: parsedAmt,
            clearAmount: parsedAmt == null,
            currency: _currency,
          )
        : null;
    return _orig.copyWith(
      title: cleanTitle,
      role: _role,
      startDate: _start,
      endDate: effectiveEnd,
      clearEnd: effectiveEnd == null,
      allDay: _allDay,
      startTime: _allDay ? null : _startTime,
      clearStartTime: _allDay || _startTime == null,
      endTime: _allDay ? null : _endTime,
      clearEndTime: _allDay || _endTime == null,
      pinned: _pinned,
      notes: cleanNotes.isEmpty ? null : cleanNotes,
      clearNotes: cleanNotes.isEmpty,
      count: nextCount,
      billing: nextBilling,
      clearBilling: nextBilling == null,
    );
  }

  Future<void> flush() async {
    _debounce?.cancel();
    if (!_dirty) return;
    _dirty = false;
    final entry = _buildCurrentEntry();
    final payload = entry.toPayload();
    payload['title'] = entry.title;
    payload['text'] = entry.title;
    payload['notes'] = entry.notes;
    payload['end_date'] = entry.endDate == null ? null : formatIsoDate(entry.endDate!);
    if (entry.billing == null) payload['billing'] = null;
    await widget.sync.enqueueUpdate(widget.item.id, payload: payload);
  }

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    _debounce?.cancel();
    await flush();
    if (mounted) widget.onClose();
  }

  Future<void> _delete() async {
    if (_closing) return;
    final ok = await showStudioConfirm(
      context: context,
      destructive: true,
      title: context.t('移入回收站', 'Move to Trash'),
      message: context.t('确定要将这条日程移入回收站吗？', 'Move this schedule item to Trash?'),
      confirmLabel: context.t('移入回收站', 'Move to Trash'),
    );
    if (!ok || !mounted || _closing) return;
    _closing = true;
    _debounce?.cancel();
    _dirty = false;
    await widget.sync.trashItem(widget.item.id);
    if (mounted) widget.onClose();
  }

  Widget _settingRow({
    required StudioPalette p,
    required IconData icon,
    required String label,
    String? value,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      hoverColor: p.hover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 16, color: p.ink3),
            const SizedBox(width: 10),
            Expanded(
              child: OpticalText(
                label,
                style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.25),
              ),
            ),
            if (value != null)
              OpticalText(
                value,
                style: TextStyle(
                  fontSize: 13,
                  color: p.ink2,
                  fontFeatures: StudioTokens.tabular,
                  height: 1.25,
                ),
              ),
            if (trailing != null) ...[
              const SizedBox(width: 6),
              trailing,
            ] else if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(CupertinoIcons.chevron_right, size: 13, color: p.ink3),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final previewEntry = _buildCurrentEntry();
    final currencies = <String>[
      ..._stdCurrencies,
      if (!_stdCurrencies.contains(_currency)) _currency,
    ];

    return Material(
      key: const Key('studioScheduleEditor'),
      color: p.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StudioPaneHeader(
            leading: StudioIconButton(
              key: const Key('studioScheduleEditorBack'),
              icon: CupertinoIcons.back,
              tooltip: context.t('返回', 'Back'),
              onPressed: () => unawaited(close()),
            ),
            title: calendarRoleLabel(_role),
            trailing: [
              StudioIconButton(
                icon: _pinned ? CupertinoIcons.pin_fill : CupertinoIcons.pin,
                active: _pinned,
                tooltip: context.t('置顶', 'Pin'),
                onPressed: () => setState(() {
                  _pinned = !_pinned;
                  _mark();
                }),
              ),
              StudioIconButton(
                icon: CupertinoIcons.trash,
                danger: true,
                tooltip: context.t('移入回收站', 'Move to Trash'),
                onPressed: () => unawaited(_delete()),
              ),
              StudioButton(
                key: const Key('studioScheduleEditorDone'),
                height: 30,
                label: context.t('完成', 'Done'),
                onPressed: () => unawaited(close()),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 48),
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: StudioSegmented<CalendarRole>(
                            selected: _role,
                            onSelected: (r) => setState(() {
                              _role = r;
                              if (_role == CalendarRole.countdown) _countdownOn = true;
                              _mark();
                            }),
                            options: [
                              StudioOption(value: CalendarRole.event, label: context.t('日程', 'Event')),
                              StudioOption(value: CalendarRole.countdown, label: context.t('倒计时', 'Countdown')),
                              StudioOption(value: CalendarRole.important, label: context.t('重要日', 'Milestone')),
                              StudioOption(value: CalendarRole.subscription, label: context.t('订阅', 'Sub')),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          controller: _title,
                          onChanged: (_) {
                            _mark();
                            if (_countdownOn) setState(() {});
                          },
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                            letterSpacing: -0.3,
                            height: 1.3,
                          ),
                          decoration: InputDecoration(
                            hintText: context.t('输入标题…', 'Title…'),
                            hintStyle: TextStyle(color: p.ink3),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _notes,
                          onChanged: (_) => _mark(),
                          maxLines: null,
                          minLines: 2,
                          style: TextStyle(fontSize: 14, color: p.ink2, height: 1.55),
                          decoration: InputDecoration(
                            hintText: context.t('添加备注…', 'Add notes…'),
                            hintStyle: TextStyle(color: p.ink3),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        const SizedBox(height: 20),
                        OpticalText(
                          context.t('时间与倒计时', 'TIME & COUNTDOWN'),
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: p.listPane,
                            borderRadius: BorderRadius.circular(p.cardRadius),
                            border: Border.all(color: p.border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              _settingRow(
                                p: p,
                                icon: CupertinoIcons.calendar,
                                label: _role == CalendarRole.subscription
                                    ? context.t('起算日期', 'Start date')
                                    : context.t('开始日期', 'Start date'),
                                value: formatIsoDate(_start),
                                onTap: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _start,
                                    firstDate: DateTime(1970),
                                    lastDate: DateTime(2100),
                                  );
                                  if (picked != null && mounted) {
                                    final nextStart = dateOnly(picked);
                                    final delta = daysBetween(_start, nextStart);
                                    setState(() {
                                      _start = nextStart;
                                      if (_end != null) _end = addDays(_end!, delta);
                                      _mark();
                                    });
                                  }
                                },
                              ),
                              if (_role != CalendarRole.subscription) ...[
                                Divider(height: 1, color: p.divider),
                                _settingRow(
                                  p: p,
                                  icon: CupertinoIcons.calendar_badge_plus,
                                  label: context.t('结束日期', 'End date'),
                                  value: _end == null ? formatIsoDate(_start) : formatIsoDate(_end!),
                                  trailing: (_end != null && !sameDay(_end!, _start))
                                      ? StudioIconButton(
                                          icon: CupertinoIcons.xmark,
                                          size: 24,
                                          iconSize: 13,
                                          onPressed: () => setState(() {
                                            _end = _start;
                                            _mark();
                                          }),
                                        )
                                      : null,
                                  onTap: () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: (_end != null && !_end!.isBefore(_start)) ? _end! : _start,
                                      firstDate: _start,
                                      lastDate: DateTime(2100),
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        _end = dateOnly(picked);
                                        _mark();
                                      });
                                    }
                                  },
                                ),
                              ],
                              Divider(height: 1, color: p.divider),
                              _settingRow(
                                p: p,
                                icon: CupertinoIcons.sun_max,
                                label: context.t('全天', 'All day'),
                                trailing: Switch.adaptive(
                                  value: _allDay,
                                  onChanged: (v) => setState(() {
                                    _allDay = v;
                                    if (!v && _startTime == null) _startTime = '09:00';
                                    _mark();
                                  }),
                                ),
                              ),
                              if (!_allDay) ...[
                                Divider(height: 1, color: p.divider),
                                _settingRow(
                                  p: p,
                                  icon: CupertinoIcons.clock,
                                  label: context.t('开始时间', 'Start time'),
                                  value: _startTime ?? '09:00',
                                  onTap: () async {
                                    final picked = await showTimePicker(
                                      context: context,
                                      initialTime: _parseTod(_startTime, fallbackHour: 9),
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        _startTime = _formatTod(picked);
                                        _mark();
                                      });
                                    }
                                  },
                                ),
                                Divider(height: 1, color: p.divider),
                                _settingRow(
                                  p: p,
                                  icon: CupertinoIcons.clock_fill,
                                  label: context.t('结束时间', 'End time'),
                                  value: _endTime ?? context.t('未设置', 'None'),
                                  trailing: _endTime == null
                                      ? null
                                      : StudioIconButton(
                                          icon: CupertinoIcons.xmark,
                                          size: 24,
                                          iconSize: 13,
                                          onPressed: () => setState(() {
                                            _endTime = null;
                                            _mark();
                                          }),
                                        ),
                                  onTap: () async {
                                    final picked = await showTimePicker(
                                      context: context,
                                      initialTime: _parseTod(_endTime ?? _startTime, fallbackHour: 10),
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        _endTime = _formatTod(picked);
                                        _mark();
                                      });
                                    }
                                  },
                                ),
                              ],
                              Divider(height: 1, color: p.divider),
                              _settingRow(
                                p: p,
                                icon: CupertinoIcons.timer,
                                label: context.t('开启倒计时读秒', 'Live countdown'),
                                trailing: Switch.adaptive(
                                  value: _countdownOn,
                                  onChanged: (v) => setState(() {
                                    _countdownOn = v;
                                    _mark();
                                  }),
                                ),
                              ),
                              if (_countdownOn) ...[
                                Divider(height: 1, color: p.divider),
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: CountdownEditorPreview(entry: previewEntry),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_role == CalendarRole.subscription) ...[
                          const SizedBox(height: 22),
                          OpticalText(
                            context.t('订阅账单', 'SUBSCRIPTION BILLING'),
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.ink3, letterSpacing: 0.4),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: p.listPane,
                              borderRadius: BorderRadius.circular(p.cardRadius),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _amount,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => _mark(),
                                        decoration: InputDecoration(
                                          hintText: context.t('金额', 'Amount'),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    DropdownButton<String>(
                                      value: _currency,
                                      underline: const SizedBox.shrink(),
                                      items: [
                                        for (final code in currencies)
                                          DropdownMenuItem(
                                            value: code,
                                            child: Text(switch (code) {
                                              'CNY' => 'CNY ¥',
                                              'USD' => 'USD \$',
                                              'EUR' => 'EUR €',
                                              'GBP' => 'GBP £',
                                              'JPY' => 'JPY ¥',
                                              _ => code,
                                            }),
                                          ),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) {
                                          setState(() {
                                            _currency = v;
                                            _mark();
                                          });
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: StudioSegmented<BillingCycle>(
                                    selected: _cycle,
                                    onSelected: (c) => setState(() {
                                      _cycle = c;
                                      _mark();
                                    }),
                                    options: [
                                      for (final c in const [
                                        BillingCycle.monthly,
                                        BillingCycle.quarterly,
                                        BillingCycle.yearly,
                                        BillingCycle.weekly,
                                      ])
                                        StudioOption(value: c, label: billingCycleLabel(c)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
