import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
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
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../calendar/notifications.dart';
import '../calendar/scheduler.dart';
import '../sync/inbox.dart';
import '../theme/tokens.dart';
import 'back_scope.dart';
import 'destination.dart';
import 'sidebar.dart';

/// Navigation host for inbox (notes / messages / files), tasks and calendar,
/// plus settings, trash and transfers.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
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
    WidgetsBinding.instance.removeObserver(this);
    _drawer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_rescheduleReminders());
  }

  void _onSync() => unawaited(_rescheduleReminders());

  Future<void> _rescheduleReminders() async {
    if (_sync == null) return;
    final platform = await createPlatformNotificationSink(
      onTap: calendarReminders.openFromNotification,
    );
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
    if (!_wide) {
      _drawer.reverse();
    }
  }

  void toggleSidebar() {
    if (!_wide) {
      if (_drawer.isDismissed) {
        _drawer.forward();
      } else {
        _drawer.reverse();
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

  Future<void> _onBack(bool didPop, Object? result) async {
    if (didPop) return;
    if (!_wide && _drawer.value > 0) {
      _drawer.reverse();
      return;
    }
    if (_dest == ShellDestination.inbox && (_inbox.currentState?.handleBack() ?? false)) {
      return;
    }
    if (_dest == ShellDestination.tasks && (_tasks.currentState?.handleBack() ?? false)) {
      return;
    }
    if (_dest == ShellDestination.calendar && (_calendar.currentState?.handleBack() ?? false)) {
      return;
    }
    if (_dest == ShellDestination.trash && (_trash.currentState?.handleBack() ?? false)) {
      return;
    }
    if (_dest == ShellDestination.settings && (_settings.currentState?.handleBack() ?? false)) {
      return;
    }
    if (_dest != ShellDestination.inbox) {
      select(ShellDestination.inbox);
      return;
    }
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
      overdueCount: sync == null ? 0 : overdueCount(sync.items),
    );

    final content = ColoredBox(
      color: colors.background,
      child: _SharedAxisSwitch(
        child: KeyedSubtree(
          key: ValueKey(_dest),
          child: _page(_dest),
        ),
      ),
    );

    final body = wide
        ? Row(
            children: [
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Motion.sidebar,
                curve: MotionCurves.emphasizedDecelerate,
                width: _collapsed ? Sizes.sidebarCollapsedWidth : Sizes.sidebarWidth,
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: colors.separator)),
                ),
                child: sidebar,
              ),
              Expanded(child: content),
            ],
          )
        : Stack(
            children: [
              content,
              if (_drawer.value > 0 || _drawer.status == AnimationStatus.forward)
                const SizedBox.shrink(),
              AnimatedBuilder(
                animation: _drawer,
                builder: (context, _) {
                  if (_drawer.value == 0) return const SizedBox.shrink();
                  return Stack(
                    children: [
                      GestureDetector(
                        onTap: () => _drawer.reverse(),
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
                          ).animate(CurvedAnimation(
                            parent: _drawer,
                            curve: MotionCurves.emphasizedDecelerate,
                          )),
                          child: Material(
                            elevation: 0,
                            color: colors.sidebar,
                            child: SizedBox(
                              width: Sizes.sidebarWidth,
                              height: MediaQuery.sizeOf(context).height,
                              child: sidebar,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.backslash, control: true): toggleSidebar,
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true): toggleSidebar,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _quickSwitch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _quickSwitch,
      },
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: _onBack,
        child: Scaffold(
          backgroundColor: colors.background,
          appBar: wide
              ? null
              : AppBar(
                  leading: IconButton(
                    key: const Key('openDrawer'),
                    tooltip: '打开菜单',
                    icon: const Icon(Icons.menu),
                    onPressed: toggleSidebar,
                  ),
                  title: Text(_dest.label),
                ),
          body: body,
        ),
      ),
    );
  }

  Widget _page(ShellDestination dest) => switch (dest) {
        ShellDestination.inbox => InboxPage(key: _inbox, onOpenTask: _openTaskFromInbox, onOpenCalendar: _openCalendar),
        ShellDestination.tasks => TasksPage(key: _tasks, onOpenSourcePage: _openSourcePage),
        ShellDestination.calendar => CalendarPage(key: _calendar),
        ShellDestination.settings => SettingsPage(key: _settings),
        ShellDestination.trash => TrashPage(key: _trash),
        ShellDestination.transfers => const TransfersPage(),
      };
}

/// Shared-axis cross-fade: outgoing and incoming overlap in time and slide 12px.
/// No scale. At least one layer stays clearly visible.
class _SharedAxisSwitch extends StatelessWidget {
  const _SharedAxisSwitch({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : Motion.pageEnter,
      reverseDuration: reduce ? Duration.zero : Motion.pageExit,
      switchInCurve: MotionCurves.emphasizedDecelerate,
      switchOutCurve: MotionCurves.emphasizedDecelerate,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) {
        final incoming = animation.status != AnimationStatus.reverse;
        final begin = Offset((incoming ? 1 : -1) * Motion.sharedAxisSlide / 200, 0);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(begin: begin, end: Offset.zero).animate(animation),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
