import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../calendar/dates.dart';
import '../calendar/model.dart';
import '../calendar/notifications.dart';
import '../calendar/scheduler.dart';
import '../editor/page_editor.dart';
import '../l10n/strings.dart';
import '../platform/desktop.dart';
import '../platform/share_receive.dart';
import '../platform/support.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/actions.dart';
import '../tasks/lists.dart';
import '../tasks/model.dart';
import '../update/updater.dart';
import '../widgets/back_scope.dart';
import '../widgets/file_drop.dart';
import '../widgets/ui.dart';
import '../widgets/user_avatar.dart';
import '../widgets/wallpaper.dart';
import 'studio_primitives.dart';
import 'studio_theme.dart';
import 'views/studio_calendar_view.dart';
import 'views/studio_files_view.dart';
import 'views/studio_notes_view.dart';
import 'views/studio_schedule_editor.dart';
import 'views/studio_settings_view.dart';
import 'views/studio_tasks_view.dart';
import 'views/studio_today_view.dart';
import 'views/studio_trash_view.dart';

enum StudioSpace { today, notes, tasks, calendar, files, trash, settings }

enum _OverlayKind { note, task, schedule }

class _OverlayEntry {
  _OverlayEntry({required this.kind, required this.itemId}) : key = GlobalKey();
  final _OverlayKind kind;
  final String itemId;
  final GlobalKey key;
}

/// Clean-Sheet Release-Grade Workspace Shell modeled directly on shipping
/// top-chart apps (Linear, Things 3, Apple Notes, Notion Calendar):
/// - Desktop (>= 960px): Quiet 224px <-> 60px collapsible monochrome sidebar +
///   zero duplicate global top bar + Master-Detail workspaces.
/// - Tablet (640-959px): Compact 60px monochrome icon rail.
/// - Mobile (< 640px): Crisp 50px top bar + native 4-tab frosted bottom bar
///   (今天 / 笔记 / 待办 / 日历; opaque matte on Windows) + full-screen editors.
class StudioWorkspaceShell extends StatefulWidget {
  const StudioWorkspaceShell({super.key});

  @override
  State<StudioWorkspaceShell> createState() => _StudioWorkspaceShellState();
}

class _StudioWorkspaceShellState extends State<StudioWorkspaceShell> with WidgetsBindingObserver {
  StudioSpace _space = StudioSpace.today;
  bool _sidebarCollapsed = false;
  final _overlays = <_OverlayEntry>[];
  final _notesKey = GlobalKey<StudioNotesViewState>();
  final _tasksKey = GlobalKey<StudioTasksViewState>();
  final _trashKey = GlobalKey<StudioTrashViewState>();
  final _exit = BackExitController();
  SyncController? _sync;
  bool _autoUpdateTriggered = false;
  bool _remindersBound = false;
  int _lastUnreadCount = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ShareReceiver.incoming.addListener(_onShare);
    UpdateService.instance.addListener(_onUpdateChanged);
  }

  void _onUpdateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initReminders() async {
    if (_remindersBound) return;
    _remindersBound = true;
    final sink = await createPlatformNotificationSink(
      onTap: (itemId) {
        calendarReminders.openFromNotification(itemId);
        if (mounted) _drainPendingNotificationOpen();
      },
    );
    if (sink != null) calendarReminders.attachSink(sink);
    _rescheduleReminders();
    _drainPendingNotificationOpen();
  }

  void _rescheduleReminders() {
    final sync = _sync;
    if (sync == null) return;
    if (sync.appSettings.notificationsEnabled) {
      unawaited(calendarReminders.reschedule(sync.items.values));
    } else {
      unawaited(calendarReminders.sink.cancelAll());
    }
  }

  void _drainPendingNotificationOpen() {
    final sync = _sync;
    if (sync == null || !mounted) return;
    final openId = calendarReminders.takePendingOpen();
    if (openId == null) return;
    final item = sync.items[openId];
    if (item == null || item.lifecycle != Lifecycle.active) return;
    _openAnyItem(item);
  }

  void _updateDesktopUnread() {
    final sync = _sync;
    if (sync == null || !isDesktop || inFlutterTest) return;
    var unread = 0;
    for (final item in sync.items.values) {
      if (item.lifecycle != Lifecycle.active) continue;
      if (item.type == 'block' || item.type == 'profile' || isTemplate(item)) continue;
      if (sync.itemAppearsUnread(item)) unread++;
    }
    if (unread != _lastUnreadCount) {
      _lastUnreadCount = unread;
      unawaited(DesktopShell.instance.updateUnread(unread));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sync = AppScope.maybeOf(context);
    if (sync != _sync) {
      _sync?.removeListener(_onSync);
      _sync = sync;
      _sync?.addListener(_onSync);
      if (sync != null && !_autoUpdateTriggered) {
        _autoUpdateTriggered = true;
        UpdateService.instance.maybeAutoCheck(
          serverUrl: sync.session?.serverUrl,
          enabled: sync.appSettings.autoUpdateCheck,
        );
      }
      if (sync != null) {
        unawaited(_initReminders());
        _updateDesktopUnread();
      }
      _onShare();
    }
  }

  @override
  void dispose() {
    UpdateService.instance.removeListener(_onUpdateChanged);
    ShareReceiver.incoming.removeListener(_onShare);
    _sync?.removeListener(_onSync);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sync?.onAppResumed();
      _rescheduleReminders();
      _drainPendingNotificationOpen();
    }
  }

  void _onShare() {
    final payload = ShareReceiver.incoming.value;
    final sync = _sync;
    if (payload == null || sync == null) return;
    consumeShared(ShareReceiver.incoming);
    unawaited(
      saveShared(sync, payload).then((count) {
        if (!mounted || count <= 0) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.t('已保存 $count 项分享内容', 'Saved $count shared item(s)'))),
        );
      }),
    );
  }

  void _onSync() {
    if (!mounted) return;
    _rescheduleReminders();
    _updateDesktopUnread();
    final sync = _sync;
    if (sync != null && _overlays.isNotEmpty) {
      final before = _overlays.length;
      _overlays.removeWhere((e) {
        final it = sync.items[e.itemId];
        return it == null || it.lifecycle != Lifecycle.active;
      });
      if (_overlays.length != before) {
        setState(() {});
        return;
      }
    }
    setState(() {});
  }

  Future<void> _flushTopOverlay() async {
    if (_overlays.isNotEmpty) {
      final st = _overlays.last.key.currentState;
      if (st is PageEditorState) await st.flush();
      if (st is StudioTaskInspectorState) await st.flush();
      if (st is StudioScheduleEditorState) await st.flush();
    }
    await _notesKey.currentState?.flushEditor();
  }

  void _popOverlay([String? expectedId]) {
    if (!mounted || _overlays.isEmpty) return;
    setState(() {
      if (expectedId != null) {
        final idx = _overlays.lastIndexWhere((e) => e.itemId == expectedId);
        if (idx >= 0) {
          _overlays.removeAt(idx);
          return;
        }
      }
      if (_overlays.isNotEmpty) _overlays.removeLast();
    });
  }

  Future<void> _selectSpace(StudioSpace next) async {
    await _flushTopOverlay();
    if (!mounted) return;
    setState(() {
      _overlays.clear();
      _space = next;
    });
  }

  Future<void> _pushOverlay(_OverlayKind kind, String itemId, {bool push = false}) async {
    await _flushTopOverlay();
    if (!mounted) return;
    setState(() {
      if (!push) {
        _overlays.clear();
      } else {
        _overlays.removeWhere((e) => e.kind == kind && e.itemId == itemId);
      }
      _overlays.add(_OverlayEntry(kind: kind, itemId: itemId));
    });
  }

  void _openNote(Item item, {bool forceOverlay = false, bool push = false}) {
    final isSplitDesktop = MediaQuery.sizeOf(context).width >= StudioTokens.splitDetailBreak;
    if (!forceOverlay && isSplitDesktop && !push) {
      unawaited(_selectSpace(StudioSpace.notes).then((_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _notesKey.currentState?.selectItem(item);
        });
      }));
      return;
    }
    unawaited(_pushOverlay(_OverlayKind.note, item.id, push: push));
  }

  void _openTaskOverlay(Item item) => unawaited(_pushOverlay(_OverlayKind.task, item.id));

  void _openCalendarItem(Item item) {
    if (TaskRecord.isTaskItem(item)) {
      _openTaskOverlay(item);
    } else {
      unawaited(_pushOverlay(_OverlayKind.schedule, item.id));
    }
  }

  void _openAnyItem(Item item) {
    if (TaskRecord.isTaskItem(item)) {
      final isSplitDesktop = MediaQuery.sizeOf(context).width >= StudioTokens.splitDetailBreak;
      if (isSplitDesktop) {
        unawaited(_selectSpace(StudioSpace.tasks).then((_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _tasksKey.currentState?.selectTask(item);
          });
        }));
      } else {
        _openTaskOverlay(item);
      }
    } else if (isCalendarType(item.type)) {
      _openCalendarItem(item);
    } else if (item.isFile) {
      unawaited(_selectSpace(StudioSpace.files));
    } else {
      _openNote(item);
    }
  }

  Future<void> _createNote() async {
    final sync = _sync;
    if (sync == null) return;
    final item = await sync.createNote(title: context.t('无标题笔记', 'Untitled'));
    if (!mounted) return;
    _openNote(item);
  }

  Future<void> _createTask() async {
    final sync = _sync;
    if (sync == null) return;
    final title = await showStudioTextPrompt(
      context: context,
      title: context.t('新建待办', 'New Task'),
      hint: context.t('输入任务标题…', 'Task title…'),
      confirmLabel: context.t('创建', 'Create'),
    );
    if (title == null || !mounted) return;
    final item = await sync.createTask(title: title);
    if (!mounted) return;
    _openAnyItem(item);
  }

  Future<void> _createEvent([CalendarRole role = CalendarRole.event]) async {
    final sync = _sync;
    if (sync == null) return;
    final today = dateOnly(DateTime.now());
    final start = role == CalendarRole.countdown ? addDays(today, 1) : today;
    final title = switch (role) {
      CalendarRole.event => context.t('新的日程', 'New Event'),
      CalendarRole.countdown => context.t('新的倒计时', 'New Countdown'),
      CalendarRole.important => context.t('新的重要日期', 'New Milestone'),
      CalendarRole.subscription => context.t('新的周期订阅', 'New Subscription'),
    };
    final payload = <String, dynamic>{
      'start_date': formatIsoDate(start),
      if (role != CalendarRole.subscription) 'end_date': formatIsoDate(start),
      'all_day': true,
      'timezone': CalendarEntry.defaultTimezone,
      'reminders': const [0, 1, 7],
      if (role == CalendarRole.countdown) 'count': const CountInfo(enabled: true, mode: CountMode.countdown).toJson(),
      if (role == CalendarRole.subscription)
        'billing': const BillingInfo(cycle: BillingCycle.monthly, currency: 'CNY').toJson(),
    };
    final item = await sync.createCalendar(title: title, role: role, payload: payload);
    if (mounted) _openCalendarItem(item);
  }

  Future<void> _uploadFile() async {
    final sync = _sync;
    if (sync == null) return;
    final msg = await sync.pickAndUploadFiles();
    if (msg != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _openCommandPalette() async {
    final sync = _sync;
    if (sync == null) return;
    await showStudioCommandPalette(
      context: context,
      sync: sync,
      onOpenItem: _openAnyItem,
      onNewNote: () => unawaited(_createNote()),
      onNewTask: () => unawaited(_createTask()),
      onNewEvent: () => unawaited(_createEvent()),
      onUploadFile: () => unawaited(_uploadFile()),
    );
  }

  Future<void> _openMobileCreateMenu() async {
    final p = StudioPalette.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.elevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sheetAction(ctx, p, CupertinoIcons.doc_text, ctx.t('新建笔记', 'New note'), () {
                Navigator.pop(ctx);
                unawaited(_createNote());
              }),
              _sheetAction(ctx, p, CupertinoIcons.checkmark_circle, ctx.t('新建待办', 'New task'), () {
                Navigator.pop(ctx);
                unawaited(_createTask());
              }),
              _sheetAction(ctx, p, CupertinoIcons.calendar_badge_plus, ctx.t('新建日程', 'New event'), () {
                Navigator.pop(ctx);
                unawaited(_createEvent(CalendarRole.event));
              }),
              _sheetAction(ctx, p, CupertinoIcons.timer, ctx.t('新建倒计时', 'New countdown'), () {
                Navigator.pop(ctx);
                unawaited(_createEvent(CalendarRole.countdown));
              }),
              _sheetAction(ctx, p, CupertinoIcons.cloud_upload, ctx.t('上传文件', 'Upload file'), () {
                Navigator.pop(ctx);
                unawaited(_uploadFile());
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMobileMoreSheet() async {
    final p = StudioPalette.of(context);
    final sync = _sync;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.elevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sync != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 6, 10),
                  child: Row(
                    children: [
                      UserAvatar(
                        username: sync.session?.username,
                        avatarBytes: sync.userAvatarBytes,
                        avatarColorHex: sync.userAvatarColor,
                        size: 32,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          sync.session?.username ?? 'SyncNotes',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink),
                        ),
                      ),
                      StudioSyncBadge(sync: sync),
                    ],
                  ),
                ),
              Divider(height: 1, color: p.divider),
              const SizedBox(height: 6),
              _sheetAction(ctx, p, CupertinoIcons.folder, ctx.t('文件与加密传输', 'Files & Transfers'), () {
                Navigator.pop(ctx);
                unawaited(_selectSpace(StudioSpace.files));
              }, active: _space == StudioSpace.files),
              _sheetAction(ctx, p, CupertinoIcons.trash, ctx.t('回收站', 'Trash'), () {
                Navigator.pop(ctx);
                unawaited(_selectSpace(StudioSpace.trash));
              }, active: _space == StudioSpace.trash),
              _sheetAction(ctx, p, CupertinoIcons.gear, ctx.t('设置与外观', 'Settings & Style'), () {
                Navigator.pop(ctx);
                unawaited(_selectSpace(StudioSpace.settings));
              }, active: _space == StudioSpace.settings),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetAction(
    BuildContext context,
    StudioPalette p,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool active = false,
  }) {
    return Material(
      color: active ? p.selected : Colors.transparent,
      borderRadius: BorderRadius.circular(p.controlRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 18, color: active ? p.accent : p.ink2),
              const SizedBox(width: 12),
              OpticalText(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? p.accent : p.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _handleBack() async {
    if (_overlays.isNotEmpty) {
      final topId = _overlays.last.itemId;
      await _flushTopOverlay();
      _popOverlay(topId);
      return true;
    }
    if (_space == StudioSpace.notes && (_notesKey.currentState?.handleBack() ?? false)) return true;
    if (_space == StudioSpace.trash && (_trashKey.currentState?.handleBack() ?? false)) return true;
    if (_space != StudioSpace.today) {
      setState(() => _space = StudioSpace.today);
      return true;
    }
    return false;
  }

  Future<void> _onBackPressed(bool didPop) async {
    if (didPop) return;
    if (_overlays.isNotEmpty || _space != StudioSpace.today) {
      await _handleBack();
      return;
    }
    if (_exit.shouldExit()) {
      await leaveApp();
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.t('再按一次退出', 'Press back again to exit'))));
  }

  bool _isTypingText() {
    final focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx == null) return false;
    if (focusCtx.widget is EditableText) return true;
    return focusCtx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  String _spaceTitle(BuildContext context, StudioSpace space) => switch (space) {
    StudioSpace.today => context.t('今天', 'Today'),
    StudioSpace.notes => context.t('笔记', 'Notes'),
    StudioSpace.tasks => context.t('待办', 'Tasks'),
    StudioSpace.calendar => context.t('日历', 'Calendar'),
    StudioSpace.files => context.t('文件', 'Files'),
    StudioSpace.trash => context.t('回收站', 'Trash'),
    StudioSpace.settings => context.t('设置', 'Settings'),
  };

  Widget? _buildActiveOverlay() {
    final sync = _sync;
    if (sync == null || _overlays.isEmpty) return null;
    final top = _overlays.last;
    final item = sync.items[top.itemId];
    if (item == null || item.lifecycle != Lifecycle.active) return null;
    return switch (top.kind) {
      _OverlayKind.note => PageEditor(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popOverlay(top.itemId),
        onOpenPage: (child) => _openNote(child, forceOverlay: true, push: true),
        onQuickSwitch: () => unawaited(_openCommandPalette()),
      ),
      _OverlayKind.task => StudioTaskInspector(
        key: top.key,
        sync: sync,
        item: item,
        fullScreen: true,
        onClose: () => _popOverlay(top.itemId),
      ),
      _OverlayKind.schedule => StudioScheduleEditor(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popOverlay(top.itemId),
      ),
    };
  }

  Widget _buildActiveSpace() {
    return switch (_space) {
      StudioSpace.today => StudioTodayView(
        onOpenNote: (item) => _openNote(item),
        onOpenCalendarItem: _openCalendarItem,
        onGoNotes: () => unawaited(_selectSpace(StudioSpace.notes)),
        onGoTasks: () => unawaited(_selectSpace(StudioSpace.tasks)),
        onGoCalendar: () => unawaited(_selectSpace(StudioSpace.calendar)),
        onOpenTaskMobile: _openTaskOverlay,
      ),
      StudioSpace.notes => StudioNotesView(
        key: _notesKey,
        onOpenNoteMobile: (item) => _openNote(item, forceOverlay: true),
        onOpenSearch: () => unawaited(_openCommandPalette()),
      ),
      StudioSpace.tasks => StudioTasksView(
        key: _tasksKey,
        onOpenTaskMobile: _openTaskOverlay,
      ),
      StudioSpace.calendar => StudioCalendarView(
        onOpenCalendarItem: _openCalendarItem,
      ),
      StudioSpace.files => const StudioFilesView(),
      StudioSpace.trash => StudioTrashView(key: _trashKey),
      StudioSpace.settings => const StudioSettingsView(),
    };
  }

  Widget _buildStatusBanner(BuildContext context, StudioPalette p) {
    final sync = _sync;
    final up = UpdateService.instance;
    if (sync != null && sync.pinChallenge != null) {
      return _banner(
        p,
        danger: true,
        message: context.t('服务器安全指纹已变化，请确认后再继续同步。', 'Server fingerprint changed. Review before syncing.'),
        actionLabel: context.t('信任并重连', 'Trust & reconnect'),
        onAction: sync.acceptNewPin,
      );
    }
    if (sync != null && sync.authExpired) {
      return _banner(
        p,
        danger: true,
        message: context.t('登录凭据已失效，请重新登录。', 'Session expired. Please sign in again.'),
        actionLabel: context.t('重新登录', 'Sign in'),
        onAction: sync.logout,
      );
    }
    if (up.phase == UpdatePhase.available && up.available != null) {
      return _banner(
        p,
        message: context.t('发现新版本 v${up.available!.version}', 'Update v${up.available!.version} available'),
        actionLabel: context.t('立即更新', 'Update'),
        onAction: () => unawaited(up.applyUpdate()),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _banner(
    StudioPalette p, {
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
    bool danger = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: danger ? p.dangerSoft : p.accentSoft,
        border: Border(bottom: BorderSide(color: p.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: danger ? p.danger : p.accent),
            ),
          ),
          const SizedBox(width: 8),
          StudioButton(
            variant: danger ? StudioBtnVariant.danger : StudioBtnVariant.primary,
            height: 26,
            label: actionLabel,
            onPressed: onAction,
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, StudioPalette p, {required bool collapsed}) {
    final sync = _sync;
    final now = DateTime.now();
    final byTaskId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final openTaskCount = selectTasks(byId: byTaskId, list: SmartList.incomplete, now: now).length;
    final todayDueCount = selectTasks(byId: byTaskId, list: SmartList.today, now: now).length +
        selectTasks(byId: byTaskId, list: SmartList.overdue, now: now).length;
    final width = collapsed ? StudioTokens.sidebarCompact : StudioTokens.sidebarExpanded;

    return AnimatedContainer(
      key: const Key('studioSidebar'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      decoration: BoxDecoration(
        color: p.sidebar,
        border: Border(right: BorderSide(color: p.divider)),
      ),
      child: SafeArea(
        right: false,
        child: ClipRect(
          child: LayoutBuilder(
            builder: (context, box) {
              final compactView = box.maxWidth < 165;
              Widget navRow({
                required StudioSpace space,
                required IconData icon,
                required IconData activeIcon,
                required String label,
                int badge = 0,
              }) {
                final active = _space == space && _overlays.isEmpty;
                final row = Material(
                  color: active ? p.selected : Colors.transparent,
                  borderRadius: BorderRadius.circular(p.controlRadius),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: Key('studioNav-${space.name}'),
                    hoverColor: p.hover,
                    onTap: () => unawaited(_selectSpace(space)),
                    child: SizedBox(
                      height: 34,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: compactView ? 0 : 10),
                        child: compactView
                            ? Center(child: Icon(active ? activeIcon : icon, size: 17, color: active ? p.accent : p.ink2))
                            : Row(
                                children: [
                                  Icon(active ? activeIcon : icon, size: 16, color: active ? p.accent : p.ink2),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OpticalText(
                                      label,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                        color: active ? p.ink : p.ink2,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                  if (badge > 0)
                                    OpticalText(
                                      '$badge',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                        color: active ? p.accent : p.ink3,
                                        fontFeatures: StudioTokens.tabular,
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ),
                  ),
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: compactView ? Tooltip(message: label, child: row) : row,
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top workspace header + collapse toggle
                  SizedBox(
                    height: StudioTokens.headerHeight,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: compactView ? 10 : 14),
                      child: Row(
                        children: [
                          if (!compactView) ...[
                            Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: p.accent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Icon(CupertinoIcons.doc_text_fill, size: 12, color: p.onAccent),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OpticalText(
                                'SyncNotes',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ] else
                            const Spacer(),
                          if (StudioTokens.isDesktop(context))
                            StudioIconButton(
                              key: const Key('studioSidebarToggle'),
                              icon: CupertinoIcons.sidebar_left,
                              size: 28,
                              iconSize: 15,
                              tooltip: collapsed ? context.t('展开侧边栏', 'Expand sidebar') : context.t('收起侧边栏', 'Collapse sidebar'),
                              onPressed: () => setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                            )
                          else if (compactView)
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: p.accent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Icon(CupertinoIcons.doc_text_fill, size: 12.5, color: p.onAccent),
                            ),
                          if (compactView) const Spacer(),
                        ],
                      ),
                    ),
                  ),
                  // Compact Command Palette search trigger
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                    child: Material(
                      color: p.fill,
                      borderRadius: BorderRadius.circular(p.controlRadius),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const Key('studioSearchBtn'),
                        hoverColor: p.hover,
                        onTap: () => unawaited(_openCommandPalette()),
                        child: SizedBox(
                          height: 30,
                          child: compactView
                              ? Center(child: Icon(CupertinoIcons.search, size: 14, color: p.ink2))
                              : Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 9),
                                  child: Row(
                                    children: [
                                      Icon(CupertinoIcons.search, size: 13.5, color: p.ink3),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: OpticalText(
                                          context.t('搜索', 'Search'),
                                          style: TextStyle(fontSize: 12.5, color: p.ink3),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: p.canvas,
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Text(
                                          '⌘K',
                                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: p.ink3),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                  // Primary workspaces
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [
                        navRow(
                          space: StudioSpace.today,
                          icon: CupertinoIcons.sun_max,
                          activeIcon: CupertinoIcons.sun_max_fill,
                          label: context.t('今天', 'Today'),
                          badge: todayDueCount,
                        ),
                        navRow(
                          space: StudioSpace.notes,
                          icon: CupertinoIcons.doc_text,
                          activeIcon: CupertinoIcons.doc_text_fill,
                          label: context.t('笔记', 'Notes'),
                        ),
                        navRow(
                          space: StudioSpace.tasks,
                          icon: CupertinoIcons.checkmark_circle,
                          activeIcon: CupertinoIcons.checkmark_circle_fill,
                          label: context.t('待办', 'Tasks'),
                          badge: openTaskCount,
                        ),
                        navRow(
                          space: StudioSpace.calendar,
                          icon: CupertinoIcons.calendar,
                          activeIcon: CupertinoIcons.calendar,
                          label: context.t('日历', 'Calendar'),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                          child: Divider(height: 1, color: p.divider),
                        ),
                        navRow(
                          space: StudioSpace.files,
                          icon: CupertinoIcons.folder,
                          activeIcon: CupertinoIcons.folder_fill,
                          label: context.t('文件', 'Files'),
                        ),
                        navRow(
                          space: StudioSpace.trash,
                          icon: CupertinoIcons.trash,
                          activeIcon: CupertinoIcons.trash_fill,
                          label: context.t('回收站', 'Trash'),
                        ),
                        navRow(
                          space: StudioSpace.settings,
                          icon: CupertinoIcons.gear,
                          activeIcon: CupertinoIcons.gear_solid,
                          label: context.t('设置', 'Settings'),
                        ),
                      ],
                    ),
                  ),
                  // Quiet account & sync footer
                  if (sync != null)
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: compactView ? 8 : 12, vertical: 10),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: p.divider))),
                      child: compactView
                          ? Center(child: StudioSyncBadge(sync: sync, iconOnly: true))
                          : Row(
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => unawaited(_selectSpace(StudioSpace.settings)),
                                  child: UserAvatar(
                                    username: sync.session?.username,
                                    avatarBytes: sync.userAvatarBytes,
                                    avatarColorHex: sync.userAvatarColor,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    sync.session?.username ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: p.ink2),
                                  ),
                                ),
                                StudioSyncBadge(sync: sync),
                              ],
                            ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMobileShell(BuildContext context, StudioPalette p, Widget? overlay) {
    final sync = _sync;
    if (overlay != null) {
      return Scaffold(
        backgroundColor: p.canvas,
        body: SafeArea(child: overlay),
      );
    }

    const tabs = <(StudioSpace, IconData, IconData, String)>[
      (StudioSpace.today, CupertinoIcons.sun_max, CupertinoIcons.sun_max_fill, '今天'),
      (StudioSpace.notes, CupertinoIcons.doc_text, CupertinoIcons.doc_text_fill, '笔记'),
      (StudioSpace.tasks, CupertinoIcons.checkmark_circle, CupertinoIcons.checkmark_circle_fill, '待办'),
      (StudioSpace.calendar, CupertinoIcons.calendar, CupertinoIcons.calendar, '日历'),
    ];
    final enLabels = const ['Today', 'Notes', 'Tasks', 'Calendar'];

    return Scaffold(
      backgroundColor: p.canvas,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean 50px mobile header (zero duplicate page titles!)
          Container(
            decoration: BoxDecoration(
              color: p.canvas,
              border: Border(bottom: BorderSide(color: p.divider)),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: StudioTokens.mobileBarHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      StudioIconButton(
                        key: const Key('studioMobileMoreBtn'),
                        icon: CupertinoIcons.line_horizontal_3,
                        size: 34,
                        iconSize: 18,
                        tooltip: context.t('更多与设置', 'More & Settings'),
                        onPressed: () => unawaited(_openMobileMoreSheet()),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: OpticalText(
                          _spaceTitle(context, _space),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (sync != null) StudioSyncBadge(sync: sync, iconOnly: true),
                      StudioIconButton(
                        key: const Key('studioMobileSearchBtn'),
                        icon: CupertinoIcons.search,
                        size: 34,
                        iconSize: 17,
                        tooltip: context.t('搜索', 'Search'),
                        onPressed: () => unawaited(_openCommandPalette()),
                      ),
                      const SizedBox(width: 2),
                      StudioIconButton(
                        key: const Key('studioMobileCreateBtn'),
                        icon: CupertinoIcons.plus,
                        active: true,
                        size: 34,
                        iconSize: 17,
                        tooltip: context.t('新建', 'Create'),
                        onPressed: () => unawaited(_openMobileCreateMenu()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _buildStatusBanner(context, p),
          Expanded(child: _buildActiveSpace()),
        ],
      ),
      bottomNavigationBar: StudioFrost(
        key: const Key('studioMobileTabBar'),
        color: p.sidebar,
        border: Border(top: BorderSide(color: p.divider)),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: StudioTokens.mobileTabHeight,
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                    child: () {
                      final (space, icon, activeIcon, zhLabel) = tabs[i];
                      final active = _space == space;
                      final label = AppI18n.isEn ? enLabels[i] : zhLabel;
                      return InkWell(
                        key: Key('studioTab-${space.name}'),
                        onTap: () => unawaited(_selectSpace(space)),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(active ? activeIcon : icon, size: 20, color: active ? p.accent : p.ink3),
                            const SizedBox(height: 3),
                            OpticalText(
                              label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                color: active ? p.accent : p.ink3,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      );
                    }(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final sync = _sync;
    final compact = StudioTokens.isCompact(context);
    final tablet = StudioTokens.isTablet(context);
    final overlay = _buildActiveOverlay();

    final Widget body;
    if (compact) {
      body = _buildMobileShell(context, p, overlay);
    } else {
      final collapsed = tablet ? true : _sidebarCollapsed;
      body = Scaffold(
        backgroundColor: p.canvas,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildSidebar(context, p, collapsed: collapsed),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildStatusBanner(context, p),
                  Expanded(child: overlay ?? _buildActiveSpace()),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final wrapped = FileDropZone(
      sync: sync,
      child: WallpaperLayer(
        path: sync?.appSettings.wallpaperPath,
        color: p.canvas,
        child: body,
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => unawaited(_onBackPressed(didPop)),
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => unawaited(_openCommandPalette()),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => unawaited(_openCommandPalette()),
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_isTypingText()) unawaited(_handleBack());
          },
        },
        child: Focus(
          key: const Key('studioWorkspaceShell'),
          autofocus: true,
          child: wrapped,
        ),
      ),
    );
  }
}
