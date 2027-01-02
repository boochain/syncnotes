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
import '../m3/m3_components.dart';
import '../m3/pages/m3_schedule_page.dart';
import '../m3/pages/m3_tasks_page.dart';
import '../platform/desktop.dart';
import '../platform/share_receive.dart';
import '../platform/support.dart';
import '../sync/backup.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import '../update/updater.dart';
import '../widgets/back_scope.dart';
import '../widgets/file_drop.dart';
import '../widgets/ui.dart';
import '../widgets/user_avatar.dart';
import '../widgets/wallpaper.dart';
import 'apple_components.dart';
import 'apple_theme.dart';
import 'pages/apple_files_page.dart';
import 'pages/apple_schedule_page.dart';
import 'pages/apple_settings_page.dart';
import 'pages/apple_stream_page.dart';
import 'pages/apple_tasks_page.dart';
import 'pages/apple_today_page.dart';
import 'pages/apple_trash_page.dart';

enum AppleDestination { today, stream, tasks, schedule, files, trash, settings }

enum _AppleEditorKind { note, task, schedule }

class _AppleEditorEntry {
  _AppleEditorEntry({required this.kind, required this.itemId}) : key = GlobalKey();
  final _AppleEditorKind kind;
  final String itemId;
  final GlobalKey key;
}

/// Authentic Apple HIG adaptive workspace shell:
/// - Desktop / macOS (>= 960px): Translucent frosted Source List Sidebar
///   (236px <-> 68px collapsible) + 52px Unified macOS Toolbar + Full Right-Pane Editors
/// - Tablet / iPadOS (640-959px): Compact 68px frosted icon Sidebar + Unified Toolbar
/// - Mobile / iOS (< 640px): Frosted Navigation Bar + 5-tab Frosted Bottom Tab Bar
///   (NO Material FAB — authentic iOS top-right compose button!) + Full-Screen Editors
class AppleWorkspaceShell extends StatefulWidget {
  const AppleWorkspaceShell({super.key});

  @override
  State<AppleWorkspaceShell> createState() => _AppleWorkspaceShellState();
}

class _AppleWorkspaceShellState extends State<AppleWorkspaceShell> with WidgetsBindingObserver {
  AppleDestination _dest = AppleDestination.today;
  final _editorStack = <_AppleEditorEntry>[];
  final _streamKey = GlobalKey<AppleStreamPageState>();
  final _tasksKey = GlobalKey<AppleTasksPageState>();
  final _scheduleKey = GlobalKey<AppleSchedulePageState>();
  final _trashKey = GlobalKey<AppleTrashPageState>();
  SmartList? _pendingTaskList;
  M3ScheduleTab? _pendingScheduleTab;
  final _exit = BackExitController();
  SyncController? _sync;
  bool _autoUpdateTriggered = false;
  bool _remindersBound = false;
  bool _sidebarCollapsed = false;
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
    if (TaskRecord.isTaskItem(item)) {
      _openTask(item);
    } else if (isCalendarType(item.type)) {
      _openCalendar(item);
    } else if (isNoteType(item.type)) {
      _openNote(item);
    }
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sync?.onAppResumed();
      _rescheduleReminders();
      _drainPendingNotificationOpen();
    }
  }

  void _onSync() {
    if (!mounted) return;
    _rescheduleReminders();
    _updateDesktopUnread();
    final sync = _sync;
    if (sync != null && _editorStack.isNotEmpty) {
      final before = _editorStack.length;
      _editorStack.removeWhere((e) {
        final it = sync.items[e.itemId];
        return it == null || it.lifecycle != Lifecycle.active;
      });
      if (_editorStack.length != before) {
        setState(() {});
        return;
      }
    }
    setState(() {});
  }

  void _popEditor([String? expectedItemId]) {
    if (!mounted || _editorStack.isEmpty) return;
    setState(() {
      if (expectedItemId != null) {
        final idx = _editorStack.lastIndexWhere((e) => e.itemId == expectedItemId);
        if (idx >= 0) {
          _editorStack.removeAt(idx);
          return;
        }
      }
      if (_editorStack.isNotEmpty) _editorStack.removeLast();
    });
  }

  Future<void> _flushTopEditor() async {
    if (_editorStack.isEmpty) return;
    final st = _editorStack.last.key.currentState;
    if (st is PageEditorState) await st.flush();
    if (st is M3TaskEditorPageState) await st.flush();
    if (st is M3ScheduleEditorPageState) await st.flush();
  }

  Future<void> _selectDest(AppleDestination d) async {
    if (_editorStack.isNotEmpty) {
      await _flushTopEditor();
      if (!mounted) return;
      setState(() {
        _editorStack.clear();
        _dest = d;
      });
    } else {
      setState(() => _dest = d);
    }
  }

  void _openNote(Item item, {bool push = false}) => unawaited(_openEditor(_AppleEditorKind.note, item.id, push: push));

  void _openTask(Item item) => unawaited(_openEditor(_AppleEditorKind.task, item.id));

  void _openCalendar(Item item) {
    if (TaskRecord.isTaskItem(item)) {
      unawaited(_openEditor(_AppleEditorKind.task, item.id));
    } else {
      unawaited(_openEditor(_AppleEditorKind.schedule, item.id));
    }
  }

  Future<void> _openEditor(_AppleEditorKind kind, String itemId, {bool push = false}) async {
    await _flushTopEditor();
    if (!mounted) return;
    setState(() {
      if (!push) {
        _editorStack.clear();
      } else {
        _editorStack.removeWhere((e) => e.kind == kind && e.itemId == itemId);
      }
      _editorStack.add(_AppleEditorEntry(kind: kind, itemId: itemId));
    });
  }

  Future<bool> _handleBack() async {
    if (_editorStack.isNotEmpty) {
      final topId = _editorStack.last.itemId;
      await _flushTopEditor();
      _popEditor(topId);
      return true;
    }
    if (_dest == AppleDestination.stream && (_streamKey.currentState?.handleBack() ?? false)) return true;
    if (_dest == AppleDestination.trash && (_trashKey.currentState?.handleBack() ?? false)) return true;
    if (_dest != AppleDestination.today) {
      setState(() => _dest = AppleDestination.today);
      return true;
    }
    return false;
  }

  Future<void> _onBackPressed(bool didPop) async {
    if (didPop) return;
    if (_editorStack.isNotEmpty || _dest != AppleDestination.today) {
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

  Future<void> _openSearch() async {
    final sync = _sync;
    if (sync == null) return;
    await showAppleWorkspaceSearch(
      context: context,
      sync: sync,
      onOpenNote: _openNote,
      onOpenTask: _openTask,
      onOpenCalendar: _openCalendar,
      onOpenInboxItem: (item) {
        unawaited(_selectDest(AppleDestination.stream).then((_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _streamKey.currentState?.openSearchResult(item);
          });
        }));
      },
    );
  }

  Future<void> _quickCreate() async {
    final sync = _sync;
    if (sync == null) return;
    final action = await showAppleQuickCreateSheet(context);
    if (action == null || !mounted) return;
    switch (action) {
      case M3CreateAction.note:
        final title = await showAppleTextPrompt(
          context: context,
          title: context.t('新建笔记页面', 'New Note'),
          hint: context.t('输入页面标题…', 'Page title…'),
          confirmLabel: context.t('创建', 'Create'),
        );
        if (title != null && mounted) {
          final item = await sync.createNote(title: title);
          if (mounted) _openNote(item);
        }
      case M3CreateAction.task:
        final res = await showM3QuickTaskSheet(context);
        if (res != null && mounted) {
          final item = await sync.createTask(title: res.title);
          if (res.dueAt != null || res.importance != TaskImportance.none) {
            final t = TaskRecord.fromItem(item);
            if (res.dueAt != null) {
              t.dueAt = res.dueAt;
              t.allDay = true;
            }
            t.importance = res.importance;
            await sync.enqueueUpdate(item.id, payload: t.toPayload());
          }
          if (mounted) {
            if (res.openDetail) {
              _openTask(item);
            } else {
              setState(() => _dest = AppleDestination.tasks);
            }
          }
        }
      case M3CreateAction.event:
        await _createCal(sync, CalendarRole.event);
      case M3CreateAction.countdown:
        await _createCal(sync, CalendarRole.countdown);
      case M3CreateAction.subscription:
        await _createCal(sync, CalendarRole.subscription);
      case M3CreateAction.uploadFile:
        final msg = await sync.pickAndUploadFiles();
        if (msg != null && mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
        }
      case M3CreateAction.folder:
        final name = await showAppleTextPrompt(
          context: context,
          title: context.t('新建文件夹', 'New Folder'),
          hint: context.t('输入文件夹名称…', 'Folder name…'),
          confirmLabel: context.t('创建', 'Create'),
        );
        if (name != null && mounted) {
          await sync.createFolder(name: name);
          if (mounted) setState(() => _dest = AppleDestination.stream);
        }
    }
  }

  Future<void> _createCal(SyncController sync, CalendarRole role) async {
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
    if (mounted) _openCalendar(item);
  }

  Widget? _activeEditorWidget() {
    final sync = _sync;
    if (sync == null || _editorStack.isEmpty) return null;
    final top = _editorStack.last;
    final item = sync.items[top.itemId];
    if (item == null || item.lifecycle != Lifecycle.active) return null;
    return switch (top.kind) {
      _AppleEditorKind.note => PageEditor(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popEditor(top.itemId),
        onOpenPage: (child) => _openNote(child, push: true),
        onQuickSwitch: () => unawaited(_openSearch()),
      ),
      _AppleEditorKind.task => M3TaskEditorPage(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popEditor(top.itemId),
      ),
      _AppleEditorKind.schedule => M3ScheduleEditorPage(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popEditor(top.itemId),
      ),
    };
  }

  Widget _currentPage() {
    return switch (_dest) {
      AppleDestination.today => AppleTodayPage(
        onOpenSchedule: (tab) {
          setState(() {
            _pendingScheduleTab = tab;
            _dest = AppleDestination.schedule;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scheduleKey.currentState?.setTab(tab, focusToday: tab == M3ScheduleTab.month);
          });
        },
        onOpenTasks: (list) {
          setState(() {
            _pendingTaskList = list;
            _dest = AppleDestination.tasks;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _tasksKey.currentState?.setSmartList(list);
          });
        },
        onOpenStream: () => setState(() => _dest = AppleDestination.stream),
        onOpenFiles: () => setState(() => _dest = AppleDestination.files),
        onOpenNote: _openNote,
        onOpenTask: _openTask,
        onOpenCalendar: _openCalendar,
        onQuickCreate: () => unawaited(_quickCreate()),
      ),
      AppleDestination.stream => AppleStreamPage(
        key: _streamKey,
        onOpenNote: _openNote,
        onOpenTask: _openTask,
      ),
      AppleDestination.tasks => AppleTasksPage(
        key: _tasksKey,
        initialList: _pendingTaskList,
        onOpenTask: _openTask,
      ),
      AppleDestination.schedule => AppleSchedulePage(
        key: _scheduleKey,
        initialTab: _pendingScheduleTab,
        onOpenItem: _openCalendar,
      ),
      AppleDestination.files => const AppleFilesPage(),
      AppleDestination.trash => AppleTrashPage(key: _trashKey),
      AppleDestination.settings => const AppleSettingsPage(),
    };
  }

  List<({AppleDestination dest, IconData icon, IconData selectedIcon, String label})> _primaryDests(BuildContext context) => [
    (dest: AppleDestination.today, icon: CupertinoIcons.sun_max, selectedIcon: CupertinoIcons.sun_max_fill, label: context.t('今日', 'Today')),
    (dest: AppleDestination.stream, icon: CupertinoIcons.tray, selectedIcon: CupertinoIcons.tray_fill, label: context.t('信息流', 'Stream')),
    (dest: AppleDestination.tasks, icon: CupertinoIcons.checkmark_circle, selectedIcon: CupertinoIcons.checkmark_circle_fill, label: context.t('任务', 'Reminders')),
    (dest: AppleDestination.schedule, icon: CupertinoIcons.calendar, selectedIcon: CupertinoIcons.calendar, label: context.t('日程', 'Calendar')),
    (dest: AppleDestination.files, icon: CupertinoIcons.folder, selectedIcon: CupertinoIcons.folder_fill, label: context.t('文件', 'Files')),
  ];

  String _destTitle(BuildContext context, AppleDestination d) => switch (d) {
    AppleDestination.today => context.t('今日', 'Today'),
    AppleDestination.stream => context.t('信息流', 'Stream'),
    AppleDestination.tasks => context.t('提醒任务', 'Reminders'),
    AppleDestination.schedule => context.t('日历日程', 'Calendar'),
    AppleDestination.files => context.t('文件', 'Files'),
    AppleDestination.trash => context.t('最近删除', 'Recently Deleted'),
    AppleDestination.settings => context.t('设置', 'Settings'),
  };

  ({int streamUnread, int openTasks, int trashCount}) _navCounts(SyncController? sync) {
    if (sync == null) return (streamUnread: 0, openTasks: 0, trashCount: 0);
    var streamUnread = 0;
    var openTasks = 0;
    for (final item in sync.items.values) {
      if (item.lifecycle != Lifecycle.active) continue;
      if (item.type == 'profile' || item.type == 'block' || isTemplate(item)) continue;
      if (TaskRecord.isTaskItem(item)) {
        if (TaskRecord.fromItem(item).isOpen) openTasks++;
      } else if (!isCalendarType(item.type)) {
        if (sync.itemAppearsUnread(item)) streamUnread++;
      }
    }
    return (
      streamUnread: streamUnread,
      openTasks: openTasks,
      trashCount: selectTrashItems(items: sync.items.values).length,
    );
  }

  Widget? _statusBanner(BuildContext context) {
    final sync = _sync;
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    if (sync != null && sync.pinChallenge != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: AppleCard(
          color: pal.red.withValues(alpha: pal.isDark ? 0.22 : 0.10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              Icon(CupertinoIcons.shield_slash_fill, color: pal.red, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(context.t('服务器指纹已变更，同步已暂停。', 'Server fingerprint changed.'), style: tt.bodySmall)),
              AppleButton(height: 30, label: context.t('信任', 'Trust'), onPressed: sync.acceptNewPin),
            ],
          ),
        ),
      );
    }
    if (sync != null && sync.authExpired) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: AppleCard(
          color: pal.red.withValues(alpha: pal.isDark ? 0.22 : 0.10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              Icon(CupertinoIcons.lock_fill, color: pal.red, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(context.t('登录会话已过期，请重新登录。', 'Session expired. Sign in again.'), style: tt.bodySmall)),
              AppleButton(height: 30, label: context.t('重新登录', 'Sign In'), onPressed: () => unawaited(sync.logout())),
            ],
          ),
        ),
      );
    }
    final updater = UpdateService.instance;
    if (updater.phase == UpdatePhase.available && !updater.bannerDismissed && updater.available != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: AppleCard(
          color: pal.accentTint,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              Icon(CupertinoIcons.arrow_down_circle_fill, color: pal.accent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.t('发现新版本 v${updater.available!.version}', 'SyncNotes v${updater.available!.version} available'),
                  style: tt.bodySmall,
                ),
              ),
              AppleButton(tone: AppleButtonTone.plain, height: 30, label: context.t('稍后', 'Later'), onPressed: updater.dismissBanner),
              const SizedBox(width: 6),
              AppleButton(height: 30, label: context.t('立即更新', 'Update'), onPressed: () => unawaited(updater.applyUpdate())),
            ],
          ),
        ),
      );
    }
    if (sync != null && sync.status == SyncStatus.offline) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: AppleCard(
          color: pal.orange.withValues(alpha: pal.isDark ? 0.22 : 0.12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              Icon(CupertinoIcons.wifi_slash, color: pal.orange, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(context.t('当前离线，修改会保存在本地。', 'Offline · edits queued locally.'), style: tt.bodySmall)),
              AppleButton(
                tone: AppleButtonTone.tinted,
                height: 30,
                label: context.t('重连', 'Reconnect'),
                onPressed: () => unawaited(sync.reconnect(manual: true)),
              ),
            ],
          ),
        ),
      );
    }
    return null;
  }

  /// Authentic macOS / iPadOS Source List Sidebar (frosted vibrancy on non-Windows,
  /// crisp matte on Windows).
  Widget _buildSidebar(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = _sync;
    final isDesk = AppleTokens.isDesktop(context);
    final expanded = isDesk && !_sidebarCollapsed;
    final primary = _primaryDests(context);
    final counts = _navCounts(sync);
    final targetW = expanded ? AppleTokens.sidebarExpanded : AppleTokens.sidebarCompact;

    int badgeFor(AppleDestination d) => switch (d) {
      AppleDestination.stream => counts.streamUnread,
      AppleDestination.tasks => counts.openTasks,
      AppleDestination.trash => counts.trashCount,
      _ => 0,
    };

    Widget rowItem({
      required Key key,
      required IconData icon,
      required IconData selectedIcon,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      int badge = 0,
    }) {
      if (!expanded) {
        return Tooltip(
          message: label,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(AppleTokens.rControl),
              onTap: onTap,
              child: Container(
                width: 44,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? pal.selected : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppleTokens.rControl),
                ),
                child: Icon(
                  selected ? selectedIcon : icon,
                  size: 19,
                  color: selected ? pal.accent : pal.secondaryLabel,
                ),
              ),
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Material(
          color: selected ? pal.selected : Colors.transparent,
          borderRadius: BorderRadius.circular(AppleTokens.rControl),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: key,
            hoverColor: pal.hover,
            onTap: onTap,
            child: SizedBox(
              height: 36,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      selected ? selectedIcon : icon,
                      size: 18,
                      color: selected ? pal.accent : pal.secondaryLabel,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OpticalText(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (tt.bodyMedium ?? const TextStyle(fontSize: 14)).copyWith(
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected ? pal.accent : pal.label,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (badge > 0)
                      OpticalText(
                        badge > 99 ? '99+' : '$badge',
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: (tt.labelSmall ?? const TextStyle(fontSize: 12)).copyWith(
                          color: selected ? pal.accent : pal.tertiaryLabel,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppleTokens.tabular,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return AnimatedContainer(
      key: const Key('appleSidebar'),
      duration: AppleMotion.duration(context, AppleMotion.standard),
      curve: AppleMotion.easeOut,
      width: targetW,
      child: AppleFrostSurface(
        tintColor: pal.sidebar,
        border: Border(right: BorderSide(color: pal.separator, width: 0.5)),
        child: SafeArea(
          right: false,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: targetW,
              maxWidth: targetW,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 10, vertical: 10),
                child: Column(
                  crossAxisAlignment: expanded ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
                  children: [
                    // macOS Top Sidebar Brand + Collapse Toggle
                    SizedBox(
                      height: 36,
                      child: Row(
                        mainAxisAlignment: expanded ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
                        children: [
                          if (expanded)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppleIconBadge(
                                  icon: CupertinoIcons.doc_text_fill,
                                  color: pal.accent,
                                  size: 24,
                                  iconSize: 13,
                                ),
                                const SizedBox(width: 8),
                                OpticalText(
                                  'SyncNotes',
                                  style: tt.titleMedium?.copyWith(color: pal.label, height: 1.2),
                                ),
                              ],
                            ),
                          if (isDesk)
                            IconButton(
                              key: const Key('appleSidebarToggle'),
                              tooltip: expanded ? context.t('收起侧栏', 'Collapse sidebar') : context.t('展开侧栏', 'Expand sidebar'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              icon: Icon(CupertinoIcons.sidebar_left, size: 18, color: pal.secondaryLabel),
                              onPressed: () => setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Quick Search pill (Spotlight)
                    if (expanded)
                      InkWell(
                        key: const Key('appleSidebarSearch'),
                        borderRadius: BorderRadius.circular(AppleTokens.rControl),
                        onTap: () => unawaited(_openSearch()),
                        child: Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: pal.fill,
                            borderRadius: BorderRadius.circular(AppleTokens.rControl),
                          ),
                          child: Row(
                            children: [
                              Icon(CupertinoIcons.search, size: 15, color: pal.tertiaryLabel),
                              const SizedBox(width: 7),
                              Expanded(
                                child: OpticalText(
                                  context.t('搜索', 'Search'),
                                  style: tt.bodySmall?.copyWith(color: pal.tertiaryLabel, height: 1.2),
                                ),
                              ),
                              OpticalText(
                                '⌘K',
                                style: tt.labelSmall?.copyWith(color: pal.tertiaryLabel, height: 1.2),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      IconButton(
                        key: const Key('appleSidebarSearch'),
                        tooltip: context.t('搜索 (⌘K)', 'Search (⌘K)'),
                        icon: Icon(CupertinoIcons.search, size: 18, color: pal.secondaryLabel),
                        onPressed: () => unawaited(_openSearch()),
                      ),
                    const SizedBox(height: 14),
                    if (expanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                        child: Text(
                          context.t('工作区', 'WORKSPACE'),
                          style: tt.labelSmall?.copyWith(
                            fontSize: 11,
                            color: pal.tertiaryLabel,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    for (final d in primary)
                      rowItem(
                        key: Key('appleNav-${d.dest.name}'),
                        icon: d.icon,
                        selectedIcon: d.selectedIcon,
                        label: d.label,
                        selected: _dest == d.dest && _editorStack.isEmpty,
                        badge: badgeFor(d.dest),
                        onTap: () => unawaited(_selectDest(d.dest)),
                      ),
                    const SizedBox(height: 14),
                    if (expanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                        child: Text(
                          context.t('管理', 'MANAGE'),
                          style: tt.labelSmall?.copyWith(
                            fontSize: 11,
                            color: pal.tertiaryLabel,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    rowItem(
                      key: const Key('appleNav-trash'),
                      icon: CupertinoIcons.trash,
                      selectedIcon: CupertinoIcons.trash_fill,
                      label: context.t('最近删除', 'Recently Deleted'),
                      selected: _dest == AppleDestination.trash && _editorStack.isEmpty,
                      badge: counts.trashCount,
                      onTap: () => unawaited(_selectDest(AppleDestination.trash)),
                    ),
                    rowItem(
                      key: const Key('appleNav-settings'),
                      icon: CupertinoIcons.gear,
                      selectedIcon: CupertinoIcons.gear_solid,
                      label: context.t('设置', 'Settings'),
                      selected: _dest == AppleDestination.settings && _editorStack.isEmpty,
                      onTap: () => unawaited(_selectDest(AppleDestination.settings)),
                    ),
                    const Spacer(),
                    if (sync != null)
                      expanded
                          ? Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                              decoration: BoxDecoration(
                                color: pal.card,
                                borderRadius: BorderRadius.circular(AppleTokens.rControl),
                                border: Border.all(color: pal.stroke, width: 0.5),
                              ),
                              child: Row(
                                children: [
                                  UserAvatar(
                                    username: sync.session?.username,
                                    avatarBytes: sync.userAvatarBytes,
                                    avatarColorHex: sync.userAvatarColor,
                                    size: 28,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      sync.session?.username ?? '—',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.labelLarge,
                                    ),
                                  ),
                                  AppleSyncPill(sync: sync, compact: true),
                                ],
                              ),
                            )
                          : Tooltip(
                              message: sync.session?.username ?? '',
                              child: UserAvatar(
                                username: sync.session?.username,
                                avatarBytes: sync.userAvatarBytes,
                                avatarColorHex: sync.userAvatarColor,
                                size: 30,
                              ),
                            ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Authentic macOS 52px Unified Frosted Toolbar.
  Widget _buildDesktopToolbar(BuildContext context, {required bool showingEditor}) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppleFrostSurface(
      tintColor: pal.card,
      border: Border(bottom: BorderSide(color: pal.separator, width: 0.5)),
      child: SizedBox(
        height: AppleTokens.toolbarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              OpticalText(
                showingEditor ? context.t('编辑详情', 'Editor') : _destTitle(context, _dest),
                style: tt.titleMedium?.copyWith(color: pal.label, height: 1.2),
              ),
              const Spacer(),
              IconButton(
                tooltip: context.t('新建内容', 'New'),
                icon: Icon(CupertinoIcons.plus, size: 19, color: pal.accent),
                onPressed: () => unawaited(_quickCreate()),
              ),
              IconButton(
                tooltip: context.t('搜索 (⌘K)', 'Search'),
                icon: Icon(CupertinoIcons.search, size: 18, color: pal.secondaryLabel),
                onPressed: () => unawaited(_openSearch()),
              ),
              IconButton(
                tooltip: isDark ? context.t('浅色模式', 'Light mode') : context.t('深色模式', 'Dark mode'),
                icon: Icon(
                  isDark ? CupertinoIcons.sun_max : CupertinoIcons.moon,
                  size: 18,
                  color: pal.secondaryLabel,
                ),
                onPressed: () => app?.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Authentic iOS Mobile Frosted Top Navigation Bar + Frosted 5-Tab Bottom Tab Bar.
  Widget _buildMobileLayout(BuildContext context, Widget? banner) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final sync = _sync;
    final primary = _primaryDests(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        Column(
          children: [
            AppleFrostSurface(
              tintColor: pal.sidebar,
              border: Border(bottom: BorderSide(color: pal.separator, width: 0.5)),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        if (sync != null)
                          InkWell(
                            key: const Key('appleMobileSettingsBtn'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => unawaited(_selectDest(AppleDestination.settings)),
                            child: UserAvatar(
                              username: sync.session?.username,
                              avatarBytes: sync.userAvatarBytes,
                              avatarColorHex: sync.userAvatarColor,
                              size: 30,
                            ),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OpticalText(
                            _destTitle(context, _dest),
                            style: tt.titleLarge?.copyWith(color: pal.label, height: 1.2),
                          ),
                        ),
                        if (sync != null) AppleSyncPill(sync: sync, compact: true),
                        IconButton(
                          tooltip: context.t('搜索', 'Search'),
                          icon: Icon(CupertinoIcons.search, size: 19, color: pal.accent),
                          onPressed: () => unawaited(_openSearch()),
                        ),
                        IconButton(
                          key: const Key('appleMobileComposeBtn'),
                          tooltip: context.t('新建', 'New'),
                          icon: Icon(CupertinoIcons.plus_circle_fill, size: 22, color: pal.accent),
                          onPressed: () => unawaited(_quickCreate()),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            ?banner,
            Expanded(child: _currentPage()),
          ],
        ),
        // Authentic iOS Frosted Bottom Tab Bar (zero floating Material FAB!)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AppleFrostSurface(
            key: const Key('appleMobileTabBar'),
            tintColor: pal.sidebar,
            border: Border(top: BorderSide(color: pal.separator, width: 0.5)),
            child: Padding(
              padding: EdgeInsets.only(bottom: safeBottom),
              child: SizedBox(
                height: AppleTokens.tabBarHeight,
                child: Row(
                  children: [
                    for (final d in primary)
                      Expanded(
                        child: InkWell(
                          key: Key('appleTab-${d.dest.name}'),
                          onTap: () => unawaited(_selectDest(d.dest)),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _dest == d.dest ? d.selectedIcon : d.icon,
                                size: 22,
                                color: _dest == d.dest ? pal.accent : pal.secondaryLabel,
                              ),
                              const SizedBox(height: 2),
                              OpticalText(
                                d.label,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: _dest == d.dest ? FontWeight.w600 : FontWeight.w500,
                                  color: _dest == d.dest ? pal.accent : pal.secondaryLabel,
                                  height: 1.15,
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
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final compact = AppleTokens.isCompact(context);
    final sync = _sync;
    final editor = _activeEditorWidget();
    final banner = _statusBanner(context);

    Widget content;
    if (compact) {
      content = editor ?? _buildMobileLayout(context, banner);
    } else {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSidebar(context),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (editor == null) _buildDesktopToolbar(context, showingEditor: false),
                if (banner != null && editor == null) banner,
                Expanded(child: editor ?? _currentPage()),
              ],
            ),
          ),
        ],
      );
    }

    final wallpaperPath = sync?.appSettings.wallpaperPath;
    Widget shell = Scaffold(
      key: const Key('appleWorkspaceShell'),
      backgroundColor: pal.canvas,
      body: WallpaperLayer(
        path: wallpaperPath,
        color: pal.canvas,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => unawaited(_openSearch()),
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => unawaited(_openSearch()),
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (_editorStack.isNotEmpty && !_isTypingText()) unawaited(_handleBack());
            },
          },
          child: Focus(autofocus: true, child: content),
        ),
      ),
    );

    if (sync != null) {
      shell = FileDropZone(
        sync: sync,
        child: shell,
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => unawaited(_onBackPressed(didPop)),
      child: shell,
    );
  }
}
