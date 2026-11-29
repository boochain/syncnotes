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
  final _popupObserver = PopupCoverObserver();
  // v0.8.2：窄屏抽屉也是卡片；打开时下层页面模糊并被背景图盖住（与弹层同一套 CoverLayer）
  late final AnimationController _drawerCover = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
  );
  bool _wide = false;
  bool _sidebarCollapsed = false;
  SyncClient? _syncForReminders;

  String? get currentPage => _page;
  bool get sidebarCollapsed => _sidebarCollapsed;

  void toggleSidebar() => setState(() => _sidebarCollapsed = !_sidebarCollapsed);

  @override
  void showPage(String id) => setState(() => _page = id);

  void _select(String? id) {
    if (!_wide) {
      _scaffold.currentState?.closeDrawer();
      _navKey.currentState?.popUntil((r) => r.isFirst);
      if (id != null) {
        _navKey.currentState?.push(pageRoute(PageScreen(pageId: id, standalone: true)));
      }
      setState(() => _page = id);
      return;
    }
    // 宽屏：侧边栏切换目标时关掉叠在上面的设置等页面（否则点击页面没有反应）
    _navKey.currentState?.popUntil((r) => r.isFirst);
    setState(() => _page = id);
  }

  @override
  void initState() {
    super.initState();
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
    _drawerCover.dispose();
    _syncForReminders?.removeListener(_onCalendarReminders);
    _reminderTick?.cancel();
    _rescheduleDebounce?.cancel();
    Notifier.opened.removeListener(_onNotificationOpened);
    ShareReceiver.incoming.removeListener(_onShared);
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
  Future<void> _settings() async {
    _scaffold.currentState?.closeDrawer();
    if (_inSettings) return;
    if (_inTrash || _inTransfers || _inTasks || _inCalendar) _navKey.currentState?.popUntil((r) => r.isFirst);
    setState(() => _inSettings = true);
    await _navKey.currentState?.push(MaterialPageRoute(builder: (_) => const SettingsPage()));
    if (mounted) setState(() => _inSettings = false);
  }

  bool _inTrash = false;
  Future<void> _trash() async {
    _scaffold.currentState?.closeDrawer();
    if (_inTrash) return;
    if (_inSettings || _inTransfers || _inTasks || _inCalendar) _navKey.currentState?.popUntil((r) => r.isFirst);
    setState(() => _inTrash = true);
    await _navKey.currentState?.push(MaterialPageRoute(builder: (_) => const TrashPage()));
    if (mounted) setState(() => _inTrash = false);
  }

  bool _inTasks = false;
  Future<void> _tasks() async {
    _scaffold.currentState?.closeDrawer();
    if (_inTasks) return;
    if (_inSettings || _inTrash || _inTransfers || _inCalendar) _navKey.currentState?.popUntil((r) => r.isFirst);
    setState(() => _inTasks = true);
    await _navKey.currentState?.push(MaterialPageRoute(builder: (_) => const TaskDashboardPage()));
    if (mounted) setState(() => _inTasks = false);
  }

  bool _inTransfers = false;
  Future<void> _transfers() async {
    _scaffold.currentState?.closeDrawer();
    if (_inTransfers) return;
    if (_inSettings || _inTrash || _inTasks || _inCalendar) _navKey.currentState?.popUntil((r) => r.isFirst);
    setState(() => _inTransfers = true);
    await _navKey.currentState?.push(MaterialPageRoute(builder: (_) => const TransferPage()));
    if (mounted) setState(() => _inTransfers = false);
  }

  bool _inCalendar = false;
  Future<void> _calendar() async {
    _scaffold.currentState?.closeDrawer();
    if (_inCalendar) return;
    if (_inSettings || _inTrash || _inTransfers || _inTasks) _navKey.currentState?.popUntil((r) => r.isFirst);
    setState(() => _inCalendar = true);
    await _navKey.currentState?.push(MaterialPageRoute(builder: (_) => const CalendarPage()));
    if (mounted) setState(() => _inCalendar = false);
  }

  /// 系统返回（Android 返回键 / 预测性返回手势）：
  /// 抽屉 → 内容区嵌套 Navigator（底部菜单、弹出菜单、页面、设置、文件夹、页面内状态）
  /// → 宽屏打开的页面回到收件箱 → 交给根页面“再按一次退出”。
  Future<bool> handleBack() async {
    final sc = _scaffold.currentState;
    if (sc != null && sc.isDrawerOpen) {
      sc.closeDrawer();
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
                _scaffold.currentState?.closeDrawer();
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
                          final side = ((box.maxWidth - 1040) / 2).clamp(16.0, double.infinity);
                          return Padding(
                            padding: EdgeInsets.fromLTRB(side, 12, side, 12),
                            child: CardSurface(
                              radius: 20,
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
              home = HomePage(onMenu: () => _scaffold.currentState?.openDrawer());
            }
            // 内容区使用嵌套 Navigator，设置/文件夹/旧笔记等页面在内容区打开
            final content = FileDropZone(
              child: PageHostScope(
                host: _wide ? this : _NarrowHost(this),
                child: HeroControllerScope.none(
                  child: Navigator(
                    key: _navKey,
                    observers: [_popupObserver],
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
                  // 禁用 Flutter 默认的 20dp 边缘拖出抽屉，彻底避免与 Android 系统左右边缘返回手势冲突
                  drawerEnableOpenDragGesture: false,
                  drawerScrimColor: Colors.transparent,
                  onDrawerChanged: (open) => open ? _drawerCover.forward() : _drawerCover.reverse(),
                  drawer: _wide
                      ? null
                      : Drawer(
                          key: const Key('drawerCard'),
                          backgroundColor: Colors.transparent,
                          elevation: 0,
                          shadowColor: Colors.transparent,
                          shape: const RoundedRectangleBorder(),
                          width: (MediaQuery.sizeOf(context).width - 48).clamp(240.0, 320.0),
                          child: SafeArea(
                            right: false,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: CardSurface(radius: 16, child: sidebar),
                            ),
                          ),
                        ),
                  body: Stack(fit: StackFit.expand, children: [
                    Column(children: [
                    Expanded(
                      child: showSidebar
                          ? Row(children: [
                              SizedBox(
                                width: Sizes.sidebarWidth,
                                child: Stack(fit: StackFit.expand, children: [
                                  Frosted(
                                    color: pal.sidebar,
                                    border: Border(right: BorderSide(color: pal.separator)),
                                    child: sidebar,
                                  ),
                                  // 内容区推入卡片页 / 弹出菜单时，侧边栏同步被背景盖住（只露背景）
                                  Positioned.fill(
                                    child: AnimatedBuilder(
                                      animation: _popupObserver.outside,
                                      builder: (context, _) {
                                        final t = _popupObserver.outside.value;
                                        return t <= 0 ? const SizedBox.shrink() : CoverLayer(t: t, coverKey: const Key('sidebarCover'));
                                      },
                                    ),
                                  ),
                                ]),
                              ),
                              Expanded(
                                child: ColoredBox(
                                  color: contentBg,
                                  child: _RebuildingHome(home: home, navKey: _navKey, child: content),
                                ),
                              ),
                            ])
                          : (!_wide
                              ? _SafeZoneDrawerGesture(
                                  canOpen: () => !(_navKey.currentState?.canPop() ?? false) && !(_scaffold.currentState?.isDrawerOpen ?? false),
                                  onOpenDrawer: () {
                                    HapticFeedback.selectionClick();
                                    _scaffold.currentState?.openDrawer();
                                  },
                                  child: narrowBody,
                                )
                              : narrowBody),
                    ),
                    TransferStrip(onOpen: _transfers),
                  ]),
                    // 抽屉打开时盖住正文（只露背景）；抽屉画在 body 之上，不受影响
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _drawerCover,
                        builder: (context, _) {
                          final t = Curves.easeOut.transform(_drawerCover.value);
                          return t <= 0 ? const SizedBox.shrink() : CoverLayer(t: t, coverKey: const Key('drawerCover'));
                        },
                      ),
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
