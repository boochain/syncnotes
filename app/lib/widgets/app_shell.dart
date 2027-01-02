import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app.dart';
import '../calendar/notifications.dart';
import '../calendar/scheduler.dart';
import '../editor/page_editor.dart';
import '../editor/page_tree.dart';
import '../editor/quick_switch.dart';
import '../l10n/strings.dart';
import '../pages/calendar_editor.dart';
import '../pages/calendar_page.dart';
import '../pages/inbox_actions.dart';
import '../pages/inbox_page.dart';
import '../pages/overview_page.dart';
import '../pages/settings_page.dart';
import '../pages/task_editor.dart';
import '../pages/tasks_page.dart';
import '../pages/transfers_page.dart';
import '../pages/trash_page.dart';
import '../platform/desktop.dart';
import '../platform/share_receive.dart';
import '../platform/support.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../sync/transfers.dart';
import '../tasks/actions.dart';
import '../tasks/model.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../update/updater.dart';
import 'back_scope.dart';
import 'destination.dart';
import 'file_drop.dart';
import 'item_card.dart';
import 'page_motion.dart';
import 'shell_shortcuts.dart';
import 'sidebar.dart';
import 'sync_status.dart';
import 'ui.dart';
import 'user_avatar.dart';
import 'wallpaper.dart';

/// Navigation host for inbox, tasks, calendar, transfers, trash and settings,
/// plus the v0.8.5 live bottom TransferStrip and 120Hz interactive phone drawer.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final PhoneStatusController _phoneStatus = PhoneStatusController();

  ShellDestination _dest = ShellDestination.inbox;
  bool _collapsed = false;
  bool _wide = false;
  bool _sidebarMoving = false;
  bool _drawerOpen = false;
  late final AnimationController _drawer;
  final BackExitController _exit = BackExitController();
  final GlobalKey<InboxPageState> _inbox = GlobalKey<InboxPageState>();
  final GlobalKey<TasksPageState> _tasks = GlobalKey<TasksPageState>();
  final GlobalKey<CalendarPageState> _calendar = GlobalKey<CalendarPageState>();
  final GlobalKey<TrashPageState> _trash = GlobalKey<TrashPageState>();
  final GlobalKey<SettingsPageState> _settings = GlobalKey<SettingsPageState>();
  CalendarViewKind? _initialCalendarView;
  SmartList? _initialTaskList;
  final Set<String> _expandedPages = {};
  final List<_EditorEntry> _editorStack = [];
  Rect? _editorOrigin;
  GlobalKey<PageEditorState>? _activePageKey;
  GlobalKey<CalendarEditorState>? _activeCalendarKey;
  GlobalKey<TaskEditorState>? _activeTaskKey;
  SyncController? _sync;
  String? _lastReminderSig;
  int _lastUnreadCount = -1;

  ShellDestination get destination => _dest;
  bool get sidebarCollapsed => _collapsed;
  String? get _activePageId =>
      _editorStack.isNotEmpty && _editorStack.last.kind == _EditorKind.page ? _editorStack.last.itemId : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ShareReceiver.incoming.addListener(_onShare);
    DesktopShell.instance.expanded.addListener(_onWindowMode);
    _drawer = AnimationController(vsync: this, duration: Motion.dialogEnter)
      ..addListener(() {
        final open = _drawer.value > 0.01;
        if (open != _drawerOpen) setState(() => _drawerOpen = open);
      })
      ..addStatusListener((status) {
        final moving = status == AnimationStatus.forward || status == AnimationStatus.reverse;
        if (moving != _sidebarMoving) setState(() => _sidebarMoving = moving);
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sync = AppScope.maybeOf(context);
    if (sync != _sync) {
      _sync?.removeListener(_onSync);
      _sync = sync;
      _sync?.addListener(_onSync);
      unawaited(_rescheduleReminders());
      if (sync != null) {
        UpdateService.instance.maybeAutoCheck(
          serverUrl: sync.session?.serverUrl,
          enabled: sync.appSettings.autoUpdateCheck,
        );
      }
    }
  }

  @override
  void dispose() {
    _sync?.removeListener(_onSync);
    ShareReceiver.incoming.removeListener(_onShare);
    DesktopShell.instance.expanded.removeListener(_onWindowMode);
    WidgetsBinding.instance.removeObserver(this);
    _phoneStatus.dispose();
    _drawer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sync?.onAppResumed();
      unawaited(_rescheduleReminders(force: true));
    }
  }

  void _onSync() {
    final sync = _sync;
    if (sync != null && _editorStack.isNotEmpty) {
      final stale = _editorStack.any((e) {
        final it = sync.items[e.itemId];
        return it == null || it.lifecycle != Lifecycle.active;
      });
      if (stale && mounted) {
        setState(() {
          _editorStack.removeWhere((e) {
            final it = sync.items[e.itemId];
            return it == null || it.lifecycle != Lifecycle.active;
          });
          if (_editorStack.isNotEmpty) {
            _assignFreshEditorKey(_editorStack.last);
          }
        });
      }
    }
    unawaited(_rescheduleReminders());
    _updateTrayUnread();
  }

  void _onWindowMode() {
    if (mounted) setState(() {});
  }

  void _updateTrayUnread() {
    if (!isDesktop || inFlutterTest) return;
    final sync = _sync;
    if (sync == null) {
      if (_lastUnreadCount != 0) {
        _lastUnreadCount = 0;
        unawaited(DesktopShell.instance.updateUnread(0));
      }
      return;
    }
    final unread = sync.items.values
        .where((item) => item.lifecycle == Lifecycle.active && sync.itemAppearsUnread(item))
        .length;
    if (unread != _lastUnreadCount) {
      _lastUnreadCount = unread;
      unawaited(DesktopShell.instance.updateUnread(unread));
    }
  }

  void _onShare() {
    final payload = ShareReceiver.incoming.value;
    if (payload == null) return;
    final sync = _sync ?? AppScope.maybeOf(context);
    if (sync == null) return;
    consumeShared(ShareReceiver.incoming);
    unawaited(_importShare(sync, payload));
  }

  Future<void> _importShare(SyncController sync, SharedPayload payload) async {
    final count = await saveShared(sync, payload);
    if (!mounted || count == 0) return;
    select(ShellDestination.inbox);
    final files = payload.files.isNotEmpty;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          files
              ? tr('已保存分享的内容，文件正在排队上传。', 'Saved shared items; files queued for upload.')
              : tr('已保存分享的内容', 'Saved shared content'),
        ),
      ),
    );
  }

  String _reminderSignature(SyncController sync) {
    final buf = StringBuffer(sync.appSettings.notificationsEnabled ? '1:' : '0:');
    final keys = <String>[];
    for (final item in sync.items.values) {
      if (item.lifecycle != Lifecycle.active) continue;
      if (isCalendarType(item.type) || TaskRecord.isTaskItem(item)) {
        keys.add('${item.id}@${item.revision}@${item.updatedAt}');
      }
    }
    keys.sort();
    for (final k in keys) {
      buf.write(k);
      buf.write(';');
    }
    return buf.toString();
  }

  Future<void> _rescheduleReminders({bool force = false}) async {
    final sync = _sync;
    if (sync == null) return;
    final sig = _reminderSignature(sync);
    if (!force && sig == _lastReminderSig) return;
    _lastReminderSig = sig;
    final platform = await createPlatformNotificationSink(onTap: calendarReminders.openFromNotification);
    if (platform != null) calendarReminders.attachSink(platform);
    if (!(sync.appSettings.notificationsEnabled)) {
      await calendarReminders.sink.cancelAll();
      calendarReminders.plan = const [];
    } else {
      await calendarReminders.reschedule(sync.items.values);
    }
    final open = calendarReminders.takePendingOpen();
    if (open != null && mounted) _openFromReminder(open);
  }

  void _manualReconnect() {
    final sync = _sync ?? AppScope.maybeOf(context);
    if (sync == null || !sync.signedIn) return;
    if (sync.pinChallenge != null) {
      select(ShellDestination.settings);
      return;
    }
    if (sync.authExpired) {
      unawaited(sync.logout());
      return;
    }
    unawaited(sync.reconnect(manual: true));
  }

  void _openFromReminder(String id) {
    final item = _sync?.items[id];
    if (item == null) return;
    if (isCalendarType(item.type)) {
      _openCalendarItem(item);
    } else if (TaskRecord.isTaskItem(item)) {
      _openTaskItem(item);
    }
  }

  void _flushActiveEditor() {
    if (_editorStack.isEmpty) return;
    switch (_editorStack.last.kind) {
      case _EditorKind.page:
        unawaited(_activePageKey?.currentState?.flush());
      case _EditorKind.calendar:
        unawaited(_activeCalendarKey?.currentState?.flush());
      case _EditorKind.task:
        unawaited(_activeTaskKey?.currentState?.flush());
    }
  }

  void _assignFreshEditorKey(_EditorEntry entry) {
    switch (entry.kind) {
      case _EditorKind.page:
        _activePageKey = GlobalKey<PageEditorState>(debugLabel: 'page-${entry.itemId}');
      case _EditorKind.calendar:
        _activeCalendarKey = GlobalKey<CalendarEditorState>(debugLabel: 'cal-${entry.itemId}');
      case _EditorKind.task:
        _activeTaskKey = GlobalKey<TaskEditorState>(debugLabel: 'task-${entry.itemId}');
    }
  }

  void _openEditor(_EditorEntry entry, {bool push = false, Rect? origin}) {
    if (_editorStack.isNotEmpty &&
        _editorStack.last.kind == entry.kind &&
        _editorStack.last.itemId == entry.itemId) {
      if (!_wide) _closeDrawer();
      return;
    }
    _flushActiveEditor();
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    _assignFreshEditorKey(entry);
    setState(() {
      if (push) {
        _editorStack.add(entry);
        _editorOrigin = null;
      } else {
        _editorStack
          ..clear()
          ..add(entry);
        _editorOrigin = origin;
      }
    });
    _exit.reset();
    if (!_wide) _closeDrawer();
  }

  void _openPageItem(Item item, {bool push = false, Rect? origin}) {
    if (!item.isNoteLike) return;
    _openEditor(_EditorEntry(_EditorKind.page, item.id), push: push, origin: origin);
  }

  void _openCalendarItem(Item item, {bool push = false, Rect? origin}) {
    if (TaskRecord.isTaskItem(item)) {
      _openTaskItem(item, push: push, origin: origin);
      return;
    }
    if (!isCalendarType(item.type)) return;
    _openEditor(_EditorEntry(_EditorKind.calendar, item.id), push: push, origin: origin);
  }

  void _openTaskItem(Item item, {bool push = false, Rect? origin}) {
    if (!TaskRecord.isTaskItem(item)) return;
    _openEditor(_EditorEntry(_EditorKind.task, item.id), push: push, origin: origin);
  }

  void _popTopEditor() {
    if (_editorStack.isEmpty) return;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() {
      _editorStack.removeLast();
      if (_editorStack.isNotEmpty) {
        _assignFreshEditorKey(_editorStack.last);
      }
    });
    unawaited(_rescheduleReminders());
  }

  void select(ShellDestination dest) {
    final hadEditor = _editorStack.isNotEmpty;
    if (dest == _dest && _wide && !hadEditor) return;
    if (hadEditor) _flushActiveEditor();
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    OpenOrigin.last = null;
    setState(() {
      _dest = dest;
      _editorStack.clear();
    });
    if (hadEditor) unawaited(_rescheduleReminders());
    _exit.reset();
    if (!_wide) _closeDrawer();
  }

  void openCalendarView(CalendarViewKind view, {bool focusToday = false}) {
    _initialCalendarView = view;
    select(ShellDestination.calendar);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _calendar.currentState?.setView(view, focusToday: focusToday);
    });
  }

  void openTasksList(SmartList list) {
    _initialTaskList = list;
    select(ShellDestination.tasks);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tasks.currentState?.setList(list);
    });
  }

  void _closeDrawer() {
    if (_drawer.value == 0 && _drawer.status == AnimationStatus.dismissed) {
      return;
    }
    setState(() => _sidebarMoving = true);
    _drawer
        .animateBack(
          0.0,
          duration: Motion.of(context, Motion.dialogExit),
          curve: MotionCurves.emphasizedAccelerate,
        )
        .whenComplete(() {
          if (mounted) setState(() => _sidebarMoving = false);
        });
  }

  void _openDrawer() {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() => _sidebarMoving = true);
    _drawer
        .animateTo(
          1.0,
          duration: Motion.of(context, Motion.dialogEnter),
          curve: MotionCurves.emphasizedDecelerate,
        )
        .whenComplete(() {
          if (mounted) setState(() => _sidebarMoving = false);
        });
  }

  void _onDrawerDragUpdate(DragUpdateDetails d, double drawerWidth) {
    if (drawerWidth <= 0) return;
    if (_drawer.value == 0 && d.delta.dx > 0) {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    }
    if (!_sidebarMoving) setState(() => _sidebarMoving = true);
    _drawer.value = (_drawer.value + d.delta.dx / drawerWidth).clamp(0.0, 1.0);
  }

  void _onDrawerDragEnd(DragEndDetails d) {
    final vx = d.primaryVelocity ?? 0;
    final open = vx > 360 || (vx >= -360 && _drawer.value > 0.45);
    _drawer.fling(velocity: open ? math.max(1.8, vx / 500) : math.min(-1.8, vx / 500)).whenComplete(() {
      if (mounted) setState(() => _sidebarMoving = false);
    });
  }

  void toggleSidebar() {
    if (!_wide) {
      if (_drawer.value < 0.5) {
        _openDrawer();
      } else {
        _closeDrawer();
      }
      return;
    }
    setState(() {
      _sidebarMoving = true;
      _collapsed = !_collapsed;
    });
    Future<void>.delayed(Motion.sidebar, () {
      if (mounted) setState(() => _sidebarMoving = false);
    });
  }

  bool stepUp() {
    if (!_wide && _drawer.value > 0) {
      _closeDrawer();
      return true;
    }
    if (_editorStack.isNotEmpty) {
      final top = _editorStack.last;
      if (_editorStack.length > 1) {
        _flushActiveEditor();
        _popTopEditor();
        return true;
      }
      switch (top.kind) {
        case _EditorKind.page:
          final ed = _activePageKey?.currentState;
          if (ed != null) {
            unawaited(ed.close());
          } else {
            _popTopEditor();
          }
        case _EditorKind.calendar:
          final ed = _activeCalendarKey?.currentState;
          if (ed != null) {
            unawaited(ed.close());
          } else {
            _popTopEditor();
          }
        case _EditorKind.task:
          final ed = _activeTaskKey?.currentState;
          if (ed != null) {
            unawaited(ed.close());
          } else {
            _popTopEditor();
          }
      }
      return true;
    }
    if (_dest == ShellDestination.inbox && (_inbox.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_dest == ShellDestination.tasks && (_tasks.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_dest == ShellDestination.calendar && (_calendar.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_dest == ShellDestination.trash && (_trash.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_dest == ShellDestination.settings && (_settings.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_dest != ShellDestination.inbox) {
      select(ShellDestination.inbox);
      return true;
    }
    return false;
  }

  void closeCurrentPage() {
    stepUp();
  }

  Future<void> _onBack(bool didPop, Object? result) async {
    if (didPop) return;
    if (stepUp()) return;
    if (_exit.shouldExit()) {
      await leaveApp();
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(context.t('再按一次退出', 'Press back again to exit'))),
    );
  }

  Future<void> _quickSwitch() async {
    final sync = _sync ?? AppScope.maybeOf(context);
    if (sync == null) return;
    final currentId = _editorStack.isEmpty ? null : _editorStack.last.itemId;
    final picked = await showQuickSwitchDialog(context: context, items: sync.items, currentId: currentId);
    if (picked == null || !mounted) return;
    if (TaskRecord.isTaskItem(picked)) {
      _openTaskItem(picked);
    } else if (isCalendarType(picked.type)) {
      _openCalendarItem(picked);
    } else {
      _openPageItem(picked);
    }
  }

  void _openTaskFromInbox(Item item) => _openTaskItem(item, origin: OpenOrigin.take());

  void _openCalendar(Item item) => _openCalendarItem(item, origin: OpenOrigin.take());

  void _openSourcePage(Item page) => _openPageItem(page, push: _editorStack.isNotEmpty);

  void _openPageFromTree(Item item) => _openPageItem(item);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final wide = width >= kWideBreakpoint;
    if (wide != _wide) {
      _wide = wide;
      if (wide) {
        _drawer.value = 0;
      }
    }
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final windowExpanded = DesktopShell.instance.expanded.value;
    final wallpaperPath = sync?.appSettings.wallpaperPath;
    final wallpaper = wallpaperPath != null;
    final drawerWidth = math.min(304.0, width - 56.0);

    final sidebar = AppSidebar(
      selected: _dest,
      onSelect: select,
      collapsed: wide && _collapsed,
      onToggleCollapsed: toggleSidebar,
      enableBlur: !_sidebarMoving,
      wide: wide,
      pages: sync == null ? const [] : buildPageTree(sync.items, expanded: _expandedPages),
      activePageId: _activePageId,
      expandedPageIds: _expandedPages,
      onOpenPage: _openPageFromTree,
      onTogglePageExpand: (id) => setState(() {
        if (!_expandedPages.add(id)) _expandedPages.remove(id);
      }),
      onQuickSwitch: _quickSwitch,
      onCreatePage: sync == null ? null : _createPage,
      overdueCount: sync == null ? 0 : overdueCount(sync.items),
      inboxUnread: sync == null ? 0 : _unreadCount(sync),
      username: sync?.session?.username,
      avatarBytes: sync?.userAvatarBytes,
      avatarColorHex: sync?.userAvatarColor,
      onAvatarTap: sync == null ? null : () => unawaited(showAvatarPickerDialog(context, sync)),
      statusLabel: sync == null ? context.t('本地预览', 'Local preview') : syncStatusLabel(sync.status),
      statusColor: sync == null ? null : syncStatusColor(sync.status, colors),
      isOffline: sync != null && sync.signedIn && sync.status == SyncStatus.offline,
      isSyncing: sync != null && (sync.status == SyncStatus.connecting || sync.status == SyncStatus.syncing),
      onReconnect: sync == null || !sync.signedIn ? null : _manualReconnect,
      onToggleTheme: _toggleTheme,
      overWallpaper: wallpaper,
      windowExpanded: isDesktop ? windowExpanded : null,
      onToggleWindow: isDesktop ? () => unawaited(DesktopShell.instance.toggleExpanded()) : null,
    );

    final contentColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sync != null && sync.signedIn)
          _ConnectionBanner(
            sync: sync,
            onReconnect: _manualReconnect,
            onOpenSettings: () => select(ShellDestination.settings),
          ),
        Expanded(
          child: SharedAxisSwitcher(
            slide: false,
            child: KeyedSubtree(key: ValueKey(_dest), child: _page(_dest)),
          ),
        ),
        _HotUpdateStrip(onOpenSettings: () => select(ShellDestination.settings)),
        if (sync != null && _dest != ShellDestination.transfers)
          _TransferStrip(sync: sync, onOpenTransfers: () => select(ShellDestination.transfers)),
      ],
    );

    final drawer = AnimatedBuilder(
      animation: _drawer,
      builder: (context, _) {
        if (_drawer.value == 0) return const SizedBox.shrink();
        // Keep _drawer.value 1:1 with finger drag; tap open/close applies
        // official easing via _drawer.animateTo.
        final progress = _drawer.value;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: (d) => _onDrawerDragUpdate(d, drawerWidth),
          onHorizontalDragEnd: _onDrawerDragEnd,
          child: Stack(
            children: [
              GestureDetector(
                onTap: _closeDrawer,
                child: ColoredBox(
                  color: colors.scrim.withValues(alpha: colors.scrim.a * progress),
                  child: const SizedBox.expand(),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: Offset(-drawerWidth * (1 - progress), 0),
                  child: Material(
                    elevation: 0,
                    color: colors.sidebar,
                    child: ClipRect(
                      key: const Key('drawerClip'),
                      child: SizedBox(
                        width: drawerWidth,
                        height: size.height,
                        child: sidebar,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    final activeEditor = _buildActiveEditor(sync);

    final body = wide
        ? Row(
            children: [
              AnimatedContainer(
                duration: Motion.of(context, Motion.sidebar),
                curve: MotionCurves.emphasized,
                width: _collapsed ? Sizes.sidebarCollapsedWidth : Sizes.sidebarWidth,
                clipBehavior: Clip.hardEdge,
                decoration: const BoxDecoration(),
                child: sidebar,
              ),
              Expanded(
                child: ColoredBox(
                  color: wallpaper ? Colors.transparent : colors.canvas,
                  child: OpenFromOrigin(
                    open: activeEditor != null,
                    origin: _editorOrigin,
                    background: contentColumn,
                    foreground: activeEditor,
                  ),
                ),
              ),
            ],
          )
        : OpenFromOrigin(
            open: activeEditor != null,
            origin: _editorOrigin,
            background: SafeArea(
              child: Stack(
                children: [
                  ExcludeSemantics(
                    excluding: _drawerOpen,
                    child: FocusScope(
                      canRequestFocus: !_drawerOpen,
                      child: AbsorbPointer(
                        absorbing: _drawerOpen,
                        child: ColoredBox(
                          color: wallpaper ? Colors.transparent : colors.canvas,
                          child: Column(
                            children: [
                              _narrowBar(colors, sync),
                              Expanded(
                                child: FrostPauseScope(
                                  paused: _drawerOpen,
                                  child: ShellStatusScope(notifier: _phoneStatus, child: contentColumn),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Thin left-bezel pull zone for 120Hz interactive drawer open
                  // without competing with ItemCard horizontal swipe-to-complete.
                  Positioned(
                    left: 0,
                    top: Metrics.mobile.appBar,
                    bottom: 0,
                    width: 14,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragUpdate: (d) => _onDrawerDragUpdate(d, drawerWidth),
                      onHorizontalDragEnd: _onDrawerDragEnd,
                    ),
                  ),
                  drawer,
                ],
              ),
            ),
            foreground: activeEditor,
          );

    final baseTheme = Theme.of(context);
    final sidebarWidth = _collapsed ? Sizes.sidebarCollapsedWidth : Sizes.sidebarWidth;
    final hasInboxComposer = _dest == ShellDestination.inbox && _editorStack.isEmpty;
    final snackBottom = hasInboxComposer ? 76.0 : 16.0;
    final snackInsets = wide
        ? _desktopSnackBarInsets(width, sidebarWidth, bottom: snackBottom)
        : EdgeInsets.fromLTRB(16, 0, 16, snackBottom);

    return CallbackShortcuts(
      bindings: shellShortcutBindings(
        toggleSidebar: toggleSidebar,
        quickSwitch: _quickSwitch,
        closeCurrentPage: closeCurrentPage,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: _onBack,
        child: FileDropZone(
          sync: sync,
          child: Theme(
            data: baseTheme.copyWith(
              snackBarTheme: baseTheme.snackBarTheme.copyWith(insetPadding: snackInsets),
            ),
            child: Scaffold(
              backgroundColor: wallpaper ? colors.sidebar : colors.canvas,
              body: WallpaperLayer(
                path: wallpaperPath,
                color: wallpaper ? colors.sidebar : colors.canvas,
                child: wallpaper ? _BaseWash(child: body) : body,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static EdgeInsets _desktopSnackBarInsets(
    double totalWidth,
    double sidebarWidth, {
    double bottom = 16,
  }) {
    final contentWidth = math.max(0.0, totalWidth - sidebarWidth);
    final toastWidth = math.min(420.0, math.max(240.0, contentWidth - 32.0));
    final sidePad = math.max(16.0, (contentWidth - toastWidth) / 2);
    return EdgeInsets.fromLTRB(sidebarWidth + sidePad, 0, sidePad, bottom);
  }

  Widget _narrowBar(AppColors colors, SyncController? sync) {
    final overWall = WallpaperScope.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: overWall ? Colors.transparent : colors.background,
        border: Border(bottom: BorderSide(color: colors.separator)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: Metrics.mobile.appBar),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              key: const Key('narrowTitle'),
              padding: const EdgeInsets.symmetric(horizontal: 64),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: ValueListenableBuilder<Widget?>(
                      valueListenable: _phoneStatus,
                      builder: (context, status, _) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _dest.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TypeStyle(16, 22, FontWeight.w600).style.copyWith(color: colors.text),
                          ),
                          if (status != null) ...[
                            const SizedBox(height: 1),
                            DefaultTextStyle.merge(
                              style: AppText.caption.style.copyWith(color: colors.text2),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              child: status,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: Space.s),
                child: IconButton(
                  key: const Key('openDrawer'),
                  iconSize: 24,
                  tooltip: context.t('打开菜单', 'Open menu'),
                  icon: Icon(AppIcons.menu, color: colors.text),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(40),
                    fixedSize: const Size.square(40),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: toggleSidebar,
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: Space.s),
                child: IconButton(
                  key: const Key('narrowSearch'),
                  iconSize: 24,
                  tooltip: context.t('搜索', 'Search'),
                  icon: Icon(AppIcons.search, color: colors.text),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(40),
                    fixedSize: const Size.square(40),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: _quickSwitch,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _unreadCount(SyncController sync) => sync.items.values
      .where(
        (item) =>
            item.lifecycle == Lifecycle.active &&
            !isCalendarType(item.type) &&
            item.type != 'block' &&
            item.type != 'profile' &&
            sync.itemAppearsUnread(item),
      )
      .length;

  void _toggleTheme() {
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    if (app == null) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    app.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> _createPage() async {
    final sync = _sync ?? AppScope.maybeOf(context);
    if (sync == null) return;
    if (!_wide) _closeDrawer();
    final name = await promptText(
      context: context,
      title: context.t('新建页面', 'New page'),
      label: context.t('标题', 'Title'),
      fieldKey: const Key('noteTitleField'),
      submitKey: const Key('noteCreateSubmit'),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final item = await sync.createNote(title: name);
    if (mounted) _openPageItem(item);
  }

  Widget? _buildActiveEditor(SyncController? sync) {
    if (sync == null || _editorStack.isEmpty) return null;
    final entry = _editorStack.last;
    final item = sync.items[entry.itemId];
    if (item == null || item.lifecycle != Lifecycle.active) return null;
    return switch (entry.kind) {
      _EditorKind.page => PageEditor(
        key: _activePageKey ??= GlobalKey<PageEditorState>(debugLabel: 'page-${entry.itemId}'),
        sync: sync,
        item: item,
        onClose: _popTopEditor,
        onOpenPage: (page) => _openPageItem(page, push: true),
        onQuickSwitch: _quickSwitch,
      ),
      _EditorKind.calendar => CalendarEditor(
        key: _activeCalendarKey ??= GlobalKey<CalendarEditorState>(debugLabel: 'cal-${entry.itemId}'),
        sync: sync,
        item: item,
        onClose: _popTopEditor,
      ),
      _EditorKind.task => TaskEditor(
        key: _activeTaskKey ??= GlobalKey<TaskEditorState>(debugLabel: 'task-${entry.itemId}'),
        sync: sync,
        item: item,
        onClose: _popTopEditor,
        onOpenTask: (task) => _openTaskItem(task, push: true),
        onOpenSource: _openSourcePage,
      ),
    };
  }

  Widget _page(ShellDestination dest) => switch (dest) {
    ShellDestination.overview => OverviewPage(
      onOpenCalendarView: openCalendarView,
      onOpenTasksList: openTasksList,
      onOpenInbox: () => select(ShellDestination.inbox),
      onOpenPage: _openPageItem,
      onOpenTask: _openTaskItem,
      onOpenCalendar: _openCalendarItem,
    ),
    ShellDestination.inbox => InboxPage(
      key: _inbox,
      onOpenPage: _openPageItem,
      onOpenTask: _openTaskFromInbox,
      onOpenCalendar: _openCalendar,
      onQuickSwitch: _quickSwitch,
    ),
    ShellDestination.tasks => TasksPage(
      key: _tasks,
      initialList: _initialTaskList,
      onOpenTask: _openTaskItem,
      onOpenSourcePage: _openSourcePage,
    ),
    ShellDestination.calendar => CalendarPage(
      key: _calendar,
      initialView: _initialCalendarView,
      onOpenItem: _openCalendarItem,
    ),
    ShellDestination.settings => SettingsPage(key: _settings),
    ShellDestination.trash => TrashPage(key: _trash),
    ShellDestination.transfers => const TransfersPage(),
  };
}

enum _EditorKind { page, calendar, task }

class _EditorEntry {
  const _EditorEntry(this.kind, this.itemId);
  final _EditorKind kind;
  final String itemId;
}

/// Actionable top strip shown whenever the signed-in client is offline,
/// awaiting a server public-key pin confirmation, or has an expired login.
class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({
    required this.sync,
    required this.onReconnect,
    required this.onOpenSettings,
  });

  final SyncController sync;
  final VoidCallback onReconnect;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final show = sync.pinChallenge != null || sync.authExpired || sync.status == SyncStatus.offline;
    if (!show) return const SizedBox.shrink();
    final colors = AppColors.ofContext(context);
    final isPin = sync.pinChallenge != null;
    final isAuth = sync.authExpired;
    final tone = isPin || isAuth ? colors.danger : colors.warning;
    final pending = sync.outbox.length;
    final delaySec = sync.nextReconnectDelay?.inSeconds;
    final String message;
    final String actionLabel;
    final VoidCallback action;
    if (isPin) {
      message = context.t(
        '服务器公钥已变更，已暂停同步保护数据',
        'Server public key changed; sync paused',
      );
      actionLabel = context.t('前往确认', 'Review');
      action = onOpenSettings;
    } else if (isAuth) {
      message = context.t(
        '登录状态已过期，请重新登录以继续同步',
        'Session expired; sign in again to sync',
      );
      actionLabel = context.t('重新登录', 'Sign in');
      action = () => unawaited(sync.logout());
    } else {
      final parts = <String>[
        context.t('与服务器断开连接', 'Disconnected from server'),
        if (delaySec != null && delaySec > 0)
          context.t('$delaySec 秒后自动重连', 'Auto-retrying in ${delaySec}s'),
        if (pending > 0)
          context.t('待同步 $pending 项', '$pending pending'),
      ];
      message = parts.join(' · ');
      actionLabel = context.t('立即重连', 'Reconnect');
      action = onReconnect;
    }
    return Material(
      key: const Key('shellConnectionBanner'),
      color: tone.withValues(alpha: colors.isDark ? 0.16 : 0.10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tone.withValues(alpha: 0.28))),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
          child: Row(
            children: [
              Icon(
                isPin || isAuth ? AppIcons.shieldAlert : AppIcons.sync,
                size: 16,
                color: tone,
              ),
              const SizedBox(width: Space.s),
              Expanded(
                child: Text(
                  message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.style.copyWith(
                    color: colors.text,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: Space.s),
              TextButton(
                key: const Key('shellReconnectButton'),
                onPressed: action,
                style: TextButton.styleFrom(
                  foregroundColor: isPin || isAuth ? colors.danger : colors.accent,
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: Space.s),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(actionLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// v0.8.5-inspired live file transfer strip docked at the bottom of the shell
/// whenever uploads/downloads are running or need attention.
class _TransferStrip extends StatelessWidget {
  const _TransferStrip({required this.sync, required this.onOpenTransfers});

  final SyncController sync;
  final VoidCallback onOpenTransfers;

  @override
  Widget build(BuildContext context) {
    final active = sync.transfers.jobs.where((j) => j.phase != TransferPhase.done).toList();
    if (active.isEmpty) return const SizedBox.shrink();
    final colors = AppColors.ofContext(context);
    final job = active.firstWhere((j) => j.phase == TransferPhase.active, orElse: () => active.first);
    final isError = job.phase == TransferPhase.error;
    final rate = formatRate(job.bytesPerSecond);
    final eta = formatEta(job.etaSeconds);
    final status = switch (job.phase) {
      TransferPhase.active => [
        '${(job.fraction * 100).round()}%',
        if (rate.isNotEmpty) rate,
        if (eta.isNotEmpty) eta,
      ].join(' · '),
      TransferPhase.queued => context.t('排队中 (${active.length})', 'Queued (${active.length})'),
      TransferPhase.error => context.t('传输失败 · 点按查看', 'Failed · Tap to view'),
      TransferPhase.done => '',
    };
    return Material(
      key: const Key('shellTransferStrip'),
      color: colors.elevated,
      child: InkWell(
        onTap: onOpenTransfers,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.separator)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs + 2),
            child: Row(
              children: [
                Icon(
                  job.direction == TransferDirection.upload ? AppIcons.upload : AppIcons.download,
                  size: 16,
                  color: isError ? colors.danger : colors.accentFill,
                ),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text(
                    active.length > 1
                        ? context.t('${job.name} 等 ${active.length} 项', '${job.name} +${active.length - 1} more')
                        : job.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.style.copyWith(color: colors.text, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: Space.m),
                SizedBox(
                  width: 88,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.pill),
                    child: LinearProgressIndicator(
                      minHeight: 3.5,
                      value: job.total == 0 && job.phase == TransferPhase.active ? null : job.fraction,
                      color: isError ? colors.danger : colors.accentFill,
                    ),
                  ),
                ),
                const SizedBox(width: Space.s),
                Text(
                  status,
                  style: AppText.caption.style.copyWith(color: isError ? colors.danger : colors.text2),
                ),
                const SizedBox(width: Space.xs),
                if (job.phase == TransferPhase.active || job.phase == TransferPhase.queued)
                  IconButton(
                    key: const Key('shellTransferStripCancel'),
                    tooltip: context.t('取消此传输', 'Cancel transfer'),
                    iconSize: 15,
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                    padding: EdgeInsets.zero,
                    onPressed: () => sync.cancelTransfer(job.id),
                    icon: Icon(Icons.close_rounded, color: colors.text3),
                  )
                else
                  Icon(AppIcons.chevronRight, size: 15, color: colors.text3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BaseWash extends StatelessWidget {
  const _BaseWash({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final tint = colors.isDark ? Colors.black : colors.sidebar;
    final alpha = frostAlphaFor(
      tint: tint,
      text: colors.text2,
      dark: colors.isDark,
      tone: WallpaperScope.toneOf(context),
      floor: colors.isDark ? 0.30 : 0.18,
    );
    return ColoredBox(
      color: tint.withValues(alpha: alpha),
      child: child,
    );
  }
}

class _HotUpdateStrip extends StatelessWidget {
  const _HotUpdateStrip({required this.onOpenSettings});
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final updater = UpdateService.instance;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final target = updater.available;
        if (target == null || updater.bannerDismissed) {
          return const SizedBox.shrink();
        }
        final colors = AppColors.ofContext(context);
        final downloading = updater.phase == UpdatePhase.downloading;
        return Material(
          key: const Key('shellHotUpdateStrip'),
          color: colors.accentContainer,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.separator)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.l,
                vertical: Space.xs + 2,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.system_update_alt_rounded,
                    size: 16,
                    color: colors.accent,
                  ),
                  const SizedBox(width: Space.s),
                  Expanded(
                    child: Text(
                      downloading
                          ? context.t(
                              '正在下载热更新 v${target.version}（${(updater.progress * 100).round()}%）',
                              'Downloading update v${target.version} (${(updater.progress * 100).round()}%)',
                            )
                          : context.t(
                              '发现新版本 v${target.version}，可一键热更新',
                              'New version v${target.version} is ready to install',
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(
                        color: colors.onAccentContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('shellHotUpdateApply'),
                    onPressed: downloading
                        ? onOpenSettings
                        : () async {
                            final res = await updater.applyUpdate();
                            if (!context.mounted) return;
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              SnackBar(content: Text(res.message)),
                            );
                          },
                    child: Text(
                      downloading
                          ? context.t('查看进度', 'Details')
                          : context.t('立即热更新', 'Update now'),
                    ),
                  ),
                  IconButton(
                    tooltip: context.t('稍后提醒', 'Dismiss'),
                    iconSize: 16,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    padding: EdgeInsets.zero,
                    onPressed: updater.dismissBanner,
                    icon: Icon(Icons.close_rounded, color: colors.text2),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
