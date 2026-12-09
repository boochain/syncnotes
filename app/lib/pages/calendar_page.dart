import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app.dart';
import '../calendar/billing.dart';
import '../calendar/colors.dart';
import '../calendar/countdown.dart';
import '../calendar/dates.dart';
import '../calendar/ics.dart';
import '../calendar/lunar.dart';
import '../calendar/model.dart';
import '../calendar/move.dart';
import '../calendar/natural.dart';
import '../calendar/widget_publish.dart';
import '../calendar/widget_snapshot.dart';
import '../calendar/occurrences.dart';
import '../calendar/reminders.dart';
import '../calendar/scheduler.dart';
import '../calendar/spans.dart';
import '../platform/save_file.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../widgets/page_motion.dart';
import '../widgets/stage.dart';
import '../widgets/ui.dart';
import 'calendar_bars.dart';
import 'calendar_editor.dart';
import 'task_editor.dart';

enum CalendarViewKind { month, week, year, agenda, subscriptions, countdowns }

const _lunarPref = 'calendar.show_lunar';

String calendarViewLabel(CalendarViewKind view) => switch (view) {
  CalendarViewKind.month => '月',
  CalendarViewKind.week => '周',
  CalendarViewKind.year => '年',
  CalendarViewKind.agenda => '议程',
  CalendarViewKind.subscriptions => '订阅',
  CalendarViewKind.countdowns => '倒数',
};

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => CalendarPageState();
}

class CalendarPageState extends State<CalendarPage> with WidgetsBindingObserver {
  DateTime _focus = dateOnly(DateTime.now());
  DateTime _selected = dateOnly(DateTime.now());
  CalendarViewKind _view = CalendarViewKind.month;
  bool _showLunar = true;
  String? _openCalendarId;
  Item? _openTask;
  Rect? _openOrigin;
  final _editor = GlobalKey<CalendarEditorState>();
  final _taskEditor = GlobalKey<TaskEditorState>();
  final _boardFocus = FocusNode(debugLabel: 'calendarBoard');
  SyncController? _listening;

  String? get openCalendarId => _openCalendarId;

  bool get _editing => _openCalendarId != null || _openTask != null;

  bool get _wide => PageInsets.isWide(MediaQuery.sizeOf(context));

  /// Desktop / wide web: denser rows, hover, shortcuts.
  bool get _desktop => _wide;

  double get _hit => _desktop ? Sizes.input : Sizes.bar;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sync = AppScope.maybeOf(context);
    if (sync != _listening) {
      _listening?.removeListener(_onSync);
      _listening = sync;
      _listening?.addListener(_onSync);
      unawaited(_loadLunar());
      unawaited(_reschedule());
    }
  }

  @override
  void dispose() {
    _listening?.removeListener(_onSync);
    WidgetsBinding.instance.removeObserver(this);
    _boardFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_reschedule());
  }

  void _onSync() => unawaited(_reschedule());

  Future<void> _loadLunar() async {
    try {
      final prefs = _listening?.prefs ?? await SharedPreferences.getInstance();
      final stored = prefs.getBool(_lunarPref);
      if (!mounted) return;
      setState(() => _showLunar = stored ?? true);
    } catch (_) {}
  }

  Future<void> _setLunar(bool value) async {
    setState(() => _showLunar = value);
    try {
      final prefs = _listening?.prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_lunarPref, value);
    } catch (_) {}
  }

  Future<void> _reschedule() async {
    final sync = _listening;
    if (sync == null) return;
    await calendarReminders.reschedule(sync.items.values);
    final open = calendarReminders.takePendingOpen();
    if (open != null && mounted) openItemId(open);
    if (mounted) setState(() {});
  }

  /// Returns true if this press closed an editor.
  bool handleBack() {
    if (_openTask != null) {
      final ed = _taskEditor.currentState;
      if (ed != null) {
        unawaited(ed.close());
      } else {
        setState(() => _openTask = null);
      }
      return true;
    }
    if (_openCalendarId != null) {
      final ed = _editor.currentState;
      if (ed != null) {
        unawaited(ed.close());
      } else {
        setState(() => _openCalendarId = null);
      }
      return true;
    }
    return false;
  }

  void openItemId(String id, {BuildContext? from}) {
    final item = _listening?.items[id];
    if (item == null) return;
    openItem(item, from: from);
  }

  void openItem(Item item, {BuildContext? from}) {
    setState(() {
      _openOrigin = globalRectOf(from);
      if (TaskRecord.isTaskItem(item)) {
        _openTask = item;
        _openCalendarId = null;
      } else if (isCalendarType(item.type)) {
        _openCalendarId = item.id;
        _openTask = null;
      }
    });
  }

  void _closeEditors() {
    setState(() {
      _openCalendarId = null;
      _openTask = null;
    });
    unawaited(_reschedule());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _boardFocus.requestFocus();
    });
  }

  Future<void> _create({DateTime? day, CalendarRole? role, BuildContext? anchor}) async {
    final sync = _listening;
    if (sync == null) return;
    final chosen =
        role ??
        await showAnchoredOverlayCard<CalendarRole>(
          context: anchor ?? context,
          builder: (context) {
            final colors = AppColors.ofContext(context);
            return OverlayCard(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('新建', style: AppText.title.style.copyWith(color: colors.text)),
                  const SizedBox(height: Space.s),
                  Text('选择类型。任务请到任务页创建，不会出现在日历的新建里。', style: AppText.body.style.copyWith(color: colors.text2)),
                  const SizedBox(height: Space.m),
                  for (final r in CalendarRole.values)
                    _MenuRow(
                      key: Key('calendarRole-${calendarRoleWire(r)}'),
                      leading: Icon(Icons.circle, color: roleColor(r, colors), size: 12),
                      title: calendarRoleLabel(r),
                      onTap: () => Navigator.pop(context, r),
                    ),
                  _MenuRow(
                    key: const Key('calendarNatural'),
                    title: '用一句话新建',
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(_createFromSentence(day: day));
                    },
                  ),
                  _MenuRow(
                    key: const Key('calendarImportIcs'),
                    title: '导入 ICS',
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(_importIcs());
                    },
                  ),
                  _MenuRow(
                    key: const Key('calendarExportIcs'),
                    title: '导出 ICS',
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(_exportIcs());
                    },
                  ),
                ],
              ),
            );
          },
        );
    if (chosen == null || !mounted) return;
    final start = dateOnly(day ?? _selected);
    final title = switch (chosen) {
      CalendarRole.event => '新的日程',
      CalendarRole.subscription => '新的订阅',
      CalendarRole.important => '新的重要日期',
      CalendarRole.countdown => '新的倒数日',
    };
    final payload = <String, dynamic>{
      'start_date': formatIsoDate(start),
      // A subscription has no end until the user picks one; the month grid
      // draws it as an open-ended bar.
      if (chosen != CalendarRole.subscription) 'end_date': formatIsoDate(start),
      'all_day': true,
      'timezone': CalendarEntry.defaultTimezone,
      'reminders': const [0, 1, 7],
      if (chosen == CalendarRole.important) ...{
        'pinned': true,
        'recur': const RecurRule(freq: RecurFreq.yearly).toJson(),
        'count': const CountInfo(repeatYearly: true, showAge: true).toJson(),
      },
      if (chosen == CalendarRole.countdown) 'count': const CountInfo().toJson(),
      if (chosen == CalendarRole.subscription)
        'billing': const BillingInfo(cycle: BillingCycle.monthly, currency: 'CNY').toJson(),
    };
    final item = await sync.createCalendar(title: title, role: chosen, payload: payload);
    if (!mounted) return;
    setState(() {
      _selected = start;
      _focus = start;
      _openOrigin = globalRectOf(anchor);
      _openCalendarId = item.id;
    });
    unawaited(_reschedule());
    unawaited(_publishWidget());
  }

  Future<void> _createFromSentence({DateTime? day}) async {
    final sync = _listening;
    if (sync == null) return;
    final text = TextEditingController();
    final sentence = await showOverlayCard<String>(
      context: context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('用一句话新建', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              TextField(
                key: const Key('calendarSentence'),
                controller: text,
                autofocus: true,
                decoration: const InputDecoration(hintText: '下周五网飞续费'),
                onSubmitted: (value) => Navigator.pop(context, value.trim()),
              ),
              const SizedBox(height: Space.m),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const Key('calendarSentenceSubmit'),
                  onPressed: () => Navigator.pop(context, text.text.trim()),
                  child: const Text('创建'),
                ),
              ),
            ],
          ),
        );
      },
    );
    text.dispose();
    if (sentence == null || sentence.isEmpty || !mounted) return;
    final parsed = parseNaturalEvent(sentence, today: day ?? DateTime.now());
    if (parsed == null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('没有认出日期。可以写「明天下午3点开会」或「下周五网飞续费」。')));
      return;
    }
    final payload = <String, dynamic>{
      'start_date': formatIsoDate(parsed.date),
      'end_date': formatIsoDate(parsed.date),
      'all_day': parsed.time == null,
      if (parsed.time != null) 'start_time': parsed.time,
      'timezone': CalendarEntry.defaultTimezone,
      'reminders': const [0, 1, 7],
      if (parsed.recur.isRecurring) 'recur': parsed.recur.toJson(),
      if (parsed.role == CalendarRole.subscription)
        'billing': BillingInfo(
          cycle: parsed.recur.freq == RecurFreq.monthly ? BillingCycle.monthly : BillingCycle.monthly,
          amount: parsed.amount,
          currency: parsed.currency ?? 'CNY',
        ).toJson(),
    };
    await sync.createCalendar(title: parsed.title, role: parsed.role, payload: payload);
    if (!mounted) return;
    setState(() {
      _selected = parsed.date;
      _focus = parsed.date;
    });
  }

  Future<void> _importIcs() async {
    final sync = _listening;
    if (sync == null) return;
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'iCalendar', extensions: ['ics'], mimeTypes: ['text/calendar']),
      ],
    );
    if (file == null) return;
    List<IcsDraft> drafts;
    try {
      drafts = importIcs(utf8.decode(await file.readAsBytes(), allowMalformed: true));
    } catch (e) {
      _toast('无法读取这个 ICS 文件：$e');
      return;
    }
    if (drafts.isEmpty) {
      _toast('文件里没有可导入的日程');
      return;
    }
    // Re-importing our own export must not duplicate entries: an event whose
    // UID is an existing entry id, or that was imported before, is skipped.
    final known = <String>{
      for (final item in sync.items.values)
        if (item.lifecycle != Lifecycle.purged && isCalendarType(item.type)) ...{
          item.id,
          if (item.payload['ics_uid'] is String) item.payload['ics_uid'] as String,
        },
    };
    var added = 0;
    for (final draft in drafts) {
      if (draft.uid.isNotEmpty && known.contains(draft.uid)) continue;
      if (draft.uid.isNotEmpty) known.add(draft.uid);
      await sync.createCalendar(
        title: draft.title,
        role: CalendarRole.event,
        payload: {
          'start_date': formatIsoDate(draft.start),
          if (draft.end != null) 'end_date': formatIsoDate(draft.end!),
          'all_day': draft.allDay,
          if (draft.startTime.isNotEmpty) 'start_time': draft.startTime,
          if (draft.endTime.isNotEmpty) 'end_time': draft.endTime,
          if (draft.notes.isNotEmpty) 'notes': draft.notes,
          if (draft.uid.isNotEmpty) 'ics_uid': draft.uid,
          'timezone': CalendarEntry.defaultTimezone,
          if (draft.recur.isRecurring || draft.recur.lunar) 'recur': draft.recur.toJson(),
        },
      );
      added++;
    }
    final skipped = drafts.length - added;
    _toast(skipped == 0 ? '已导入 $added 条日程' : '已导入 $added 条日程，跳过 $skipped 条已有的');
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _exportIcs() async {
    final sync = _listening;
    if (sync == null) return;
    final entries = [
      for (final item in sync.items.values)
        if (item.lifecycle == Lifecycle.active && isCalendarType(item.type))
          if (CalendarEntry.fromItem(item) != null) CalendarEntry.fromItem(item)!,
    ];
    if (entries.isEmpty) {
      _toast('还没有可以导出的日程');
      return;
    }
    try {
      final where = await saveBytesAs(
        suggestedName: 'syncnotes.ics',
        bytes: utf8.encode(exportIcs(entries)),
        mimeType: 'text/calendar',
        typeGroup: const XTypeGroup(label: 'iCalendar', extensions: ['ics'], mimeTypes: ['text/calendar']),
      );
      if (where != null) _toast('已导出 ${entries.length} 条日程：$where');
    } catch (e) {
      _toast('导出失败：$e');
    }
  }

  Future<void> _publishWidget() async {
    final sync = _listening;
    if (sync == null) return;
    final snapshot = buildWidgetSnapshot(items: sync.items.values);
    await publishWidgetSnapshot(snapshot.text);
  }

  void _goToday() {
    final day = dateOnly(DateTime.now());
    setState(() {
      _selected = day;
      _focus = day;
      if (_view == CalendarViewKind.year) _view = CalendarViewKind.month;
    });
  }

  void _moveSelected(int days) {
    final next = dateOnly(addDays(_selected, days));
    setState(() {
      _selected = next;
      if (_view == CalendarViewKind.month && next.month != _focus.month) _focus = next;
      if (_view == CalendarViewKind.week) _focus = next;
      if (_view == CalendarViewKind.year && next.year != _focus.year) _focus = next;
    });
  }

  void _shiftPrev() {
    setState(() {
      _focus = switch (_view) {
        CalendarViewKind.year => DateTime(_focus.year - 1, _focus.month, 1),
        CalendarViewKind.week => addDays(_focus, -7),
        CalendarViewKind.agenda => addDays(_focus, -30),
        _ => addCalendarMonths(_focus, -1),
      };
      if (_view == CalendarViewKind.week) _selected = startOfWeek(_focus);
    });
  }

  void _shiftNext() {
    setState(() {
      _focus = switch (_view) {
        CalendarViewKind.year => DateTime(_focus.year + 1, _focus.month, 1),
        CalendarViewKind.week => addDays(_focus, 7),
        CalendarViewKind.agenda => addDays(_focus, 30),
        _ => addCalendarMonths(_focus, 1),
      };
      if (_view == CalendarViewKind.week) _selected = startOfWeek(_focus);
    });
  }

  String get _title => switch (_view) {
    CalendarViewKind.month || CalendarViewKind.week => monthTitle(_focus),
    CalendarViewKind.year => yearTitle(_focus),
    CalendarViewKind.agenda => '议程',
    CalendarViewKind.subscriptions => '订阅',
    CalendarViewKind.countdowns => '倒数',
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final openCal = _openCalendarId == null ? null : sync?.items[_openCalendarId!];
    final foreground = _openTask != null && sync != null
        ? TaskEditor(key: _taskEditor, sync: sync, item: _openTask!, onClose: _closeEditors)
        : openCal != null && sync != null
        ? CalendarEditor(key: _editor, sync: sync, item: openCal, onClose: _closeEditors)
        : null;
    return PageFrame(
      pageKey: const Key('pageCalendar'),
      child: OpenFromOrigin(
        open: foreground != null,
        origin: _openOrigin,
        background: _shortcuts(_board(context, colors, sync)),
        foreground: foreground,
      ),
    );
  }

  Widget _shortcuts(Widget child) {
    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): () {
        handleBack();
      },
      if (!kIsWeb) ...{
        const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
          handleBack();
        },
      },
      if (!_editing) ...{
        const SingleActivator(LogicalKeyboardKey.keyT): _goToday,
        const SingleActivator(LogicalKeyboardKey.keyN): () => unawaited(_create()),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _view == CalendarViewKind.month || _view == CalendarViewKind.week ? _moveSelected(-1) : _shiftPrev(),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _view == CalendarViewKind.month || _view == CalendarViewKind.week ? _moveSelected(1) : _shiftNext(),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveSelected(-7),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _moveSelected(7),
        const SingleActivator(LogicalKeyboardKey.digit1): () => setState(() => _view = CalendarViewKind.month),
        const SingleActivator(LogicalKeyboardKey.digit2): () => setState(() => _view = CalendarViewKind.week),
        const SingleActivator(LogicalKeyboardKey.digit3): () => setState(() => _view = CalendarViewKind.year),
        const SingleActivator(LogicalKeyboardKey.digit4): () => setState(() => _view = CalendarViewKind.agenda),
        const SingleActivator(LogicalKeyboardKey.digit5): () => setState(() => _view = CalendarViewKind.subscriptions),
        const SingleActivator(LogicalKeyboardKey.digit6): () => setState(() => _view = CalendarViewKind.countdowns),
        const SingleActivator(LogicalKeyboardKey.keyL): () => unawaited(_setLunar(!_showLunar)),
      },
    };
    return Focus(
      focusNode: _boardFocus,
      autofocus: !_editing,
      child: CallbackShortcuts(bindings: {for (final e in bindings.entries) e.key: e.value}, child: child),
    );
  }

  Widget _board(BuildContext context, AppColors colors, SyncController? sync) {
    final items = sync?.items.values ?? const <Item>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(colors, sync),
        Expanded(
          child: Padding(
            // One gutter for toolbar, grid and day panel (PageInsets).
            padding: EdgeInsets.fromLTRB(
              _desktop ? PageInsets.desktop : PageInsets.mobile,
              0,
              _desktop ? PageInsets.desktop : PageInsets.mobile,
              _desktop ? PageInsets.desktop : PageInsets.mobile,
            ),
            child: SharedAxisSwitcher(
              child: KeyedSubtree(key: ValueKey(_view), child: _body(context, colors, items)),
            ),
          ),
        ),
      ],
    );
  }

  static const _permissionNote = '不申请日历权限 · 提醒使用应用内本地通知，不写入系统日历';

  /// Context line under the title: today's date, weekday and lunar day.
  String get _todayLine {
    final now = DateTime.now();
    const week = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final lunar = lunarCellLabel(now);
    return '今天 ${now.month}月${now.day}日 ${week[now.weekday - 1]}${lunar == null ? '' : ' · 农历$lunar'}';
  }

  Widget _toolbar(AppColors colors, SyncController? sync) {
    final wide = _desktop;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _title,
          key: const Key('calendarTitle'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (wide ? AppText.display : AppText.headline).style.copyWith(color: colors.text),
        ),
        if (wide)
          Text(
            _todayLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.style.copyWith(color: colors.text2),
          ),
      ],
    );
    final nav = Container(
      height: Sizes.input,
      // Grouped control on the base layer: neutral wash, no outline.
      decoration: BoxDecoration(color: baseWash(colors), borderRadius: BorderRadius.circular(Radii.small)),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _navArrow(colors, Icons.chevron_left_rounded, '上一段', _shiftPrev),
          InkWell(
            key: const Key('calendarToday'),
            onTap: _goToday,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.m),
              child: Center(
                child: Text('今天', style: AppText.bodyStrong.style.copyWith(color: colors.text)),
              ),
            ),
          ),
          _navArrow(colors, Icons.chevron_right_rounded, '下一段', _shiftNext),
        ],
      ),
    );
    final lunar = Tooltip(
      message: _showLunar ? '隐藏农历（L）' : '显示农历（L）',
      child: InkWell(
        key: const Key('calendarLunarToggle'),
        onTap: () => unawaited(_setLunar(!_showLunar)),
        borderRadius: BorderRadius.circular(Radii.small),
        child: Container(
          height: Sizes.input,
          padding: const EdgeInsets.symmetric(horizontal: Space.m - 2),
          decoration: BoxDecoration(
            color: _showLunar ? colors.accentContainer : baseWash(colors),
            borderRadius: BorderRadius.circular(Radii.small),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _showLunar ? Icons.check_rounded : Icons.brightness_3_outlined,
                size: 16,
                color: _showLunar ? colors.onAccentContainer : colors.text2,
              ),
              const SizedBox(width: Space.xs + 2),
              Text(
                '农历',
                style: AppText.bodyStrong.style.copyWith(color: _showLunar ? colors.onAccentContainer : colors.text),
              ),
            ],
          ),
        ),
      ),
    );
    final info = Tooltip(
      message: _permissionNote,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
        child: Icon(Icons.info_outline_rounded, size: 18, color: colors.text3),
      ),
    );
    final create = sync == null
        ? null
        : wide
        ? FilledButton.icon(
            key: const Key('calendarCreate'),
            onPressed: () => unawaited(_create()),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('新建'),
          )
        : Tooltip(
            message: '新建',
            child: Material(
              color: colors.accentFill,
              borderRadius: BorderRadius.circular(Radii.small),
              child: InkWell(
                key: const Key('calendarCreate'),
                onTap: () => unawaited(_create()),
                borderRadius: BorderRadius.circular(Radii.small),
                child: SizedBox(width: 40, height: 40, child: Icon(Icons.add_rounded, color: colors.onAccent)),
              ),
            ),
          );
    // Centered header (0.8.5 style): title + date line centered on the content
    // column, the primary action at the right edge, then one centered group
    // with the view switcher and the date navigation. Secondary toggles are
    // compact icons on the left edge.
    if (!wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(PageInsets.mobile, Space.xs, PageInsets.mobile, Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 48),
                  child: Center(child: title),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _iconButton(
                    key: const Key('calendarViewMenu'),
                    icon: Icons.view_module_outlined,
                    tooltip: '视图',
                    onPressed: () => unawaited(_pickView()),
                  ),
                ),
                if (create != null) Align(alignment: Alignment.centerRight, child: create),
              ],
            ),
            const SizedBox(height: Space.s),
            Center(child: nav),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(PageInsets.desktop, Space.xl, PageInsets.desktop, Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 160),
                child: Center(child: title),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    info,
                    const SizedBox(width: Space.xs),
                    lunar,
                  ],
                ),
              ),
              if (create != null) Align(alignment: Alignment.centerRight, child: create),
            ],
          ),
          const SizedBox(height: Space.m),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _viewPills(colors),
                  const SizedBox(width: Space.m),
                  nav,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navArrow(AppColors colors, IconData icon, String tooltip, VoidCallback onTap) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: Sizes.input,
          child: Icon(icon, size: 20, color: colors.text2),
        ),
      ),
    );
  }

  Widget _iconButton({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool filled = false,
  }) {
    if (filled) {
      return IconButton.filled(
        key: key,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
        style: IconButton.styleFrom(minimumSize: Size(_hit, _hit)),
      );
    }
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(minimumSize: Size(_hit, _hit)),
    );
  }

  Widget _viewPills(AppColors colors) {
    return PillSegmented<CalendarViewKind>(
      selected: _view,
      onChanged: (v) => setState(() => _view = v),
      segments: [
        for (final v in CalendarViewKind.values)
          Segment(value: v, label: calendarViewLabel(v), key: Key('calendarView-${v.name}')),
      ],
    );
  }

  Future<void> _pickView() async {
    final chosen = await showAnchoredOverlayCard<CalendarViewKind>(
      context: context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('视图', style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              for (final v in CalendarViewKind.values)
                _MenuRow(
                  key: Key('calendarView-${v.name}'),
                  title: calendarViewLabel(v),
                  selected: _view == v,
                  onTap: () => Navigator.pop(context, v),
                ),
              const SizedBox(height: Space.s),
              const Divider(),
              SwitchListTile.adaptive(
                key: const Key('calendarLunarToggle'),
                contentPadding: EdgeInsets.zero,
                title: Text('显示农历', style: AppText.body.style.copyWith(color: colors.text)),
                value: _showLunar,
                onChanged: (v) {
                  unawaited(_setLunar(v));
                  Navigator.pop(context, _view);
                },
              ),
              Text('不申请日历权限。提醒使用应用内本地通知。', style: AppText.caption.style.copyWith(color: colors.text3)),
            ],
          ),
        );
      },
    );
    if (chosen == null || !mounted) return;
    setState(() => _view = chosen);
  }

  /// "即将到来" in the day panel: the next subscriptions, countdowns and
  /// important days, as quiet rows instead of a strip of bordered chips.
  Widget _upcomingSection(AppColors colors, List<CalendarOccurrence> strip) {
    return Column(
      key: const Key('calendarUpcoming'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelHeading(colors, '即将到来'),
        for (final o in strip.take(5))
          _EventRow(
            height: 40,
            compact: true,
            leading: _ColorStripe(color: _occurrenceColor(o, colors)),
            title: o.title,
            subtitle: o.subtitle ?? formatIsoDate(o.date),
            trailing: Text(_shortDate(o.date), style: AppText.caption.style.copyWith(color: colors.text3)),
            onTap: () => openItemId(o.itemId, from: context),
          ),
      ],
    );
  }

  Widget _reminderSection(AppColors colors, List<LocalReminder> reminders) {
    return Column(
      key: const Key('calendarReminders'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelHeading(colors, '即将提醒'),
        for (final r in reminders.take(4))
          _EventRow(
            height: 36,
            compact: true,
            leading: Icon(Icons.notifications_none_rounded, color: colors.text3, size: 16),
            title: r.title,
            trailing: Text(_hmLabel(r.fireAt), style: AppText.caption.style.copyWith(color: colors.text3)),
            onTap: () => openItemId(r.itemId, from: context),
          ),
      ],
    );
  }

  Widget _panelHeading(AppColors colors, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.l, Space.xs, Space.xs),
      child: Text(label, style: AppText.label.style.copyWith(color: colors.text3)),
    );
  }

  String _shortDate(DateTime d) {
    final days = daysBetween(dateOnly(DateTime.now()), dateOnly(d));
    if (days == 0) return '今天';
    if (days == 1) return '明天';
    if (days > 1 && days < 7) return '$days 天后';
    return '${d.month}/${d.day}';
  }

  Widget _body(BuildContext context, AppColors colors, Iterable<Item> items) {
    return switch (_view) {
      CalendarViewKind.month => _month(colors, items),
      CalendarViewKind.week => _week(colors, items),
      CalendarViewKind.year => _year(colors, items),
      CalendarViewKind.agenda => _agenda(colors, items, start: _focus, days: 42),
      CalendarViewKind.subscriptions => _subscriptions(colors, items),
      CalendarViewKind.countdowns => _countdowns(colors, items),
    };
  }

  Widget _month(AppColors colors, Iterable<Item> items) {
    final grid = monthGrid(_focus);
    final now = DateTime.now();
    final occ = occurrencesInRange(items: items, start: grid.first, end: grid.last, today: now);
    final spans = barSpansInRange(items: items, from: grid.first, to: grid.last, today: now);
    final placed = packLanes(spans, gridStart: grid.first, dayCount: grid.length);
    final segments = splitRows(placed, gridStart: grid.first);
    // Subscriptions and multi-day events are drawn as bars; the day cells keep
    // dots only for everything else.
    final barItemIds = {for (final sp in spans) sp.itemId};
    final byDay = <String, List<CalendarOccurrence>>{};
    final dotsByDay = <String, List<CalendarOccurrence>>{};
    for (final o in occ) {
      final key = formatIsoDate(o.date);
      byDay.putIfAbsent(key, () => []).add(o);
      if (!barItemIds.contains(o.itemId)) dotsByDay.putIfAbsent(key, () => []).add(o);
    }
    final selectedItems = _withActiveSubscriptions(
      byDay[formatIsoDate(_selected)] ?? const <CalendarOccurrence>[],
      spans,
      _selected,
    );
    final gridView = Column(
      children: [
        _weekHeader(colors),
        Expanded(
          child: KeyedSubtree(
            key: const Key('calendarMonthGrid'),
            child: LayoutBuilder(
              builder: (context, c) {
                final cellW = c.maxWidth / 7;
                final cellH = c.maxHeight / 6;
                final m = _MonthMetrics.of(
                  cellH: cellH,
                  lunarOn: _showLunar,
                  hasBars: placed.isNotEmpty,
                  desktop: _desktop,
                  cellW: cellW,
                );
                final hidden = hiddenPerDay(placed, visibleLanes: m.lanes, dayCount: grid.length);
                final used = usedLanesPerDay(placed, visibleLanes: m.lanes, dayCount: grid.length);
                return Column(
                  children: [
                    for (var r = 0; r < 6; r++)
                      SizedBox(
                        height: cellH,
                        child: Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            Row(
                              children: [
                                for (var col = 0; col < 7; col++)
                                  Container(
                                    width: cellW,
                                    height: cellH,
                                    decoration: BoxDecoration(
                                      border: Border(
                                        right: col < 6 ? BorderSide(color: colors.separator) : BorderSide.none,
                                        bottom: r < 5 ? BorderSide(color: colors.separator) : BorderSide.none,
                                      ),
                                    ),
                                    child: _monthCell(
                                      colors,
                                      grid[r * 7 + col],
                                      dotsByDay[formatIsoDate(grid[r * 7 + col])] ?? const [],
                                      metrics: m,
                                      hidden: hidden[r * 7 + col],
                                      barRows: used[r * 7 + col],
                                      pin: (byDay[formatIsoDate(grid[r * 7 + col])] ?? const []).any((o) => o.showsPin),
                                    ),
                                  ),
                              ],
                            ),
                            for (final seg in segments)
                              if (seg.row == r && seg.lane < m.lanes)
                                Positioned(
                                  key: Key('calendarBar-${seg.span.key}-$r'),
                                  left: barSegmentRect(seg, cellW).left,
                                  top: m.barTop + seg.lane * (m.barH + m.gap),
                                  child: MonthBarSegment(
                                    segment: seg,
                                    cellW: cellW,
                                    height: m.barH,
                                    labelSize: m.labelSize,
                                    colors: colors,
                                    onOpen: (ctx, id) => openItemId(id, from: ctx),
                                  ),
                                ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
    final agenda = _selectedPanel(colors, selectedItems);
    // Grid and day panel are sibling content-layer cards on the base layer:
    // no outline, no card around them, hairlines only inside the grid.
    final framedGrid = SurfaceCard(child: gridView);
    if (_desktop) {
      return LayoutBuilder(
        builder: (context, c) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: framedGrid),
            if (c.maxWidth >= 760) ...[
              const SizedBox(width: Space.l),
              SizedBox(width: c.maxWidth >= 1000 ? 300 : 260, child: agenda),
            ],
          ],
        ),
      );
    }
    return Column(
      children: [
        Expanded(flex: 3, child: framedGrid),
        const SizedBox(height: Space.s),
        Expanded(flex: 2, child: agenda),
      ],
    );
  }

  Widget _selectedPanel(AppColors colors, List<CalendarOccurrence> items) {
    const week = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    final isToday = sameDay(_selected, DateTime.now());
    final lunar = lunarCellLabel(_selected);
    final all = AppScope.maybeOf(context)?.items.values ?? const <Item>[];
    final strip = upcomingStrip(items: all, today: DateTime.now());
    final reminders = _editing ? const <LocalReminder>[] : calendarReminders.plan.take(4).toList();
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 48,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isToday ? colors.accentFill : colors.fill,
            borderRadius: BorderRadius.circular(Radii.medium),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${_selected.month}月',
                style: AppText.caption.style.copyWith(
                  color: isToday ? colors.onAccent.withValues(alpha: 0.85) : colors.text2,
                  fontSize: 10.5,
                  height: 1.2,
                ),
              ),
              Text(
                '${_selected.day}',
                style: AppText.headline.style.copyWith(color: isToday ? colors.onAccent : colors.text, height: 1.1),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isToday ? '今天 · ${week[_selected.weekday - 1]}' : week[_selected.weekday - 1],
                key: const Key('calendarPanelTitle'),
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              Text(
                [formatIsoDate(_selected), if (_showLunar && lunar != null) '农历$lunar'].join(' · '),
                style: AppText.caption.style.copyWith(color: colors.text2),
              ),
            ],
          ),
        ),
        if (AppScope.maybeOf(context) != null)
          IconButton(
            tooltip: '在这天新建',
            onPressed: () => unawaited(_create(day: _selected)),
            icon: const Icon(Icons.add_rounded, size: 20),
          ),
      ],
    );
    final dayList = items.isEmpty
        ? Padding(
            key: const Key('calendarSelectedAgenda'),
            padding: const EdgeInsets.symmetric(vertical: Space.m),
            child: Row(
              children: [
                Icon(Icons.event_available_outlined, size: 18, color: colors.text3),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text(
                    _desktop ? '这天没有安排。右键日期或点「+」新建。' : '这天没有安排。长按日期可新建。',
                    style: AppText.caption.style.copyWith(color: colors.text2),
                  ),
                ),
              ],
            ),
          )
        : _dayList(colors, items, key: const Key('calendarSelectedAgenda'), shrinkWrap: true);
    return SurfaceCard(
      child: ListView(
        padding: const EdgeInsets.all(Space.l),
        children: [
          header,
          Padding(
            padding: const EdgeInsets.fromLTRB(0, Space.l, 0, Space.xs),
            child: Text(
              items.isEmpty ? '当天安排' : '当天安排 · ${items.length}',
              style: AppText.label.style.copyWith(color: colors.text3),
            ),
          ),
          dayList,
          if (strip.isNotEmpty && _view == CalendarViewKind.month) _upcomingSection(colors, strip),
          if (reminders.isNotEmpty) _reminderSection(colors, reminders),
        ],
      ),
    );
  }

  Widget _weekHeader(AppColors colors) {
    return Container(
      height: 32,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < weekDayLabels.length; i++)
            Expanded(
              child: Center(
                child: Text(
                  '周${weekDayLabels[i]}',
                  style: AppText.label.style.copyWith(color: i >= 5 ? colors.text3 : colors.text2),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _monthCell(
    AppColors colors,
    DateTime day,
    List<CalendarOccurrence> dots, {
    required _MonthMetrics metrics,
    required int hidden,
    required int barRows,
    required bool pin,
  }) {
    final inMonth = day.month == _focus.month;
    final isToday = sameDay(day, DateTime.now());
    final isSelected = sameDay(day, _selected);
    final lunar = metrics.showLunar ? lunarCellLabel(day) : null;
    final weekend = day.weekday >= 6;
    final numberColor = isToday ? colors.onAccent : (inMonth ? (weekend ? colors.text2 : colors.text) : colors.text3);
    final restFill = inMonth
        ? null
        : (colors.isDark ? Colors.black.withValues(alpha: 0.12) : colors.sidebar.withValues(alpha: 0.55));
    return _HoverSurface(
      selected: isSelected,
      selectedColor: colors.accentContainer.withValues(alpha: colors.isDark ? 0.55 : 0.7),
      restColor: restFill,
      colors: colors,
      duration: Motion.micro,
      onTap: () => setState(() {
        _selected = day;
        if (!inMonth) _focus = day;
      }),
      onLongPress: () => unawaited(_create(day: day)),
      onSecondaryTap: () => unawaited(_create(day: day)),
      child: Padding(
        padding: EdgeInsets.all(metrics.pad),
        child: KeyedSubtree(
          key: Key('calendarDay-${formatIsoDate(day)}'),
          child: LayoutBuilder(
            builder: (context, box) {
              final dayStyle = AppText.bodyStrong.style.copyWith(
                color: numberColor,
                fontSize: metrics.compact ? 12 : 13,
                height: 1,
                fontWeight: isToday || isSelected ? FontWeight.w600 : FontWeight.w500,
              );
              // Room left under the bars for ordinary (single-day) events.
              final barsHeight = metrics.lanesHeight(barRows);
              final room = box.maxHeight - (metrics.barTop - metrics.pad) - barsHeight;
              final lineH = metrics.compact ? 13.0 : 16.0;
              final fit = room <= 0 ? 0 : (room / lineH).floor();
              final showDots = dots.isNotEmpty && room >= 8;
              final asLines = !metrics.compact && fit >= 1;
              final shown = asLines ? (dots.length > fit ? (fit - 1).clamp(0, fit) : dots.length) : 0;
              // Sub-pixel rounding between the cell border and the lanes must
              // not paint an overflow stripe; the cell clips instead.
              return ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxHeight: box.maxHeight + 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: metrics.dayLine,
                        child: Row(
                          children: [
                            Container(
                              constraints: BoxConstraints(minWidth: metrics.dayLine - 2),
                              height: metrics.dayLine - 2,
                              padding: EdgeInsets.symmetric(horizontal: metrics.compact ? 2 : 4),
                              alignment: Alignment.center,
                              decoration: isToday
                                  ? BoxDecoration(
                                      color: colors.accentFill,
                                      borderRadius: BorderRadius.circular(Radii.pill),
                                    )
                                  : null,
                              child: Text('${day.day}', maxLines: 1, textScaler: TextScaler.noScaling, style: dayStyle),
                            ),
                            if (lunar != null && !metrics.stacked) ...[
                              const SizedBox(width: 3),
                              Flexible(
                                flex: 3,
                                child: Text(
                                  lunar,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  softWrap: false,
                                  textScaler: TextScaler.noScaling,
                                  style: AppText.caption.style.copyWith(
                                    color: _lunarIsFestival(lunar) ? colors.accent : colors.text3,
                                    fontSize: metrics.compact ? 9 : 10.5,
                                    height: 1,
                                  ),
                                ),
                              ),
                            ],
                            Expanded(
                              flex: 2,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (hidden > 0)
                                        Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: metrics.compact ? 2 : 4,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.fill,
                                            borderRadius: BorderRadius.circular(Radii.extraSmall),
                                          ),
                                          child: Text(
                                            '+$hidden',
                                            key: Key('calendarMore-${formatIsoDate(day)}'),
                                            textScaler: TextScaler.noScaling,
                                            style: AppText.caption.style.copyWith(
                                              color: colors.text2,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                      if (pin) Icon(Icons.push_pin_rounded, size: 11, color: colors.danger),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (lunar != null && metrics.stacked)
                        SizedBox(
                          height: metrics.lunarLine,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 2),
                            child: Text(
                              lunar,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              textScaler: TextScaler.noScaling,
                              style: AppText.caption.style.copyWith(
                                color: _lunarIsFestival(lunar) ? colors.accent : colors.text3,
                                fontSize: 9.5,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                      SizedBox(
                        height:
                            metrics.barTop -
                            metrics.pad -
                            metrics.dayLine -
                            (lunar != null && metrics.stacked ? metrics.lunarLine : 0) +
                            barsHeight,
                      ),
                      if (showDots && asLines) ...[
                        for (final o in dots.take(shown))
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => openItemId(o.itemId, from: context),
                            child: SizedBox(
                              height: lineH,
                              child: Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    margin: const EdgeInsets.only(left: 2, right: 4),
                                    decoration: BoxDecoration(
                                      color: _occurrenceColor(o, colors),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  if (!o.allDay && o.startTime != null) ...[
                                    Text(
                                      o.startTime!,
                                      textScaler: TextScaler.noScaling,
                                      style: AppText.caption.style.copyWith(
                                        color: colors.text3,
                                        fontSize: 10.5,
                                        height: 1,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                  ],
                                  Expanded(
                                    child: Text(
                                      o.title,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      textScaler: TextScaler.noScaling,
                                      style: AppText.caption.style.copyWith(
                                        color: inMonth ? colors.text : colors.text3,
                                        fontSize: 11,
                                        height: 1,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (dots.length > shown)
                          SizedBox(
                            height: lineH,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 2),
                              child: Text(
                                '还有 ${dots.length - shown} 项',
                                textScaler: TextScaler.noScaling,
                                style: AppText.caption.style.copyWith(color: colors.text2, fontSize: 10.5, height: 1.2),
                              ),
                            ),
                          ),
                      ] else if (showDots)
                        Expanded(
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Wrap(
                              spacing: 2,
                              runSpacing: 2,
                              children: [
                                for (final o in dots.take(4))
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: _occurrenceColor(o, colors),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Festivals and solar terms (not plain "初三" day names) get the accent.
  static bool _lunarIsFestival(String label) {
    const plain = [
      '初',
      '十',
      '廿',
      '二十',
      '三十',
      '正月',
      '二月',
      '三月',
      '四月',
      '五月',
      '六月',
      '七月',
      '八月',
      '九月',
      '十月',
      '冬月',
      '腊月',
      '闰',
    ];
    return !plain.any(label.startsWith);
  }

  /// The selected-day list also names subscriptions that are running that day
  /// without a charge on it, so a bar can be matched to a list entry.
  List<CalendarOccurrence> _withActiveSubscriptions(List<CalendarOccurrence> base, List<BarSpan> spans, DateTime day) {
    final have = {for (final o in base) o.itemId};
    final extra = <CalendarOccurrence>[];
    for (final sp in spans) {
      if (!sp.isSubscription || have.contains(sp.itemId) || !sp.coversDay(day)) continue;
      final entry = sp.entry;
      if (entry == null) continue;
      extra.add(
        occurrenceForEntry(
          entry,
          day,
          day,
          subtitle: [sp.muted ? '已停止续费' : '订阅中', if (sp.subtitle != null) sp.subtitle!].join(' · '),
        ),
      );
    }
    return [...base, ...extra];
  }

  Future<void> _moveOccurrence(CalendarOccurrence o, DateTime day) async {
    final sync = AppScope.maybeOf(context);
    final item = sync?.items[o.itemId];
    if (sync == null || item == null) return;
    final payload = movedPayload(item, dayDelta(o.date, day));
    if (payload == null) return;
    await sync.enqueueUpdate(item.id, payload: payload, mergePayload: false);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已移到 ${day.month}月${day.day}日')));
  }

  Widget _week(AppColors colors, Iterable<Item> items) {
    final start = startOfWeek(_focus);
    final days = List.generate(7, (i) => addDays(start, i));
    final occ = occurrencesInRange(items: items, start: days.first, end: days.last, today: DateTime.now());
    final itemsById = {for (final item in items) item.id: item};
    return Column(
      key: const Key('calendarWeekView'),
      children: [
        _weekHeader(colors),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final day in days)
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(right: BorderSide(color: colors.separator)),
                    ),
                    child: _HoverSurface(
                      selected: sameDay(day, _selected),
                      colors: colors,
                      duration: Motion.micro,
                      onTap: () => setState(() {
                        _selected = day;
                        _focus = day;
                      }),
                      onLongPress: () => unawaited(_create(day: day)),
                      onSecondaryTap: () => unawaited(_create(day: day)),
                      child: Padding(
                        padding: const EdgeInsets.all(Space.xs),
                        child: Column(
                          children: [
                            Text(
                              '${day.day}',
                              style: AppText.title.style.copyWith(
                                color: sameDay(day, DateTime.now()) ? colors.accent : colors.text,
                              ),
                            ),
                            if (_showLunar)
                              Text(
                                lunarCellLabel(day) ?? '',
                                style: AppText.caption.style.copyWith(color: colors.text3),
                              ),
                            Expanded(
                              child: DragTarget<CalendarOccurrence>(
                                onWillAcceptWithDetails: (d) =>
                                    canMoveOccurrence(itemsById[d.data.itemId]) && dayDelta(d.data.date, day) != 0,
                                onAcceptWithDetails: (d) => unawaited(_moveOccurrence(d.data, day)),
                                builder: (context, candidate, rejected) => DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: candidate.isEmpty ? null : colors.accent.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(Radii.small),
                                  ),
                                  child: _dayList(
                                    colors,
                                    [
                                      for (final o in occ)
                                        if (sameDay(o.date, day)) o,
                                    ],
                                    compact: true,
                                    draggableItems: itemsById,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _year(AppColors colors, Iterable<Item> items) {
    final occ = occurrencesInRange(
      items: items,
      start: DateTime(_focus.year, 1, 1),
      end: DateTime(_focus.year, 12, 31),
      today: DateTime.now(),
    );
    final marked = {for (final o in occ) formatIsoDate(o.date)};
    return GridView.builder(
      key: const Key('calendarYearView'),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 280,
        mainAxisExtent: 220,
        crossAxisSpacing: Space.m,
        mainAxisSpacing: Space.m,
      ),
      itemCount: 12,
      itemBuilder: (context, i) {
        final month = DateTime(_focus.year, i + 1, 1);
        final grid = monthGrid(month);
        return _HoverSurface(
          selected: month.year == _selected.year && month.month == _selected.month,
          colors: colors,
          duration: Motion.micro,
          borderRadius: BorderRadius.circular(Radii.card),
          restColor: paneFill(context, colors),
          onTap: () => setState(() {
            _focus = month;
            _selected = month;
            _view = CalendarViewKind.month;
          }),
          child: Padding(
            padding: const EdgeInsets.all(Space.s),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('${month.month}月', style: AppText.title.style.copyWith(color: colors.text)),
                ),
                _weekHeader(colors),
                const SizedBox(height: Space.xs),
                for (var r = 0; r < 6; r++)
                  Expanded(
                    child: Row(
                      children: [
                        for (var c = 0; c < 7; c++) Expanded(child: _miniDay(colors, grid[r * 7 + c], month, marked)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _miniDay(AppColors colors, DateTime day, DateTime month, Set<String> marked) {
    final inMonth = day.month == month.month;
    final has = marked.contains(formatIsoDate(day));
    final isToday = sameDay(day, DateTime.now());
    return Center(
      child: Text(
        '${day.day}',
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontFamily: FontTokens.family,
          color: inMonth ? (isToday ? colors.accent : (has ? colors.text : colors.text2)) : colors.text3,
          fontWeight: has || isToday ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }

  Widget _agenda(AppColors colors, Iterable<Item> items, {required DateTime start, required int days}) {
    final from = dateOnly(start);
    final to = addDays(from, days - 1);
    final occ = occurrencesInRange(items: items, start: from, end: to, today: DateTime.now());
    final groups = <String, List<CalendarOccurrence>>{};
    for (final o in occ) {
      groups.putIfAbsent(formatIsoDate(o.date), () => []).add(o);
    }
    final keys = groups.keys.toList()..sort();
    if (keys.isEmpty) {
      return Center(
        child: Text('这段时间没有日程、订阅或任务。', style: AppText.body.style.copyWith(color: colors.text2)),
      );
    }
    return ListView.builder(
      key: const Key('calendarAgenda'),
      itemCount: keys.length,
      itemBuilder: (context, i) {
        final key = keys[i];
        final day = parseIsoDate(key)!;
        return Padding(
          padding: const EdgeInsets.only(bottom: Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$key${_showLunar && lunarCellLabel(day) != null ? '  ${lunarCellLabel(day)}' : ''}',
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              _dayList(colors, groups[key]!, shrinkWrap: true),
            ],
          ),
        );
      },
    );
  }

  Widget _subscriptions(AppColors colors, Iterable<Item> items) {
    final today = DateTime.now();
    final entries =
        [
          for (final item in items)
            if (item.lifecycle == Lifecycle.active) CalendarEntry.fromItem(item),
        ].whereType<CalendarEntry>().where((e) => e.role == CalendarRole.subscription).toList()..sort((a, b) {
          final na = subscriptionNextCharge(a, today);
          final nb = subscriptionNextCharge(b, today);
          if (na == null && nb == null) return a.title.compareTo(b.title);
          if (na == null) return 1;
          if (nb == null) return -1;
          return na.compareTo(nb);
        });
    final totals = subscriptionTotals(entries, today);
    return Column(
      key: const Key('calendarSubscriptions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (totals.isEmpty)
          Text('暂无计入合计的订阅。已暂停、已取消或已到期的订阅不计入。', style: AppText.body.style.copyWith(color: colors.text2))
        else
          Wrap(
            spacing: Space.l,
            runSpacing: Space.s,
            children: [
              for (final t in totals)
                DecoratedBox(
                  decoration: BoxDecoration(color: colors.fill, borderRadius: BorderRadius.circular(Radii.small)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
                    child: Text(
                      '${t.currency}  本月应付 ${formatMoney(t.thisMonthDue, t.currency)}  ·  月均 ${formatMoney(t.monthlyAverage, t.currency)}  ·  年均 ${formatMoney(t.yearlyAverage, t.currency)}',
                      style: AppText.body.style.copyWith(color: colors.text),
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: Space.m),
        Expanded(
          child: ListView.builder(
            itemCount: entries.length,
            itemBuilder: (context, i) {
              final e = entries[i];
              final next = subscriptionNextCharge(e, today);
              final status = subscriptionStatus(e, today);
              final amount = e.billing?.amount;
              return _EventRow(
                height: _hit,
                leading: Icon(
                  Icons.circle,
                  size: 12,
                  color: barColor(name: e.color, role: e.role, id: e.id, colors: colors),
                ),
                title: e.title,
                subtitle: [
                  billingStatusLabel(status),
                  if (next != null) '下次 ${formatIsoDate(next)}',
                  if (amount != null) formatMoney(amount, e.billing?.currency ?? '—'),
                  billingCycleLabel(e.billing?.cycle ?? BillingCycle.monthly),
                ].join(' · '),
                trailing: e.billing?.url == null ? null : Icon(Icons.link, size: 16, color: colors.text3),
                onTap: () => openItemId(e.id, from: context),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _countdowns(AppColors colors, Iterable<Item> items) {
    final today = DateTime.now();
    final entries =
        [
              for (final item in items)
                if (item.lifecycle == Lifecycle.active) CalendarEntry.fromItem(item),
            ]
            .whereType<CalendarEntry>()
            .where((e) => e.role == CalendarRole.countdown || e.role == CalendarRole.important)
            .toList();
    entries.sort((a, b) {
      final da = countDisplay(a, today)?.days ?? 1 << 20;
      final db = countDisplay(b, today)?.days ?? 1 << 20;
      int rank(int d) => d == 0 ? -1 : (d > 0 ? d : 100000 + (-d));
      final c = rank(da).compareTo(rank(db));
      return c != 0 ? c : a.title.compareTo(b.title);
    });
    return ListView.builder(
      key: const Key('calendarCountdowns'),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        final d = countDisplay(e, today);
        return _EventRow(
          height: _hit,
          leading: Icon(
            e.pinned || e.role == CalendarRole.important ? Icons.push_pin : Icons.flag_outlined,
            color: calendarColor(e.color, e.role, colors),
            size: 18,
          ),
          title: e.title,
          subtitle: [
            calendarRoleLabel(e.role),
            if (d != null) d.label,
            if (d?.age != null) ageLabel(d!.age!),
          ].join(' · '),
          onTap: () => openItemId(e.id, from: context),
        );
      },
    );
  }

  Widget _dayList(
    AppColors colors,
    List<CalendarOccurrence> items, {
    Key? key,
    bool compact = false,
    bool shrinkWrap = false,
    Map<String, Item>? draggableItems,
  }) {
    if (items.isEmpty) {
      return KeyedSubtree(
        key: key,
        child: Padding(
          padding: const EdgeInsets.only(top: Space.s),
          child: Text(
            _desktop ? '这一天还没有日程或任务。右键或点击「新建」。' : '这一天还没有日程或任务。长按日期可新建。',
            style: AppText.caption.style.copyWith(color: colors.text3),
          ),
        ),
      );
    }
    return ListView.builder(
      key: key,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      itemCount: items.length,
      itemBuilder: (context, i) {
        final o = items[i];
        final color = _occurrenceColor(o, colors);
        final time = o.allDay ? (o.isTask ? '任务' : '全天') : (o.startTime ?? (o.isTask ? '任务' : ''));
        final row = _EventRow(
          height: compact ? Sizes.compact + 8 : _hit,
          leading: o.isTask
              ? Icon(Icons.check_circle_outline_rounded, color: color, size: compact ? 14 : 18)
              : _ColorStripe(color: color, height: compact ? 18 : 28),
          title: o.title,
          subtitle: [
            if (time.isNotEmpty) time,
            if (o.subtitle != null) o.subtitle!,
            if (o.isTask) '只读，点开任务编辑页',
          ].join(' · '),
          compact: compact,
          onTap: () => openItemId(o.itemId, from: context),
        );
        if (draggableItems == null || !canMoveOccurrence(draggableItems[o.itemId])) return row;
        return LongPressDraggable<CalendarOccurrence>(
          key: Key('calendarDrag-${o.id}'),
          data: o,
          feedback: Material(
            color: colors.elevated,
            borderRadius: BorderRadius.circular(Radii.small),
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
              child: Text(o.title, style: AppText.caption.style.copyWith(color: colors.text)),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: row),
          child: row,
        );
      },
    );
  }
}

/// One colour per item everywhere: a subscription without a picked colour gets
/// the same stable colour as its bar.
Color _occurrenceColor(CalendarOccurrence o, AppColors colors) {
  final role = o.role;
  if (role == null) return calendarColor(o.color, o.role, colors);
  return barColor(name: o.color, role: role, id: o.itemId, colors: colors);
}

String _hmLabel(DateTime d) {
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:$mm';
}

/// Vertical layout of a month cell: day number, optional lunar line, then lanes
/// of bars. All sizes are fixed so bars line up across the cells of a row.
class _MonthMetrics {
  const _MonthMetrics._({
    required this.showLunar,
    required this.compact,
    required this.lanes,
    required this.cellH,
    this.stacked = false,
  });

  final bool showLunar;

  /// Narrow cells (phones) put the lunar day on its own line under the number
  /// instead of clipping it beside the number.
  final bool stacked;

  /// Short cells (a phone with the day list below): tighter lanes and text.
  final bool compact;
  final int lanes;
  final double cellH;

  /// Wide cells keep the lunar day on the number line, so it costs no height.
  double get lunarLine => stacked ? 12 : 0;

  double get pad => compact ? 3 : 4;
  double get dayLine => compact ? 18 : 22;
  double get gap => 2;
  double get barH => compact ? 14 : (cellH >= 96 ? 20 : (cellH >= 84 ? 18 : 17));
  double get labelSize => compact ? 10 : 11.5;

  /// Top of lane 0 inside the row.
  double get barTop => pad + dayLine + (showLunar ? lunarLine : 0) + (compact ? 1 : 2);

  /// Height that [rows] lanes of bars take, including the gaps between them.
  double lanesHeight(int rows) => rows <= 0 ? 0 : rows * barH + (rows - 1) * gap + gap;

  factory _MonthMetrics.of({
    required double cellH,
    required bool lunarOn,
    required bool hasBars,
    bool desktop = false,
    double cellW = 100,
  }) {
    final stacked = cellW < 72;
    int lanesFor(bool compact, bool lunar) {
      final probe = _MonthMetrics._(showLunar: lunar, compact: compact, lanes: 0, cellH: cellH, stacked: stacked);
      final room = cellH - probe.barTop - probe.pad;
      final n = ((room + probe.gap) / (probe.barH + probe.gap)).floor();
      return n < 0 ? 0 : n;
    }

    // Pick the layout that shows the most lanes of bars. Ties prefer showing
    // the lunar day, then the roomier (non-compact) lane size. Desktop keeps
    // readable 17px+ bars and shows "+N" sooner instead of going compact.
    var best = (compact: cellH < 56, lunar: false, score: -1);
    for (final c in [false, true]) {
      if (!c && cellH < 56) continue;
      if (c && desktop && cellH >= 56) continue;
      for (final l in [false, if (lunarOn && cellH >= 40) true]) {
        final lanes = lanesFor(c, l);
        if (l && stacked && hasBars && lanes < 2) continue;
        final score = lanes * 10 + (l ? 5 : 0) + (c ? 0 : 1);
        if (score > best.score) best = (compact: c, lunar: l, score: score);
      }
    }
    final compact = best.compact;
    final showLunar = best.lunar;
    return _MonthMetrics._(
      showLunar: showLunar,
      compact: compact,
      lanes: lanesFor(compact, showLunar),
      cellH: cellH,
      stacked: stacked,
    );
  }
}

class _HoverSurface extends StatefulWidget {
  const _HoverSurface({
    required this.colors,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.selected = false,
    this.selectedColor,
    this.restColor,
    this.borderRadius,
    this.duration = Motion.micro,
  });

  final AppColors colors;
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final bool selected;
  final Color? selectedColor;
  final Color? restColor;

  final BorderRadius? borderRadius;
  final Duration duration;

  @override
  State<_HoverSurface> createState() => _HoverSurfaceState();
}

class _HoverSurfaceState extends State<_HoverSurface> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? BorderRadius.zero;
    final reduce = MediaQuery.disableAnimationsOf(context);
    Color? fill = widget.restColor;
    if (widget.selected) {
      fill = widget.selectedColor ?? widget.colors.selected;
    } else if (_hover || _focused) {
      fill = Color.alphaBlend(widget.colors.hover, widget.restColor ?? Colors.transparent);
    }
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onSecondaryTap,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : widget.duration,
          curve: MotionCurves.standard,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: radius,
            border: _focused ? Border.all(color: widget.colors.accent.withValues(alpha: 0.8)) : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({
    required this.height,
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.compact = false,
  });

  final double height;
  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return _HoverSurface(
      colors: colors,
      duration: Motion.microShort,
      borderRadius: BorderRadius.circular(Radii.small),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? Space.xs : Space.s, vertical: Space.xs),
          child: Row(
            children: [
              leading,
              SizedBox(width: compact ? Space.xs : Space.s),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body.style.copyWith(color: colors.text),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.style.copyWith(color: colors.text2),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({super.key, required this.title, required this.onTap, this.leading, this.selected = false});

  final Widget? leading;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return _HoverSurface(
      colors: colors,
      selected: selected,
      duration: Motion.microShort,
      borderRadius: BorderRadius.circular(Radii.small),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Sizes.bar),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.s),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: Space.s)],
              Expanded(
                child: Text(title, style: AppText.body.style.copyWith(color: colors.text)),
              ),
              if (selected) Icon(Icons.check, size: 16, color: colors.accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// Short rounded colour bar that leads an event row (Outlook / Fantastical).
class _ColorStripe extends StatelessWidget {
  const _ColorStripe({required this.color, this.height = 22});
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 4,
      height: height,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.pill)),
    );
  }
}
