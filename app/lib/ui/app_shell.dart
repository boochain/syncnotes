import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../sync/sync_client.dart';
import '../calendar/calendar_reminders.dart';
import '../blocks/block_type.dart';
import '../models/block.dart';
import '../pages/page_nav.dart';
import '../pages/page_screen.dart';
import '../platform/desktop.dart';
import '../platform/notifications.dart';
import '../platform/share_receive.dart';
import 'back_handler.dart';
import 'block_card.dart' show showCreateMenu;
import 'ds.dart';
import 'file_drop.dart';
import 'glass.dart';
import 'home_page.dart';
import 'motion.dart';
import 'tokens.dart';
import 'quick_switcher.dart';
import 'settings_page.dart';
import 'sidebar.dart';
import 'calendar_page.dart';
import 'transfer_page.dart';
import 'task_dashboard_page.dart';
import 'trash_page.dart';

/// 宽屏断点：≥ 720 显示常驻侧边栏，否则使用抽屉。
const wideBreakpoint = 720.0;

/// 应用外壳：侧边栏（页面树，桌面可折叠、窄屏安全区手势抽屉）+ 内容区；Ctrl+K 快速切换。
class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> with SingleTickerProviderStateMixin implements PageHost {
  String? _page; // null = 收件箱（宽屏）
  final _scaffold = GlobalKey<ScaffoldState>();
  final _navKey = GlobalKey<NavigatorState>();
  final _originObserver = TapOriginObserver();
  late final AnimationController _drawerCtrl;
  bool _wide = false;
  bool _sidebarCollapsed = false;
  SyncClient? _syncForReminders;

  String? get currentPage => _page;
  bool get sidebarCollapsed => _sidebarCollapsed;
  bool get _drawerVisible => _drawerCtrl.value > 0;

  void toggleSidebar() => setState(() => _sidebarCollapsed = !_sidebarCollapsed);

  void _openDrawer() {
    if (_wide) return;
    _drawerCtrl.duration = kDialogEnter;
    _drawerCtrl.reverseDuration = kDialogExit;
    _drawerCtrl.forward();
  }

  void _closeDrawer({bool instant = false}) {
    if (instant) {
      _drawerCtrl.value = 0;
    } else {
      _drawerCtrl.reverse();
    }
  }

  @override
  void showPage(String id) => setState(() => _page = id);

  void _select(String? id) {
    // 先立刻清掉盖在内容上的设置/回收站等，避免闪回主页再打开目标。
    popToRootInstant(_navKey.currentState);
    if (!_wide) {
      // 抽屉行在关闭后会错位，不要把它当容器变换原点。
      TapOrigin.clear();
      _closeDrawer(instant: true);
      if (id != null) {
        _navKey.currentState?.push(pageRoute(PageScreen(pageId: id, standalone: true)));
      }
      setState(() {
        _page = id;
        _clearOverlayFlags();
      });
      return;
    }
    setState(() {
      _page = id;
      _clearOverlayFlags();
    });
  }

  void _clearOverlayFlags() {
    _inSettings = false;
    _inTrash = false;
    _inTasks = false;
    _inTransfers = false;
    _inCalendar = false;
  }

  @override
  void initState() {
    super.initState();
    _drawerCtrl = AnimationController(vsync: this, duration: kDialogEnter, reverseDuration: kDialogExit);
    Notifier.opened.addListener(_onNotificationOpened);
    ShareReceiver.incoming.addListener(_onShared);
    ShareReceiver.init();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onNotificationOpened();
      _onShared();
      if (mounted) {
        askNotificationPermission(context, AppScope.of(context).settings);
        _hookReminders();
      }
    });
  }

  void _hookReminders() {
    if (_syncForReminders != null) return;
    final sync = AppScope.of(context).sync;
    _syncForReminders = sync;
    sync.addListener(_onCalendarReminders);
    _onCalendarReminders();
  }

  Timer? _reminderTick;
  Timer? _rescheduleDebounce;

  void _onCalendarReminders() {
    if (!mounted || _syncForReminders == null) return;
    unawaited(CalendarReminders.sync(_syncForReminders!));
    // 数据一直在变（同步、输入），预约只在安静 3 秒后重算一次。
    _rescheduleDebounce?.cancel();
    _rescheduleDebounce = Timer(const Duration(seconds: 3), () {
      final s = _syncForReminders;
      if (mounted && s != null) unawaited(CalendarReminders.schedule(s));
    });
    // 没有数据变化时也要按时提醒：每分钟检查一次到点的提醒。
    _reminderTick ??= Timer.periodic(const Duration(minutes: 1), (_) {
      final s = _syncForReminders;
      if (mounted && s != null) unawaited(CalendarReminders.sync(s));
    });
  }

  @override
  void dispose() {
    _syncForReminders?.removeListener(_onCalendarReminders);
    _reminderTick?.cancel();
    _rescheduleDebounce?.cancel();
    Notifier.opened.removeListener(_onNotificationOpened);
    ShareReceiver.incoming.removeListener(_onShared);
    _drawerCtrl.dispose();
    super.dispose();
  }

  /// 其它应用分享进来 → 回到收件箱并保存
  Future<void> _onShared() async {
    final p = ShareReceiver.incoming.value;
    if (p == null || !mounted) return;
    ShareReceiver.incoming.value = null;
    _select(null);
    final ctx = _navKey.currentContext ?? context;
    await saveShared(ctx, p);
  }

  /// 点击通知 → 打开对应的块（页面 / 笔记 / 文件夹……）
  Future<void> _onNotificationOpened() async {
    final id = Notifier.opened.value;
    if (id == null || !mounted) return;
    Notifier.opened.value = null;
    if (isDesktop) unawaited(DesktopShell.instance.showNearTray().catchError((_) {}));
    if (!mounted) return;
    final b = AppScope.of(context).sync.byId(id);
    if (b == null || b.deleted) return;
    await openBlock(b);
  }

  Future<void> openSwitcher() async {
    final s = AppScope.of(context);
    final ctx = _navKey.currentContext ?? context;
    final b = await showQuickSwitcher(ctx, s.sync);
    if (b == null || !mounted) return;
    await openBlock(b);
  }

  Future<void> openBlock(Block b) async {
    if (b.kind == BlockKind.page) {
      _select(b.id);
    } else {
      _select(null);
      final c = _navKey.currentContext;
      if (c != null && c.mounted) await BlockTypes.of(b.kind).execute(c, b);
    }
  }

  bool _inSettings = false;
  bool _inTrash = false;
  bool _inTasks = false;
  bool _inTransfers = false;
  bool _inCalendar = false;

  Future<void> _settings() => _openOverlay(already: () => _inSettings, setFlag: (v) => _inSettings = v, page: const SettingsPage());
  Future<void> _trash() => _openOverlay(already: () => _inTrash, setFlag: (v) => _inTrash = v, page: const TrashPage());
  Future<void> _tasks() => _openOverlay(already: () => _inTasks, setFlag: (v) => _inTasks = v, page: const TaskDashboardPage());
  Future<void> _transfers() => _openOverlay(already: () => _inTransfers, setFlag: (v) => _inTransfers = v, page: const TransferPage());
  Future<void> _calendar() => _openOverlay(already: () => _inCalendar, setFlag: (v) => _inCalendar = v, page: const CalendarPage());

  /// 侧边栏打开设置 / 任务 / 日历等：宽屏从该行做容器变换；若已有一层覆盖页则 [pushReplacement]，不闪回主页。
  /// 窄屏先瞬间收起抽屉（避免从正在滑走的行长出页面造成错位），再从侧边滑入。
  Future<void> _openOverlay({
    required bool Function() already,
    required void Function(bool) setFlag,
    required Widget page,
  }) async {
    if (already()) {
      if (!_wide) _closeDrawer(instant: true);
      return;
    }
    if (!_wide) {
      TapOrigin.clear();
      _closeDrawer(instant: true);
    }
    final nav = _navKey.currentState;
    final replacing = nav != null && nav.canPop();
    setState(() {
      _clearOverlayFlags();
      setFlag(true);
    });
    if (nav == null) return;
    final route = fadeRoute(page);
    if (replacing) {
      await nav.pushReplacement(route);
    } else {
      await nav.push(route);
    }
    if (mounted) setState(() => setFlag(false));
  }

  /// 系统返回（Android 返回键 / 预测性返回手势）：
  /// 抽屉 → 内容区嵌套 Navigator（底部菜单、弹出菜单、页面、设置、文件夹、页面内状态）
  /// → 宽屏打开的页面回到收件箱 → 交给根页面“再按一次退出”。
  Future<bool> handleBack() async {
    if (_drawerVisible) {
      _closeDrawer();
      return true;
    }
    final nav = _navKey.currentState;
    if (nav != null && await nav.maybePop()) {
      if (!_wide && mounted && !nav.canPop() && _page != null) setState(() => _page = null);
      return true;
    }
    if (_page != null && mounted) {
      _select(null);
      return true;
    }
    return false;
  }

  Future<void> newItem() async {
    final ctx = _navKey.currentContext;
    if (ctx != null) await showCreateMenu(ctx);
  }

  Future<void> closeCurrent() async {
    final nav = _navKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
      if (!_wide && !nav.canPop() && _page != null) setState(() => _page = null);
      return;
    }
    if (_page != null) {
      _select(null);
      return;
    }
    if (isDesktop) DesktopShell.instance.onWindowClose();
  }

  @override
  Widget build(BuildContext context) {
    final sync = AppScope.of(context).sync;
    return RootBackScope(
      onBack: handleBack,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): openSwitcher,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): openSwitcher,
          const SingleActivator(LogicalKeyboardKey.keyP, control: true): openSwitcher,
          // 桌面通用快捷键：Ctrl+F 查找、Ctrl+, 设置、Ctrl+\ 折叠/展开侧边栏
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): openSwitcher,
          const SingleActivator(LogicalKeyboardKey.comma, control: true): _settings,
          const SingleActivator(LogicalKeyboardKey.comma, meta: true): _settings,
          const SingleActivator(LogicalKeyboardKey.backslash, control: true): toggleSidebar,
          const SingleActivator(LogicalKeyboardKey.backslash, meta: true): toggleSidebar,
          // Ctrl+N 新建；Ctrl+W 关闭当前页面（没有页面时关闭窗口）
          const SingleActivator(LogicalKeyboardKey.keyN, control: true): newItem,
          const SingleActivator(LogicalKeyboardKey.keyW, control: true): closeCurrent,
        },
        child: Focus(
          autofocus: true,
          child: LayoutBuilder(builder: (context, c) {
            _wide = c.maxWidth >= wideBreakpoint;
            // 当前页面被删除（例如在其他设备上）→ 回到收件箱
            final page = _page == null ? null : sync.byId(_page!);
            final pageId = page == null || sync.isHidden(page) ? null : _page;
            final showSidebar = _wide && !_sidebarCollapsed;
            final sidebar = Sidebar(
              selectedPage: _inSettings || _inTrash || _inTransfers || _inTasks || _inCalendar ? null : pageId,
              inboxSelected: pageId == null && !_inSettings && !_inTrash && !_inTransfers && !_inTasks && !_inCalendar,
              settingsSelected: _inSettings && !_inTrash && !_inTransfers && !_inTasks && !_inCalendar,
              trashSelected: _inTrash,
              transfersSelected: _inTransfers,
              tasksSelected: _inTasks,
              calendarSelected: _inCalendar,
              onTrash: _trash,
              onTransfers: _transfers,
              onTasks: _tasks,
              onCalendar: _calendar,
              onSelect: _select,
              onSearch: () {
                _closeDrawer(instant: !_wide);
                openSwitcher();
              },
              onSettings: _settings,
              onToggleSidebar: _wide ? toggleSidebar : null,
            );
            final pal = AppColors.of(context);
            final Widget home;
            if (_wide) {
              home = MotionSwitch(
                child: pageId == null
                    ? HomePage(
                        key: const ValueKey('inbox'),
                        embedded: true,
                        onMenu: _sidebarCollapsed ? toggleSidebar : null,
                      )
                    // v0.8.2：宽屏里打开的页面同样是一张不透明圆角卡片，四周露出背景；
                    // MotionSwitch 先让收件箱完全淡出，再让卡片淡入，不会叠字。
                    : LayoutBuilder(
                        key: ValueKey('page-$pageId'),
                        builder: (context, box) {
                          final side = ((box.maxWidth - 1040) / 2).clamp(OverlayTokens.insetDesktop, double.infinity);
                          return Padding(
                            padding: EdgeInsets.fromLTRB(side, OverlayTokens.insetDesktop, side, OverlayTokens.insetDesktop),
                            child: CardSurface(
                              radius: OverlayTokens.radiusCard,
                              child: PageScreen(
                                pageId: pageId,
                                onMenu: _sidebarCollapsed ? toggleSidebar : null,
                              ),
                            ),
                          );
                        },
                      ),
              );
            } else {
              home = HomePage(onMenu: _openDrawer);
            }
            // 内容区使用嵌套 Navigator，设置/文件夹/旧笔记等页面在内容区打开
            final content = FileDropZone(
              child: PageHostScope(
                host: _wide ? this : _NarrowHost(this),
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: _navKey,
                    observers: [_originObserver],
                    onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => const ShellHome()),
                    onDidRemovePage: (_) {},
                  ),
                ),
              ),
            );
            return ListenableBuilder(
              listenable: Glass.backdropListenable,
              builder: (context, _) {
                final glassOn = Glass.enabled.value || Glass.hasCustomBg;
                // 开启液态玻璃或自定义壁纸时不再覆盖一层灰蒙蒙的 78% 遮罩，让环境光场与壁纸真正透过液态玻璃折射
                final contentBg = glassOn ? Colors.transparent : pal.bg;
                final narrowBody = ColoredBox(
                  color: contentBg,
                  child: _RebuildingHome(home: home, navKey: _navKey, child: content),
                );
                final shell = Scaffold(
                  key: _scaffold,
                  backgroundColor: glassOn ? Colors.transparent : pal.bg,
                  body: Stack(fit: StackFit.expand, children: [
                    Column(children: [
                    Expanded(
                      child: _wide
                          ? Row(children: [
                              ClipRect(
                                child: AnimatedContainer(
                                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : kDialogEnter,
                                  curve: MotionCurves.emphasized,
                                  width: showSidebar ? Sizes.sidebarWidth : 0,
                                  child: OverflowBox(
                                    maxWidth: Sizes.sidebarWidth,
                                    minWidth: Sizes.sidebarWidth,
                                    alignment: Alignment.centerLeft,
                                    child: SizedBox(
                                      width: Sizes.sidebarWidth,
                                      child: Frosted(
                                        color: pal.sidebar,
                                        border: Border(right: BorderSide(color: pal.separator)),
                                        child: sidebar,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: ColoredBox(
                                  color: contentBg,
                                  child: _RebuildingHome(home: home, navKey: _navKey, child: content),
                                ),
                              ),
                            ])
                          : _SafeZoneDrawerGesture(
                              canOpen: () => !(_navKey.currentState?.canPop() ?? false) && !_drawerVisible,
                              onOpenDrawer: () {
                                HapticFeedback.selectionClick();
                                _openDrawer();
                              },
                              child: narrowBody,
                            ),
                    ),
                    TransferStrip(onOpen: _transfers),
                  ]),
                    if (!_wide)
                      _ShellDrawer(
                        controller: _drawerCtrl,
                        onDismiss: _closeDrawer,
                        child: sidebar,
                      ),
                  ]),
                );
                return GlassBackdrop(child: shell);
              },
            );
          }),
        ),
      ),
    );
  }
}

/// 窄屏导航抽屉：我们自己控制动画，可以在打开页面时瞬间收起（不会跟页面转场抢、也不会错位）。
class _ShellDrawer extends StatelessWidget {
  final AnimationController controller;
  final VoidCallback onDismiss;
  final Widget child;
  const _ShellDrawer({required this.controller, required this.onDismiss, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final width = (MediaQuery.sizeOf(context).width - 56).clamp(256.0, 336.0);
    final move = CurvedAnimation(parent: controller, curve: MotionCurves.emphasizedDecelerate, reverseCurve: MotionCurves.emphasizedAccelerate);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (controller.value == 0) return const SizedBox.shrink();
        return Stack(fit: StackFit.expand, children: [
          GestureDetector(
            onTap: onDismiss,
            behavior: HitTestBehavior.opaque,
            child: ColoredBox(color: OverlayTokens.scrim(dark).withValues(alpha: OverlayTokens.scrim(dark).a * controller.value)),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(-1, 0), end: Offset.zero).animate(move),
              child: SafeArea(
                right: false,
                child: Padding(
                  padding: const EdgeInsets.all(OverlayTokens.insetMobile),
                  child: SizedBox(
                    width: width,
                    child: CardSurface(key: const Key('drawerCard'), child: child),
                  ),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

/// 窄屏（Android / iOS）安全区右滑呼出侧边栏手势：
/// 避开左右各 44dp 的系统级边缘返回区域，仅在屏幕中部水平右滑时触发抽屉，不与系统返回冲突。
class _SafeZoneDrawerGesture extends StatefulWidget {
  final bool Function() canOpen;
  final VoidCallback onOpenDrawer;
  final Widget child;
  const _SafeZoneDrawerGesture({
    required this.canOpen,
    required this.onOpenDrawer,
    required this.child,
  });

  @override
  State<_SafeZoneDrawerGesture> createState() => _SafeZoneDrawerGestureState();
}

class _SafeZoneDrawerGestureState extends State<_SafeZoneDrawerGesture> {
  static const _edgeSafeZone = 44.0;
  bool _tracking = false;
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) {
        final w = MediaQuery.sizeOf(context).width;
        final x = d.globalPosition.dx;
        _tracking = widget.canOpen() && x >= _edgeSafeZone && x <= w - _edgeSafeZone;
        _dx = 0;
      },
      onHorizontalDragUpdate: (d) {
        if (!_tracking) return;
        _dx += d.delta.dx;
        if (_dx < -18) {
          // 用户向左滑（例如左滑卡片删除），立刻放弃抽屉追踪
          _tracking = false;
        }
      },
      onHorizontalDragEnd: (d) {
        if (!_tracking) return;
        _tracking = false;
        final vx = d.primaryVelocity ?? 0;
        if (_dx > 52 || (vx > 380 && _dx > 16)) {
          widget.onOpenDrawer();
        }
      },
      onHorizontalDragCancel: () {
        _tracking = false;
        _dx = 0;
      },
      child: widget.child,
    );
  }
}

/// 窄屏：openPage 压入新路由（可返回）。
class _NarrowHost implements PageHost {
  final AppShellState shell;
  _NarrowHost(this.shell);
  @override
  void showPage(String id) => shell._navKey.currentState?.push(pageRoute(PageScreen(pageId: id, standalone: true)));
  @override
  bool operator ==(Object other) => other is _NarrowHost && other.shell == shell;
  @override
  int get hashCode => shell.hashCode;
}

/// Navigator 的首个路由只生成一次；用 InheritedWidget 把最新的 home 传进去。
class _RebuildingHome extends StatelessWidget {
  final Widget home;
  final GlobalKey<NavigatorState> navKey;
  final Widget child;
  const _RebuildingHome({required this.home, required this.navKey, required this.child});
  @override
  Widget build(BuildContext context) => _HomeScope(home: home, child: child);
}

class _HomeScope extends InheritedWidget {
  final Widget home;
  const _HomeScope({required this.home, required super.child});
  @override
  bool updateShouldNotify(_HomeScope old) => old.home != home;
}

/// 读取当前首页内容（供首个路由使用）
class ShellHome extends StatelessWidget {
  const ShellHome({super.key});
  @override
  Widget build(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_HomeScope>()!.home;
}
