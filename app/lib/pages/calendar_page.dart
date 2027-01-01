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
import '../l10n/strings.dart';
import '../platform/file_pick.dart';
import '../platform/save_file.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../widgets/page_motion.dart';
import '../widgets/stage.dart';
import '../widgets/countdown_widgets.dart';
import '../widgets/ui.dart';
import 'inbox_actions.dart';
import 'calendar_bars.dart';
import 'calendar_editor.dart';
import 'task_editor.dart';

enum CalendarViewKind { month, week, year, agenda, subscriptions, countdowns }

const _lunarPref = 'calendar.show_lunar';

String calendarViewLabel(CalendarViewKind view) => switch (view) {
  CalendarViewKind.month => tr('月', 'Month'),
  CalendarViewKind.week => tr('周', 'Week'),
  CalendarViewKind.year => tr('年', 'Year'),
  CalendarViewKind.agenda => tr('议程', 'Agenda'),
  CalendarViewKind.subscriptions => tr('订阅', 'Subs'),
  CalendarViewKind.countdowns => tr('倒计时', 'Countdown'),
};

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, this.initialView, this.onOpenItem});

  final CalendarViewKind? initialView;
  final void Function(Item item, {Rect? origin})? onOpenItem;

  @override
  State<CalendarPage> createState() => CalendarPageState();
}

class CalendarPageState extends State<CalendarPage> with WidgetsBindingObserver {
  DateTime _focus = dateOnly(DateTime.now());
  DateTime _selected = dateOnly(DateTime.now());
  late CalendarViewKind _view = widget.initialView ?? CalendarViewKind.month;
  bool _showLunar = true;
  String? _openCalendarId;
  Item? _openTask;
  Rect? _openOrigin;
  final _editor = GlobalKey<CalendarEditorState>();
  final _taskEditor = GlobalKey<TaskEditorState>();
  final _boardFocus = FocusNode(debugLabel: 'calendarBoard');
  SyncController? _listening;
  int _syncRev = 0;
  String? _lastReminderSig;
  Object? _monthCacheKey;
  _MonthSnapshot? _monthCache;
  Object? _upcomingCacheKey;
  List<CalendarOccurrence>? _upcomingCache;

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

  void _onSync() {
    _syncRev++;
    unawaited(_reschedule());
  }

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

  Future<void> _reschedule({bool force = false}) async {
    final sync = _listening;
    if (sync == null) return;
    final keys = <String>[
      for (final item in sync.items.values)
        if (item.lifecycle == Lifecycle.active && (isCalendarType(item.type) || TaskRecord.isTaskItem(item)))
          '${item.id}@${item.revision}@${item.updatedAt}',
    ]..sort();
    final sig = '${sync.appSettings.notificationsEnabled ? 1 : 0}:${keys.join(';')}';
    if (force || sig != _lastReminderSig) {
      _lastReminderSig = sig;
      if (sync.appSettings.notificationsEnabled) {
        await calendarReminders.reschedule(sync.items.values);
      }
    }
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
    final origin = globalRectOf(from);
    if (widget.onOpenItem != null) {
      widget.onOpenItem!(item, origin: origin);
      return;
    }
    setState(() {
      _openOrigin = origin;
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

  void setView(CalendarViewKind view, {bool focusToday = false}) {
    if (!mounted) return;
    setState(() {
      _view = view;
      if (focusToday) {
        final today = dateOnly(DateTime.now());
        _focus = today;
        _selected = today;
      }
    });
  }

  Future<void> _create({DateTime? day, CalendarRole? role, BuildContext? anchor}) async {
    final sync = _listening;
    if (sync == null) return;
    final anchorRect = globalRectOf(anchor);
    Widget buildChoices(BuildContext sheetCtx) {
      final colors = AppColors.ofContext(sheetCtx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('新建', 'New'), style: AppText.title.style.copyWith(color: colors.text)),
          const SizedBox(height: Space.m),
          for (final r in CalendarRole.values)
            _MenuRow(
              key: Key('calendarRole-${calendarRoleWire(r)}'),
              leading: Icon(Icons.circle, color: roleColor(r, colors), size: 11),
              title: calendarRoleLabel(r),
              onTap: () => Navigator.pop(sheetCtx, r),
            ),
          const Divider(height: Space.l),
          _MenuRow(
            key: const Key('calendarNatural'),
            leading: Icon(AppIcons.textFont, size: 15, color: colors.text3),
            title: tr('用一句话快录（可选）', 'Quick sentence entry'),
            onTap: () {
              Navigator.pop(sheetCtx);
              unawaited(_createFromSentence(day: day));
            },
          ),
        ],
      );
    }

    final CalendarRole? chosen;
    if (role != null) {
      chosen = role;
    } else if (!_desktop) {
      chosen = await showModalBottomSheet<CalendarRole>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheetCtx) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.35,
          maxChildSize: 0.92,
          builder: (ctx, scrollCtrl) => SingleChildScrollView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xxl),
            child: buildChoices(ctx),
          ),
        ),
      );
    } else {
      chosen = await showAnchoredOverlayCard<CalendarRole>(
        context: anchor ?? context,
        builder: (ctx) => OverlayCard(width: 320, child: buildChoices(ctx)),
      );
    }
    if (chosen == null || !mounted) return;
    final today = dateOnly(DateTime.now());
    final pickedDay = dateOnly(day ?? _selected);
    // A brand-new countdown defaults to tomorrow when today/past is selected
    // so it starts counting down instead of immediately showing "elapsed".
    final start = (chosen == CalendarRole.countdown && !pickedDay.isAfter(today))
        ? addDays(today, 1)
        : pickedDay;
    final title = switch (chosen) {
      CalendarRole.event => tr('新的日程', 'New event'),
      CalendarRole.subscription => tr('新的订阅', 'New subscription'),
      CalendarRole.important => tr('新的重要日期', 'New important date'),
      CalendarRole.countdown => tr('新的倒计时', 'New countdown'),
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
    if (widget.onOpenItem != null) {
      setState(() {
        _selected = start;
        _focus = start;
      });
      widget.onOpenItem!(item, origin: anchorRect);
    } else {
      setState(() {
        _selected = start;
        _focus = start;
        _openOrigin = anchorRect;
        _openCalendarId = item.id;
      });
    }
    unawaited(_reschedule());
    unawaited(_publishWidget());
  }

  Future<void> _createFromSentence({DateTime? day}) async {
    final sync = _listening;
    if (sync == null) return;
    final sentence = await promptText(
      context: context,
      title: tr('用一句话快录', 'Quick sentence entry'),
      hintText: tr('明天下午3点开会 / 下周五网飞续费（未写日期默认当天）', 'Tomorrow 3pm meeting / Netflix next Friday'),
      confirm: tr('创建', 'Create'),
      fieldKey: const Key('calendarSentence'),
      submitKey: const Key('calendarSentenceSubmit'),
    );
    if (sentence == null || sentence.trim().isEmpty || !mounted) return;
    final parsed = parseNaturalEvent(sentence, today: day ?? DateTime.now());
    if (parsed == null) {
      // Fall back gracefully to the selected date and open CalendarEditor so
      // the user is never blocked by strict natural-language syntax.
      final targetDay = dateOnly(day ?? _selected);
      final item = await sync.createCalendar(
        title: sentence.trim(),
        role: CalendarRole.event,
        payload: <String, dynamic>{
          'start_date': formatIsoDate(targetDay),
          'end_date': formatIsoDate(targetDay),
          'all_day': true,
          'timezone': CalendarEntry.defaultTimezone,
          'reminders': const [0, 1, 7],
        },
      );
      if (!mounted) return;
      setState(() {
        _selected = targetDay;
        _focus = targetDay;
      });
      openItem(item);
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
          cycle: switch (parsed.recur.freq) {
            RecurFreq.yearly => BillingCycle.yearly,
            RecurFreq.weekly => BillingCycle.weekly,
            RecurFreq.daily => BillingCycle.custom,
            RecurFreq.monthly || RecurFreq.none => BillingCycle.monthly,
          },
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
    final PickedFile? file;
    try {
      file = await pickSinglePlatformFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'iCalendar', extensions: ['ics'], mimeTypes: ['text/calendar']),
        ],
      );
    } catch (e) {
      _toast('${tr('选择 ICS 文件失败', 'Could not pick ICS file')}：$e');
      return;
    }
    if (file == null) return;
    List<IcsDraft> drafts;
    try {
      drafts = importIcs(utf8.decode(await file.readAsBytes(), allowMalformed: true));
    } catch (e) {
      _toast('${tr('无法读取这个 ICS 文件', 'Could not read ICS file')}：$e');
      return;
    } finally {
      await file.cleanupTemporary();
    }
    if (drafts.isEmpty) {
      _toast(tr('文件里没有可导入的日程', 'No calendar entries found in ICS file'));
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
      _back = day.isBefore(_focus);
      _selected = day;
      _focus = day;
      if (_view == CalendarViewKind.year) _view = CalendarViewKind.month;
    });
  }

  void _moveSelected(int days) {
    final next = dateOnly(addDays(_selected, days));
    setState(() {
      _back = days < 0;
      _selected = next;
      if (_view == CalendarViewKind.month && next.month != _focus.month) _focus = next;
      if (_view == CalendarViewKind.week) _focus = next;
      if (_view == CalendarViewKind.year && next.year != _focus.year) _focus = next;
    });
  }

  /// Direction of the last date move, for the shared-axis month change.
  bool _back = false;

  void _shiftPrev() {
    setState(() {
      _back = true;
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
      _back = false;
      _focus = switch (_view) {
        CalendarViewKind.year => DateTime(_focus.year + 1, _focus.month, 1),
        CalendarViewKind.week => addDays(_focus, 7),
        CalendarViewKind.agenda => addDays(_focus, 30),
        _ => addCalendarMonths(_focus, 1),
      };
      if (_view == CalendarViewKind.week) _selected = startOfWeek(_focus);
    });
  }

  Object get _periodKey => switch (_view) {
    CalendarViewKind.year => _focus.year,
    CalendarViewKind.week => startOfWeek(_focus),
    _ => (_focus.year, _focus.month),
  };

  String get _title => switch (_view) {
    CalendarViewKind.month || CalendarViewKind.week => monthTitle(_focus),
    CalendarViewKind.year => yearTitle(_focus),
    CalendarViewKind.agenda => tr('议程', 'Agenda'),
    CalendarViewKind.subscriptions => tr('订阅', 'Subscriptions'),
    CalendarViewKind.countdowns => tr('倒计时', 'Countdowns'),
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
        if (!_desktop) _mobileViewStrip(colors),
        _toolbar(colors, sync),
        Expanded(
          child: Padding(
            // One gutter for grid and day panel below the unified 52px top bar.
            padding: EdgeInsets.fromLTRB(
              _desktop ? PageInsets.desktop : PageInsets.mobile,
              _desktop ? Space.m : Space.s + 2,
              _desktop ? PageInsets.desktop : PageInsets.mobile,
              _desktop ? PageInsets.desktop : PageInsets.mobile,
            ),
            // Month / week / year change: shared axis X (M3), the new period
            // enters from the side it comes from; switching views also
            // cross-fades. Keyed by the visible period so nothing pops in.
            child: SharedAxisSwitcher(
              backward: _back,
              child: KeyedSubtree(key: ValueKey((_view, _periodKey)), child: _body(context, colors, items)),
            ),
          ),
        ),
      ],
    );
  }

  static String get _permissionNote => tr(
    '不申请日历权限 · 提醒使用应用内本地通知，不写入系统日历',
    'No OS calendar permissions · Uses local in-app notifications only',
  );

  /// Context line under the title: today's date, weekday and lunar day.
  String get _todayLine {
    final now = DateTime.now();
    if (AppI18n.isEn) {
      const weekEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
      return 'Today · ${shortMonthLabel(now.month)} ${now.day}, ${weekEn[now.weekday - 1]}';
    }
    const week = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final lunar = lunarCellLabel(now);
    return '今天 ${now.month}月${now.day}日 ${week[now.weekday - 1]}${lunar == null ? '' : ' · 农历$lunar'}';
  }

  Widget _toolbar(AppColors colors, SyncController? sync) {
    final wide = _desktop;
    final m = Metrics.of(context);
    final nav = Container(
      height: m.control,
      // Sunken 8px rounded-rect date navigator matching PillSegmented.
      decoration: BoxDecoration(
        color: baseWash(colors),
        borderRadius: BorderRadius.circular(Radii.small),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _navArrow(colors, AppIcons.chevronLeft, tr('上一段', 'Previous'), _shiftPrev),
          InkWell(
            key: const Key('calendarToday'),
            onTap: _goToday,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s + 2),
              child: Center(
                child: OpticalText(
                  tr('今天', 'Today'),
                  style: AppText.bodyStrong.buttonStyle.copyWith(
                    color: colors.text,
                    fontSize: wide ? 12.5 : 13,
                  ),
                ),
              ),
            ),
          ),
          _navArrow(colors, AppIcons.chevronRight, tr('下一段', 'Next'), _shiftNext),
        ],
      ),
    );
    final create = sync == null
        ? null
        : Builder(
            // The picker grows from this button (its anchor), not the page.
            builder: (anchor) => InkWell(
              key: const Key('calendarCreate'),
              borderRadius: BorderRadius.circular(m.controlRadius),
              onTap: () => unawaited(
                _view == CalendarViewKind.countdowns
                    ? _createQuickCountdown(anchor: anchor)
                    : _create(anchor: anchor),
              ),
              child: PrimaryActionChip(label: tr('新建', 'New'), compact: !wide),
            ),
          );
    // One centered header (inbox / tasks pattern). Secondary settings (lunar,
    // the permission note) live in one "视图选项" button instead of loose
    // toggles in the corner.
    final options = Builder(
      builder: (btnCtx) => RoundIconButton(
        buttonKey: const Key('calendarViewMenu'),
        icon: AppIcons.options,
        tooltip: tr('视图选项', 'View options'),
        onTap: () => unawaited(_pickView(includeViews: false, anchor: btnCtx)),
      ),
    );
    return CenteredHeader(
      title: _title,
      titleKey: const Key('calendarTitle'),
      showTitle: wide,
      spreadNarrow: true,
      status: Text(_todayLine, maxLines: 1, overflow: TextOverflow.ellipsis),
      action: create,
      controls: [
        if (!wide)
          Padding(
            padding: const EdgeInsets.only(right: Space.xs),
            child: Text(
              _title,
              key: const Key('calendarTitle'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.title.style.copyWith(color: colors.text),
            ),
          ),
        if (wide) _viewPills(colors),
        if (_view != CalendarViewKind.subscriptions && _view != CalendarViewKind.countdowns) nav,
        options,
      ],
    );
  }

  Widget _navArrow(AppColors colors, IconData icon, String tooltip, VoidCallback onTap) {
    final m = Metrics.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: m == Metrics.desktop ? 28 : 32,
          height: m.control,
          child: Center(child: Icon(icon, size: m == Metrics.desktop ? 16 : 18, color: colors.text2)),
        ),
      ),
    );
  }

  Widget _mobileViewStrip(AppColors colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background.withValues(alpha: colors.isDark ? 0.50 : 0.65),
        border: Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(Space.m, 5, Space.m, 5),
          children: [
            for (final v in CalendarViewKind.values)
              Padding(
                padding: const EdgeInsets.only(right: Space.xs + 2),
                child: Material(
                  color: _view == v ? colors.accentContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(Radii.small),
                  child: InkWell(
                    key: Key('calendarView-${v.name}'),
                    borderRadius: BorderRadius.circular(Radii.small),
                    onTap: () => setState(() => _view = v),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      child: OpticalText(
                        calendarViewLabel(v),
                        style: (_view == v ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(
                          color: _view == v ? colors.onAccentContainer : colors.text2,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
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

  Future<void> _pickView({bool includeViews = true, BuildContext? anchor}) async {
    final chosen = await showAnchoredOverlayCard<CalendarViewKind>(
      context: anchor ?? context,
      builder: (context) {
        final colors = AppColors.ofContext(context);
        return OverlayCard(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(includeViews ? tr('视图', 'Views') : tr('视图选项', 'View options'), style: AppText.title.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              if (includeViews) ...[
                for (final v in CalendarViewKind.values)
                  _MenuRow(
                    key: Key('calendarView-${v.name}'),
                    title: calendarViewLabel(v),
                    selected: _view == v,
                    onTap: () => Navigator.pop(context, v),
                  ),
                const SizedBox(height: Space.s),
                const Divider(),
              ],
              InkWell(
                key: const Key('calendarLunarToggle'),
                borderRadius: BorderRadius.circular(Radii.small),
                onTap: () {
                  unawaited(_setLunar(!_showLunar));
                  Navigator.pop(context, _view);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s + 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(tr('显示农历', 'Show lunar calendar'), style: AppText.body.style.copyWith(color: colors.text)),
                      ),
                      const SizedBox(width: Space.m),
                      AlignedSwitch(
                        value: _showLunar,
                        onChanged: (v) {
                          unawaited(_setLunar(v));
                          Navigator.pop(context, _view);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: Space.m),
              _MenuRow(
                key: const Key('calendarImportIcs'),
                leading: Icon(AppIcons.upload, size: 15, color: colors.text2),
                title: tr('导入 ICS 日历文件', 'Import ICS file'),
                onTap: () {
                  Navigator.pop(context);
                  unawaited(_importIcs());
                },
              ),
              _MenuRow(
                key: const Key('calendarExportIcs'),
                leading: Icon(AppIcons.download, size: 15, color: colors.text2),
                title: tr('导出 ICS 日历文件', 'Export ICS file'),
                onTap: () {
                  Navigator.pop(context);
                  unawaited(_exportIcs());
                },
              ),
              const SizedBox(height: Space.xs),
              Text(_permissionNote, style: AppText.caption.style.copyWith(color: colors.text3)),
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
        _panelHeading(colors, tr('即将到来', 'Upcoming')),
        for (final o in strip.take(5))
          Builder(
            builder: (rowCtx) => _EventRow(
              height: 40,
              compact: true,
              leading: _ColorStripe(color: _occurrenceColor(o, colors)),
              title: o.title,
              subtitle: o.subtitle ?? formatIsoDate(o.date),
              trailing: Text(_shortDate(o.date), style: AppText.caption.style.copyWith(color: colors.text3)),
              onTap: () => openItemId(o.itemId, from: rowCtx),
            ),
          ),
      ],
    );
  }

  Widget _reminderSection(AppColors colors, List<LocalReminder> reminders) {
    return Column(
      key: const Key('calendarReminders'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelHeading(colors, tr('即将提醒', 'Reminders')),
        for (final r in reminders.take(4))
          Builder(
            builder: (rowCtx) => _EventRow(
              height: 36,
              compact: true,
              leading: Icon(AppIcons.notification, color: colors.text3, size: 16),
              title: r.title,
              trailing: Text(_hmLabel(r.fireAt), style: AppText.caption.style.copyWith(color: colors.text3)),
              onTap: () => openItemId(r.itemId, from: rowCtx),
            ),
          ),
      ],
    );
  }

  Widget _panelHeading(AppColors colors, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, Space.l, 0, Space.xs),
      child: Text(label, style: AppText.label.style.copyWith(color: colors.text3)),
    );
  }

  String _shortDate(DateTime d) {
    final days = daysBetween(dateOnly(DateTime.now()), dateOnly(d));
    if (days == 0) return tr('今天', 'Today');
    if (days == 1) return tr('明天', 'Tomorrow');
    if (days > 1 && days < 7) return tr('$days 天后', 'In $days d');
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

  _MonthSnapshot _monthSnapshot(Iterable<Item> items, DateTime now) {
    final key = (_focus.year, _focus.month, _showLunar, _syncRev, now.year, now.month, now.day, items.length);
    final cached = _monthCache;
    if (cached != null && _monthCacheKey == key) return cached;
    final grid = monthGrid(_focus);
    final occ = occurrencesInRange(items: items, start: grid.first, end: grid.last, today: now);
    final spans = barSpansInRange(items: items, from: grid.first, to: grid.last, today: now);
    final placed = packLanes(spans, gridStart: grid.first, dayCount: grid.length);
    final segments = splitRows(placed, gridStart: grid.first);
    final barItemIds = {for (final sp in spans) sp.itemId};
    final byDay = <String, List<CalendarOccurrence>>{};
    final dotsByDay = <String, List<CalendarOccurrence>>{};
    for (final o in occ) {
      final dkey = formatIsoDate(o.date);
      byDay.putIfAbsent(dkey, () => []).add(o);
      if (!barItemIds.contains(o.itemId)) dotsByDay.putIfAbsent(dkey, () => []).add(o);
    }
    final lunarLabels = _showLunar
        ? [for (final d in grid) lunarCellLabel(d)]
        : List<String?>.filled(grid.length, null);
    final snap = _MonthSnapshot(
      grid: grid,
      spans: spans,
      placed: placed,
      segments: segments,
      byDay: byDay,
      dotsByDay: dotsByDay,
      lunarLabels: lunarLabels,
    );
    _monthCacheKey = key;
    _monthCache = snap;
    return snap;
  }

  Widget _month(AppColors colors, Iterable<Item> items) {
    final now = DateTime.now();
    final snap = _monthSnapshot(items, now);
    final grid = snap.grid;
    final spans = snap.spans;
    final placed = snap.placed;
    final segments = snap.segments;
    final byDay = snap.byDay;
    final dotsByDay = snap.dotsByDay;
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
                                      lunarLabel: snap.lunarLabels[r * 7 + col],
                                      today: now,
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
    final framedGrid = RepaintBoundary(child: SurfaceCard(child: gridView));
    if (_desktop) {
      return LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth >= 760) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: framedGrid),
                const SizedBox(width: Space.l),
                SizedBox(width: c.maxWidth >= 1000 ? 300 : 260, child: agenda),
              ],
            );
          }
          return Column(
            children: [
              Expanded(flex: 3, child: framedGrid),
              const SizedBox(height: Space.s),
              Expanded(flex: 2, child: agenda),
            ],
          );
        },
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
    const weekEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final weekName = AppI18n.isEn ? weekEn[_selected.weekday - 1] : week[_selected.weekday - 1];
    final now = DateTime.now();
    final isToday = sameDay(_selected, now);
    final lunar = lunarCellLabel(_selected);
    final all = AppScope.maybeOf(context)?.items.values ?? const <Item>[];
    final upKey = (_syncRev, now.year, now.month, now.day, all.length);
    final strip = (_upcomingCacheKey == upKey && _upcomingCache != null)
        ? _upcomingCache!
        : (_upcomingCache = upcomingStrip(items: all, today: now));
    _upcomingCacheKey = upKey;
    final countdowns = activeCountdownEntries(all, now: now);
    final reminders = _editing ? const <LocalReminder>[] : calendarReminders.plan.take(4).toList();
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          key: const Key('calendarPanelDate'),
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isToday ? colors.accentFill : colors.fill,
            borderRadius: BorderRadius.circular(13),
            boxShadow: isToday && !colors.isDark
                ? [BoxShadow(color: colors.accentFill.withValues(alpha: 0.24), blurRadius: 8, offset: const Offset(0, 2))]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                shortMonthLabel(_selected.month),
                style: AppText.caption.style.copyWith(
                  color: isToday ? colors.onAccent.withValues(alpha: 0.85) : colors.text2,
                  fontSize: 10.5,
                  height: 1.2,
                ),
              ),
              Text(
                '${_selected.day}',
                style: AppText.headline.style.copyWith(
                  color: isToday ? colors.onAccent : colors.text,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.s + 2),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isToday ? '${tr('今天', 'Today')} · $weekName' : weekName,
                key: const Key('calendarPanelTitle'),
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              Text(
                [formatIsoDate(_selected), if (_showLunar && !AppI18n.isEn && lunar != null) '农历$lunar'].join(' · '),
                // Keep the date + lunar on one line; it used to wrap "初二"
                // so the last character dropped to its own line.
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: AppText.caption.style.copyWith(color: colors.text2),
              ),
            ],
          ),
        ),
        if (AppScope.maybeOf(context) != null)
          Builder(
            builder: (btnCtx) => IconButton(
              tooltip: tr('在这天新建', 'Create on this day'),
              onPressed: () => unawaited(_create(day: _selected, anchor: btnCtx)),
              icon: Icon(AppIcons.add, size: 18),
              style: IconButton.styleFrom(
                minimumSize: const Size.square(32),
                fixedSize: const Size.square(32),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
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
                    _desktop
                        ? tr('这天没有安排。右键日期或点「+」新建。', 'No plans for this day. Right-click a date or tap +.')
                        : tr('这天没有安排。长按日期可新建。', 'No plans for this day. Long-press a date to create.'),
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
              items.isEmpty ? tr('当天安排', 'Schedule') : '${tr('当天安排', 'Schedule')} · ${items.length}',
              style: AppText.label.style.copyWith(color: colors.text3),
            ),
          ),
          dayList,
          if (countdowns.isNotEmpty)
            CountdownHomeSection(
              entries: countdowns,
              onOpen: (e, rowCtx) => openItemId(e.id, from: rowCtx),
              onOpenAll: () => setState(() => _view = CalendarViewKind.countdowns),
            ),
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
        color: colors.fill.withValues(alpha: colors.isDark ? 0.30 : 0.45),
        border: Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < weekDayLabels.length; i++)
            Expanded(
              child: Center(
                child: Text(
                  localizedWeekHeaderLabel(i),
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
    String? lunarLabel,
    required DateTime today,
  }) {
    final inMonth = day.month == _focus.month;
    final isToday = sameDay(day, today);
    final isSelected = sameDay(day, _selected);
    final lunar = metrics.showLunar ? lunarLabel : null;
    final weekend = day.weekday >= 6;
    final numberColor = isToday ? colors.onAccent : (inMonth ? (weekend ? colors.text2 : colors.text) : colors.text3);
    final restFill = inMonth
        ? null
        : (colors.isDark ? Colors.black.withValues(alpha: 0.12) : colors.sidebar.withValues(alpha: 0.55));
    return Builder(
      builder: (cellCtx) => _HoverSurface(
        selected: isSelected,
        selectedColor: colors.accentContainer.withValues(alpha: colors.isDark ? 0.55 : 0.7),
        restColor: restFill,
        colors: colors,
        duration: Motion.micro,
        onTap: () => setState(() {
          _selected = day;
          if (!inMonth) _focus = day;
        }),
        onLongPress: () => unawaited(_create(day: day, anchor: cellCtx)),
        onSecondaryTap: () => unawaited(_create(day: day, anchor: cellCtx)),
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
              final needsMoreLine = hidden > 0 || dots.length > fit;
              final shown = asLines ? (needsMoreLine ? (fit - 1).clamp(0, dots.length) : dots.length) : 0;
              final lineMoreCount = asLines ? (hidden + (dots.length - shown)) : 0;
              final compactDotCap = hidden > 0 ? 3 : 4;
              final compactMoreCount = !asLines ? (hidden + (dots.length > compactDotCap ? dots.length - compactDotCap : 0)) : 0;
              // Sub-pixel rounding between the cell border and the lanes must
              // not paint an overflow stripe; the cell clips instead.
              return ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  // OverflowBox loosens width; pin it to the cell width so the
                  // day header can centre its label and park badges at the edge.
                  maxWidth: box.maxWidth,
                  maxHeight: box.maxHeight + 4,
                  child: SizedBox(
                    width: box.maxWidth,
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: metrics.dayLine,
                        width: double.infinity,
                        // The day number + lunar label are centred in the cell
                        // so they line up with the centred weekday header.
                        // Overflow/pin badges sit at the right edge and do not
                        // push the centred group sideways.
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  key: isToday ? const Key('calendarTodayBadge') : null,
                                  // Perfect circle for today: fixed square, no
                                  // horizontal padding that would stretch it.
                                  width: metrics.dayLine - 2,
                                  height: metrics.dayLine - 2,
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
                                  Text(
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
                                ],
                              ],
                            ),
                            if (pin)
                              Positioned(
                                right: 0,
                                top: 0,
                                bottom: 0,
                                child: Center(
                                  child: Icon(Icons.push_pin_rounded, size: 11, color: colors.danger),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (lunar != null && metrics.stacked)
                        SizedBox(
                          height: metrics.lunarLine,
                          child: Center(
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
                      if (asLines && (showDots || lineMoreCount > 0)) ...[
                        for (final o in dots.take(shown))
                          Builder(
                            builder: (itemCtx) => GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => openItemId(o.itemId, from: itemCtx),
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
                          ),
                        if (lineMoreCount > 0)
                          SizedBox(
                            height: lineH,
                            child: Align(
                              alignment: shown == 0 ? Alignment.center : Alignment.centerLeft,
                              child: Padding(
                                padding: EdgeInsets.only(left: shown == 0 ? 0 : 2),
                                child: Text(
                                  '+$lineMoreCount',
                                  key: Key('calendarMore-${formatIsoDate(day)}'),
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  textScaler: TextScaler.noScaling,
                                  style: AppText.caption.style.copyWith(
                                    color: colors.text2,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ] else if (showDots || compactMoreCount > 0)
                        Expanded(
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 3,
                              runSpacing: 2,
                              children: [
                                for (final o in dots.take(compactDotCap))
                                  Container(
                                    width: 5.5,
                                    height: 5.5,
                                    decoration: BoxDecoration(
                                      color: _occurrenceColor(o, colors),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                if (compactMoreCount > 0)
                                  Text(
                                    '+$compactMoreCount',
                                    key: Key('calendarMore-${formatIsoDate(day)}'),
                                    maxLines: 1,
                                    softWrap: false,
                                    textScaler: TextScaler.noScaling,
                                    style: AppText.caption.style.copyWith(
                                      color: colors.text2,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                      height: 1.0,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  ),
                ),
              );
            },
          ),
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
          subtitle: [sp.muted ? tr('已停止续费', 'Not renewing') : tr('订阅中', 'Active sub'), if (sp.subtitle != null) sp.subtitle!].join(' · '),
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
    return SurfaceCard(
      child: Column(
        key: const Key('calendarWeekView'),
        children: [
        _weekHeader(colors),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, day) in days.indexed)
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: i < days.length - 1
                          ? Border(right: BorderSide(color: colors.separator))
                          : null,
                    ),
                    child: Builder(
                      builder: (dayCtx) => _HoverSurface(
                        selected: sameDay(day, _selected),
                        colors: colors,
                        duration: Motion.micro,
                        onTap: () => setState(() {
                          _selected = day;
                          _focus = day;
                        }),
                        onLongPress: () => unawaited(_create(day: day, anchor: dayCtx)),
                        onSecondaryTap: () => unawaited(_create(day: day, anchor: dayCtx)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.s),
                          child: Column(
                            children: [
                              Builder(
                                builder: (_) {
                                  final isToday = sameDay(day, DateTime.now());
                                  return Container(
                                    width: 26,
                                    height: 26,
                                    alignment: Alignment.center,
                                    decoration: isToday
                                        ? BoxDecoration(color: colors.accentFill, shape: BoxShape.circle)
                                        : null,
                                    child: Text(
                                      '${day.day}',
                                      style: AppText.bodyStrong.style.copyWith(
                                        fontSize: 13.5,
                                        height: 1.0,
                                        color: isToday ? colors.onAccent : colors.text,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              if (_showLunar) ...[
                                const SizedBox(height: 2),
                                Text(
                                  lunarCellLabel(day) ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.caption.style.copyWith(color: colors.text3, fontSize: 10.5),
                                ),
                              ],
                              const SizedBox(height: Space.xs),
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
                ),
            ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _year(AppColors colors, Iterable<Item> items) {
    final now = DateTime.now();
    final occ = occurrencesInRange(
      items: items,
      start: DateTime(_focus.year, 1, 1),
      end: DateTime(_focus.year, 12, 31),
      today: now,
    );
    final marked = {for (final o in occ) formatIsoDate(o.date)};
    return GridView.builder(
      key: const Key('calendarYearView'),
      padding: const EdgeInsets.only(bottom: Space.xl),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 296,
        mainAxisExtent: 232,
        crossAxisSpacing: Space.m,
        mainAxisSpacing: Space.m,
      ),
      itemCount: 12,
      itemBuilder: (context, i) {
        final month = DateTime(_focus.year, i + 1, 1);
        final grid = monthGrid(month);
        final isCurrentMonth = month.year == now.year && month.month == now.month;
        final isSelectedMonth = month.year == _selected.year && month.month == _selected.month;
        return SurfaceCard(
          padding: EdgeInsets.zero,
          child: _HoverSurface(
            selected: isSelectedMonth,
            colors: colors,
            duration: Motion.micro,
            borderRadius: BorderRadius.circular(Radii.card),
            onTap: () => setState(() {
              _focus = month;
              _selected = month;
              _view = CalendarViewKind.month;
            }),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.s + 2, Space.m, Space.s + 2),
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      shortMonthLabel(month.month),
                      style: AppText.bodyStrong.style.copyWith(
                        fontSize: 14,
                        color: isCurrentMonth ? colors.accent : colors.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _weekHeader(colors),
                  const SizedBox(height: 2),
                  for (var r = 0; r < 6; r++)
                    Expanded(
                      child: Row(
                        children: [
                          for (var c = 0; c < 7; c++) Expanded(child: _miniDay(colors, grid[r * 7 + c], month, marked, now)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _miniDay(AppColors colors, DateTime day, DateTime month, Set<String> marked, DateTime now) {
    final inMonth = day.month == month.month;
    final has = inMonth && marked.contains(formatIsoDate(day));
    final isToday = inMonth && sameDay(day, now);
    return Center(
      child: Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: isToday
            ? BoxDecoration(color: colors.accentFill, shape: BoxShape.circle)
            : (has
                ? BoxDecoration(color: colors.accent.withValues(alpha: colors.isDark ? 0.16 : 0.10), shape: BoxShape.circle)
                : null),
        child: Text(
          '${day.day}',
          style: TextStyle(
            fontSize: 10.5,
            height: 1.0,
            fontFamily: FontTokens.family,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: !inMonth
                ? colors.text3.withValues(alpha: 0.45)
                : (isToday ? colors.onAccent : (has ? colors.accent : colors.text2)),
            fontWeight: has || isToday ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  String _agendaDayHeading(DateTime day) {
    if (AppI18n.isEn) {
      const weekEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return '${shortMonthLabel(day.month)} ${day.day} · ${weekEn[day.weekday - 1]}';
    }
    const week = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final lunar = _showLunar ? lunarCellLabel(day) : null;
    return '${day.month}月${day.day}日 · ${week[day.weekday - 1]}${lunar == null ? '' : ' · $lunar'}';
  }

  Widget _agenda(AppColors colors, Iterable<Item> items, {required DateTime start, required int days}) {
    final today = dateOnly(DateTime.now());
    final from = dateOnly(start);
    final to = addDays(from, days - 1);
    final occ = occurrencesInRange(items: items, start: from, end: to, today: DateTime.now());
    final groups = <String, List<CalendarOccurrence>>{};
    for (final o in occ) {
      groups.putIfAbsent(formatIsoDate(o.date), () => []).add(o);
    }
    final keys = groups.keys.toList()..sort();
    if (keys.isEmpty) {
      return EmptyState(
        key: const Key('calendarAgenda'),
        icon: AppIcons.calendar(),
        title: tr('近期没有日程安排', 'No upcoming events'),
        message: tr('这段时间没有日程、订阅或带截止日期的任务。', 'No events, subscriptions, or dated tasks in this range.'),
        tint: 'calendar',
      );
    }
    return ListView.builder(
      key: const Key('calendarAgenda'),
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      itemCount: keys.length,
      itemBuilder: (context, i) {
        final key = keys[i];
        final day = parseIsoDate(key)!;
        final isToday = sameDay(day, today);
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Padding(
              padding: const EdgeInsets.only(bottom: Space.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.xs + 2),
                    child: Row(
                      children: [
                        Text(
                          _agendaDayHeading(day),
                          style: AppText.bodyStrong.style.copyWith(
                            fontSize: 13.5,
                            color: isToday ? colors.accent : colors.text2,
                          ),
                        ),
                        if (isToday) ...[
                          const SizedBox(width: Space.s),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: colors.accentFill.withValues(alpha: colors.isDark ? 0.22 : 0.12),
                              borderRadius: BorderRadius.circular(Radii.extraSmall),
                            ),
                            child: Text(
                              tr('今天', 'Today'),
                              style: AppText.caption.style.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.accent,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Text(
                          key,
                          style: AppText.caption.style.copyWith(
                            color: colors.text3,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SurfaceCard(
                    padding: EdgeInsets.zero,
                    child: _dayList(colors, groups[key]!, shrinkWrap: true),
                  ),
                ],
              ),
            ),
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
    if (entries.isEmpty) {
      return EmptyState(
        key: const Key('calendarSubscriptions'),
        icon: AppIcons.calendar(),
        title: tr('还没有订阅记录', 'No subscriptions yet'),
        message: tr(
          '点击「新建 → 会员订阅」，集中跟踪周期续费、下次扣费日与月度开销。',
          'Tap New → Subscription to track recurring renewals, next charge dates, and monthly spend.',
        ),
        tint: 'calendar',
      );
    }
    return ListView(
      key: const Key('calendarSubscriptions'),
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (totals.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.m),
                    child: Text(
                      entries.any((e) {
                        final st = subscriptionStatus(e, today);
                        return st == BillingStatus.active || st == BillingStatus.trial || st == BillingStatus.pending;
                      })
                          ? tr('填入订阅金额后，这里会自动汇总本月应付、月均与年均开销。', 'Add an amount to any active subscription to summarize monthly and yearly spend.')
                          : tr('暂无计入合计的订阅。已暂停、已取消或已到期的订阅不计入。', 'No active subscriptions to total. Paused, cancelled, or expired ones are excluded.'),
                      style: AppText.caption.style.copyWith(color: colors.text2),
                    ),
                  )
                else
                  for (final t in totals) ...[
                    SurfaceCard(
                      padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tr('本月应付 (${t.currency})', 'Due this month (${t.currency})'), style: AppText.caption.style.copyWith(color: colors.text2)),
                                const SizedBox(height: 3),
                                Text(
                                  formatMoney(t.thisMonthDue, t.currency),
                                  style: AppText.title.style.copyWith(
                                    color: colors.text,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(width: 1, height: 32, color: colors.separator),
                          const SizedBox(width: Space.l),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tr('月均开销', 'Monthly avg'), style: AppText.caption.style.copyWith(color: colors.text2)),
                                const SizedBox(height: 3),
                                Text(
                                  formatMoney(t.monthlyAverage, t.currency),
                                  style: AppText.title.style.copyWith(
                                    color: colors.text,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(width: 1, height: 32, color: colors.separator),
                          const SizedBox(width: Space.l),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tr('年均预估', 'Yearly avg'), style: AppText.caption.style.copyWith(color: colors.text2)),
                                const SizedBox(height: 3),
                                Text(
                                  formatMoney(t.yearlyAverage, t.currency),
                                  style: AppText.title.style.copyWith(
                                    color: colors.text2,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.m),
                  ],
                SurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < entries.length; i++) ...[
                        if (i > 0) Divider(height: 1, indent: Space.l, endIndent: Space.l, color: colors.separator),
                        Builder(
                          builder: (rowCtx) {
                            final e = entries[i];
                            final next = subscriptionNextCharge(e, today);
                            final status = subscriptionStatus(e, today);
                            final amount = e.billing?.amount;
                            return InkWell(
                              onTap: () => openItemId(e.id, from: rowCtx),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
                                child: IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Container(
                                        width: 3.5,
                                        margin: const EdgeInsets.symmetric(vertical: 2),
                                        decoration: BoxDecoration(
                                          color: barColor(name: e.color, role: e.role, id: e.id, colors: colors),
                                          borderRadius: BorderRadius.circular(Radii.pill),
                                        ),
                                      ),
                                      const SizedBox(width: Space.m),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              e.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppText.bodyStrong.style.copyWith(color: colors.text),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              [
                                                billingStatusLabel(status),
                                                if (next != null) tr('下次 ${formatIsoDate(next)}', 'Next ${formatIsoDate(next)}'),
                                                billingCycleLabel(e.billing?.cycle ?? BillingCycle.monthly),
                                              ].join(' · '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppText.caption.style.copyWith(color: colors.text2),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: Space.m),
                                      if (amount != null)
                                        Center(
                                          child: Text(
                                            formatMoney(amount, e.billing?.currency ?? 'CNY'),
                                            style: AppText.bodyStrong.style.copyWith(
                                              color: colors.text,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),
                                      if (e.billing?.url != null) ...[
                                        const SizedBox(width: Space.s),
                                        Center(child: Icon(AppIcons.link, size: 15, color: colors.text3)),
                                      ],
                                      const SizedBox(width: Space.xs),
                                      Center(child: AlignedChevron(size: 16, color: colors.text3)),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _createQuickCountdown({BuildContext? anchor}) async {
    final sync = AppScope.maybeOf(context);
    if (sync == null) return;
    final anchorRect = anchor == null ? null : globalRectOf(anchor);
    final today = dateOnly(DateTime.now());
    final selectedDay = dateOnly(_selected);
    final start = selectedDay.isAfter(today) ? selectedDay : addDays(today, 1);
    final item = await sync.createCalendar(
      title: tr('新的倒计时', 'New countdown'),
      role: CalendarRole.countdown,
      payload: <String, dynamic>{
        'start_date': formatIsoDate(start),
        'end_date': formatIsoDate(start),
        'all_day': true,
        'timezone': CalendarEntry.defaultTimezone,
        'reminders': const [0, 1, 7],
        'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
      },
    );
    if (!mounted) return;
    if (widget.onOpenItem != null) {
      widget.onOpenItem!(item, origin: anchorRect);
    } else {
      setState(() {
        _openOrigin = anchorRect;
        _openCalendarId = item.id;
      });
    }
  }

  Widget _countdowns(AppColors colors, Iterable<Item> items) {
    final entries = activeCountdownEntries(items);
    return CountdownFullPage(
      entries: entries,
      onOpen: (e, rowCtx) => openItemId(e.id, from: rowCtx),
      onCreate: AppScope.maybeOf(context) == null
          ? null
          : (btnCtx) => unawaited(_createQuickCountdown(anchor: btnCtx)),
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
      if (compact) {
        return KeyedSubtree(
          key: key,
          child: Padding(
            padding: const EdgeInsets.only(top: Space.m, left: Space.xs, right: Space.xs),
            child: Text(
              tr('无安排', 'Free'),
              textAlign: TextAlign.center,
              style: AppText.caption.style.copyWith(color: colors.text3.withValues(alpha: 0.7)),
            ),
          ),
        );
      }
      return KeyedSubtree(
        key: key,
        child: Padding(
          padding: const EdgeInsets.only(top: Space.s),
          child: Text(
            _desktop
                ? tr('这一天还没有日程或任务。右键或点击「新建」。', 'No events or tasks on this day. Right-click or tap New.')
                : tr('这一天还没有日程或任务。长按日期可新建。', 'No events or tasks on this day. Long-press to create.'),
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
        final subtitleParts = o.isTask
            ? <String>[
                if (!o.allDay && o.startTime != null && o.startTime!.isNotEmpty) o.startTime!,
                tr('任务', 'Task'),
              ]
            : <String>[
                if (o.allDay) tr('全天', 'All day') else if (o.startTime != null && o.startTime!.isNotEmpty) o.startTime!,
                if (o.subtitle != null && o.subtitle!.isNotEmpty) o.subtitle!,
              ];
        final row = Builder(
          builder: (rowCtx) => _EventRow(
            height: compact ? Sizes.compact + 8 : _hit,
            leading: o.isTask
                ? Icon(AppIcons.tasks(), color: color, size: compact ? 14 : 16)
                : _ColorStripe(color: color),
            title: o.title,
            subtitle: subtitleParts.join(' · '),
            compact: compact,
            onTap: () => openItemId(o.itemId, from: rowCtx),
          ),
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
        child: DecoratedBox(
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
          padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.xs),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (leading is _ColorStripe)
                  SizedBox(
                    width: 18,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7.25, vertical: 2),
                      child: leading,
                    ),
                  )
                else
                  SizedBox(width: 18, child: Center(child: leading)),
                const SizedBox(width: Space.s),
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
                if (trailing != null) Center(child: trailing!),
              ],
            ),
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

/// Rounded colour bar that dynamically stretches to match its row's height.
class _ColorStripe extends StatelessWidget {
  const _ColorStripe({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 3.5,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.pill)),
    );
  }
}

class _MonthSnapshot {
  const _MonthSnapshot({
    required this.grid,
    required this.spans,
    required this.placed,
    required this.segments,
    required this.byDay,
    required this.dotsByDay,
    required this.lunarLabels,
  });

  final List<DateTime> grid;
  final List<BarSpan> spans;
  final List<PlacedSpan> placed;
  final List<RowSegment> segments;
  final Map<String, List<CalendarOccurrence>> byDay;
  final Map<String, List<CalendarOccurrence>> dotsByDay;
  final List<String?> lunarLabels;
}
