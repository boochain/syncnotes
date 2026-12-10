import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../app.dart';
import '../platform/desktop.dart';
import '../platform/share_receive.dart';
import '../platform/support.dart';
import '../editor/page_tree.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
import '../pages/calendar_page.dart';
import '../pages/inbox_page.dart';
import '../pages/settings_page.dart';
import '../pages/tasks_page.dart';
import '../tasks/actions.dart';
import '../tasks/model.dart';
import '../pages/transfers_page.dart';
import '../pages/trash_page.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import 'wallpaper.dart';
import '../theme/motion.dart';
import '../theme/typography.dart';
import '../calendar/notifications.dart';
import '../calendar/scheduler.dart';
import '../sync/inbox.dart';
import '../theme/tokens.dart';
import 'ui.dart';
import 'back_scope.dart';
import 'file_drop.dart';
import 'destination.dart';
import 'page_motion.dart';
import 'sidebar.dart';
import 'sync_status.dart';
import 'shell_shortcuts.dart';

/// Navigation host for inbox (notes / messages / files), tasks and calendar,
/// plus settings, trash and transfers.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Status line the current page header publishes as the phone bar subtitle.
  final ValueNotifier<Widget?> _phoneStatus = ValueNotifier<Widget?>(null);

  ShellDestination _dest = ShellDestination.inbox;
  bool _collapsed = false;
  bool _wide = false;
  bool _sidebarMoving = false;
  late final AnimationController _drawer;
  final BackExitController _exit = BackExitController();
  final GlobalKey<InboxPageState> _inbox = GlobalKey<InboxPageState>();
  final GlobalKey<TasksPageState> _tasks = GlobalKey<TasksPageState>();
  final GlobalKey<CalendarPageState> _calendar = GlobalKey<CalendarPageState>();
  final GlobalKey<TrashPageState> _trash = GlobalKey<TrashPageState>();
  final GlobalKey<SettingsPageState> _settings = GlobalKey<SettingsPageState>();
  final Set<String> _expandedPages = {};
  SyncController? _sync;

  ShellDestination get destination => _dest;
  bool get sidebarCollapsed => _collapsed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ShareReceiver.incoming.addListener(_onShare);
    DesktopShell.instance.expanded.addListener(_onWindowMode);
    _drawer = AnimationController(vsync: this, duration: Motion.dialogEnter)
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
    }
  }

  @override
  void dispose() {
    _sync?.removeListener(_onSync);
    ShareReceiver.incoming.removeListener(_onShare);
    DesktopShell.instance.expanded.removeListener(_onWindowMode);
    WidgetsBinding.instance.removeObserver(this);
    _drawer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_rescheduleReminders());
  }

  void _onSync() {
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
      unawaited(DesktopShell.instance.updateUnread(0));
      return;
    }
    final unread = sync.items.values
        .where((item) => item.lifecycle == Lifecycle.active && sync.itemAppearsUnread(item))
        .length;
    unawaited(DesktopShell.instance.updateUnread(unread));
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(files ? '已保存分享的内容，文件正在排队上传。' : '已保存分享的内容')));
  }

  Future<void> _rescheduleReminders() async {
    if (_sync == null) return;
    final platform = await createPlatformNotificationSink(onTap: calendarReminders.openFromNotification);
    if (platform != null) calendarReminders.attachSink(platform);
    if (!(_sync!.appSettings.notificationsEnabled)) {
      await calendarReminders.sink.cancelAll();
      calendarReminders.plan = const [];
    } else {
      await calendarReminders.reschedule(_sync!.items.values);
    }
    final open = calendarReminders.takePendingOpen();
    if (open != null && mounted) _openFromReminder(open);
  }

  void _openFromReminder(String id) {
    final item = _sync?.items[id];
    if (item == null) return;
    if (isCalendarType(item.type)) {
      _openCalendar(item);
    } else if (TaskRecord.isTaskItem(item)) {
      _openTaskFromInbox(item);
    }
  }

  void select(ShellDestination dest) {
    if (dest == _dest && _wide) return;
    setState(() => _dest = dest);
    _exit.reset();
    if (!_wide) _closeDrawer();
  }

  void _closeDrawer() {
    if (_drawer.value == 0 && _drawer.status == AnimationStatus.dismissed) {
      return;
    }
    setState(() => _sidebarMoving = true);
    _drawer.reverse().whenComplete(() {
      if (mounted) setState(() => _sidebarMoving = false);
    });
  }

  void _openDrawer() {
    setState(() => _sidebarMoving = true);
    _drawer.forward().whenComplete(() {
      if (mounted) setState(() => _sidebarMoving = false);
    });
  }

  void toggleSidebar() {
    if (!_wide) {
      if (_drawer.isDismissed) {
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

  /// Steps up one level (drawer, editor, or section). Returns false at the inbox root.
  /// Used by hierarchical / predictive back and by Ctrl+W (which never exits the process).
  bool stepUp() {
    if (!_wide && _drawer.value > 0) {
      _drawer.reverse();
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

  /// Ctrl+W closes the current page. At the inbox root it does nothing (does not hide or quit).
  void closeCurrentPage() {
    stepUp();
  }

  Future<void> _onBack(bool didPop, Object? result) async {
    if (didPop) return;
    if (stepUp()) return;
    // Root of the inbox: keep canPop false so a single predictive-back swipe cannot
    // leave the process. Only a confirmed double-back (or equivalent) exits the activity.
    if (_exit.shouldExit()) {
      await leaveApp();
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(const SnackBar(content: Text('再按一次退出')));
  }

  void _quickSwitch() {
    if (_dest != ShellDestination.inbox) select(ShellDestination.inbox);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inbox.currentState?.showQuickSwitch();
    });
  }

  void _openTaskFromInbox(Item item) {
    select(ShellDestination.tasks);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tasks.currentState?.openTask(item);
    });
  }

  void _openCalendar(Item item) {
    select(ShellDestination.calendar);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _calendar.currentState?.openItem(item);
    });
  }

  void _openSourcePage(Item page) {
    select(ShellDestination.inbox);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inbox.currentState?.openPage(page);
    });
  }

  void _openPageFromTree(Item item) {
    if (_dest != ShellDestination.inbox) select(ShellDestination.inbox);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inbox.currentState?.openPage(item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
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
    final sidebar = AppSidebar(
      selected: _dest,
      onSelect: select,
      collapsed: wide && _collapsed,
      onToggleCollapsed: toggleSidebar,
      enableBlur: !_sidebarMoving,
      wide: wide,
      pages: sync == null ? const [] : buildPageTree(sync.items, expanded: _expandedPages),
      activePageId: _inbox.currentState?.openItemId,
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
      statusLabel: sync == null ? '本地预览' : syncStatusLabel(sync.status),
      statusColor: sync == null ? null : syncStatusColor(sync.status, colors),
      onToggleTheme: _toggleTheme,
      overWallpaper: wallpaper,
      windowExpanded: isDesktop ? windowExpanded : null,
      onToggleWindow: isDesktop ? () => unawaited(DesktopShell.instance.toggleExpanded()) : null,
    );

    final content = SharedAxisSwitcher(
      child: KeyedSubtree(key: ValueKey(_dest), child: _page(_dest)),
    );

    final drawer = AnimatedBuilder(
      animation: _drawer,
      builder: (context, _) {
        if (_drawer.value == 0) return const SizedBox.shrink();
        return Stack(
          children: [
            GestureDetector(
              onTap: _closeDrawer,
              child: ColoredBox(
                color: colors.scrim.withValues(alpha: colors.scrim.a * _drawer.value),
                child: const SizedBox.expand(),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(-1, 0),
                  end: Offset.zero,
                ).animate(CurvedAnimation(parent: _drawer, curve: MotionCurves.emphasizedDecelerate)),
                child: Material(
                  elevation: 0,
                  color: colors.sidebar,
                  // ClipRect bounds the sidebar's frost to the drawer: without it the
                  // BackdropFilter blurs the whole page behind the scrim.
                  child: ClipRect(
                    key: const Key('drawerClip'),
                    child: SizedBox(
                      width: math.min(304.0, width - 56.0),
                      height: MediaQuery.sizeOf(context).height,
                      child: sidebar,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    final body = wide
        ? Row(
            children: [
              AnimatedContainer(
                duration: Motion.of(context, Motion.sidebar),
                // Starts and ends on screen: M3 emphasized (both directions).
                curve: MotionCurves.emphasized,
                width: _collapsed ? Sizes.sidebarCollapsedWidth : Sizes.sidebarWidth,
                clipBehavior: Clip.hardEdge,
                decoration: const BoxDecoration(),
                child: sidebar,
              ),
              Expanded(child: content),
            ],
          )
        : SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    _narrowBar(colors, sync),
                    Expanded(child: ShellStatusScope(notifier: _phoneStatus, child: content)),
                  ],
                ),
                drawer,
              ],
            ),
          );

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
          child: Scaffold(
            backgroundColor: colors.sidebar,
            body: WallpaperLayer(
              path: wallpaperPath,
              color: colors.sidebar,
              // Base layer over a wallpaper: one ordinary frost (matte on
              // Windows/web) behind sidebar and pages, like Mica. Content
              // cards sit on top of it.
              child: wallpaper ? _BaseWash(child: body) : body,
            ),
          ),
        ),
      ),
    );
  }

  /// Narrow shell bar, M3 center-aligned top app bar: menu and search glyphs
  /// sit on the 16dp page margin (48dp buttons, 24dp glyphs, 4dp inset) and the
  /// title is centered between them.
  Widget _narrowBar(AppColors colors, SyncController? sync) {
    // M3 center-aligned top app bar: 64dp, title = titleLarge 22/28.
    return SizedBox(
      height: Metrics.mobile.appBar,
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
                          style: const TypeStyle(22, 28, FontWeight.w500).style.copyWith(color: colors.text),
                        ),
                        if (status != null) ...[
                          const SizedBox(height: 2),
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
              padding: const EdgeInsets.only(left: Space.xs),
              child: IconButton(
                key: const Key('openDrawer'),
                iconSize: 24,
                tooltip: '打开菜单',
                icon: Icon(AppIcons.menu, color: colors.text),
                onPressed: toggleSidebar,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: Space.xs),
              child: IconButton(
                key: const Key('narrowSearch'),
                iconSize: 24,
                tooltip: '搜索',
                icon: Icon(AppIcons.search, color: colors.text),
                onPressed: _quickSwitch,
              ),
            ),
          ),
        ],
      ),
    );
  }

  int _unreadCount(SyncController sync) => sync.items.values
      .where(
        (item) =>
            item.lifecycle == Lifecycle.active &&
            !isCalendarType(item.type) &&
            item.type != 'block' &&
            sync.itemAppearsUnread(item),
      )
      .length;

  void _toggleTheme() {
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    if (app == null) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    app.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark);
  }

  void _createPage() {
    if (_dest != ShellDestination.inbox) select(ShellDestination.inbox);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inbox.currentState?.createPage();
    });
  }

  Widget _page(ShellDestination dest) => switch (dest) {
    ShellDestination.inbox => InboxPage(
      key: _inbox,
      onOpenTask: _openTaskFromInbox,
      onOpenCalendar: _openCalendar,
      onOpenItemChanged: (_) {
        if (mounted) setState(() {});
      },
    ),
    ShellDestination.tasks => TasksPage(key: _tasks, onOpenSourcePage: _openSourcePage),
    ShellDestination.calendar => CalendarPage(key: _calendar),
    ShellDestination.settings => SettingsPage(key: _settings),
    ShellDestination.trash => TrashPage(key: _trash),
    ShellDestination.transfers => const TransfersPage(),
  };
}

/// The base layer over a wallpaper: the image stays sharp, with just enough
/// wash that titles and section labels (text2) keep AA. Sidebar and cards are
/// frosted panes on top of this.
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
