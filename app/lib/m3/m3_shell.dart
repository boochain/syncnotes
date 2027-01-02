import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../calendar/dates.dart';
import '../calendar/lunar.dart';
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
import '../tasks/model.dart';
import '../update/updater.dart';
import '../widgets/back_scope.dart';
import '../widgets/file_drop.dart';
import '../widgets/ui.dart';
import '../widgets/user_avatar.dart';
import '../widgets/wallpaper.dart';
import 'm3_components.dart';
import 'm3_theme.dart';
import 'pages/m3_files_page.dart';
import 'pages/m3_schedule_page.dart';
import 'pages/m3_settings_page.dart';
import 'pages/m3_stream_page.dart';
import 'pages/m3_tasks_page.dart';
import 'pages/m3_today_page.dart';
import 'pages/m3_trash_page.dart';

enum M3Destination { today, stream, tasks, schedule, files, trash, settings }

enum _M3EditorKind { note, task, schedule }

class _M3EditorEntry {
  _M3EditorEntry({required this.kind, required this.itemId}) : key = GlobalKey();
  final _M3EditorKind kind;
  final String itemId;
  final GlobalKey key;
}

/// From-scratch Google Material 3 Expressive adaptive workspace shell:
/// - Desktop (>= 1080px): Collapsible Expressive Navigation Rail/Drawer + Search Pill + Extended FAB
/// - Tablet (640-1079px): Compact M3 Navigation Rail + Squircle FAB
/// - Mobile (< 640px): Frosted Glass Floating Top Bar + Frosted Pill Bottom Dock + Detached FAB
/// - Dedicated full-screen (mobile) / full right-pane (desktop) editors
class M3WorkspaceShell extends StatefulWidget {
  const M3WorkspaceShell({super.key});

  @override
  State<M3WorkspaceShell> createState() => _M3WorkspaceShellState();
}

class _M3WorkspaceShellState extends State<M3WorkspaceShell> with WidgetsBindingObserver {
  M3Destination _dest = M3Destination.today;
  final _editorStack = <_M3EditorEntry>[];
  final _streamKey = GlobalKey<M3StreamPageState>();
  final _tasksKey = GlobalKey<M3TasksPageState>();
  final _scheduleKey = GlobalKey<M3SchedulePageState>();
  final _trashKey = GlobalKey<M3TrashPageState>();
  SmartList? _pendingTaskList;
  M3ScheduleTab? _pendingScheduleTab;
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
    if (sink != null) {
      calendarReminders.attachSink(sink);
    }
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

  Future<void> _onBackPressed(bool didPop) async {
    if (didPop) return;
    if (_editorStack.isNotEmpty || _dest != M3Destination.today) {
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
    // Prune editor stack if active item was trashed locally or remotely.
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
      if (_editorStack.isNotEmpty) {
        _editorStack.removeLast();
      }
    });
  }

  Future<void> _flushTopEditor() async {
    if (_editorStack.isEmpty) return;
    final st = _editorStack.last.key.currentState;
    if (st is PageEditorState) await st.flush();
    if (st is M3TaskEditorPageState) await st.flush();
    if (st is M3ScheduleEditorPageState) await st.flush();
  }

  Future<void> _selectDest(M3Destination d) async {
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

  void _openNote(Item item, {bool push = false}) {
    unawaited(_openEditor(_M3EditorKind.note, item.id, push: push));
  }

  void _openTask(Item item) {
    unawaited(_openEditor(_M3EditorKind.task, item.id));
  }

  void _openCalendar(Item item) {
    if (TaskRecord.isTaskItem(item)) {
      unawaited(_openEditor(_M3EditorKind.task, item.id));
    } else {
      unawaited(_openEditor(_M3EditorKind.schedule, item.id));
    }
  }

  Future<void> _openEditor(_M3EditorKind kind, String itemId, {bool push = false}) async {
    await _flushTopEditor();
    if (!mounted) return;
    setState(() {
      if (!push) {
        _editorStack.clear();
      } else {
        _editorStack.removeWhere((e) => e.kind == kind && e.itemId == itemId);
      }
      _editorStack.add(_M3EditorEntry(kind: kind, itemId: itemId));
    });
  }

  Future<bool> _handleBack() async {
    if (_editorStack.isNotEmpty) {
      final topId = _editorStack.last.itemId;
      await _flushTopEditor();
      _popEditor(topId);
      return true;
    }
    if (_dest == M3Destination.stream && (_streamKey.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_dest == M3Destination.trash && (_trashKey.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_dest != M3Destination.today) {
      setState(() => _dest = M3Destination.today);
      return true;
    }
    return false;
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
    await showM3WorkspaceSearch(
      context: context,
      sync: sync,
      onOpenNote: _openNote,
      onOpenTask: _openTask,
      onOpenCalendar: _openCalendar,
      onOpenInboxItem: (item) {
        unawaited(_selectDest(M3Destination.stream).then((_) {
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
    final action = await showM3QuickCreateSheet(context);
    if (action == null || !mounted) return;
    switch (action) {
      case M3CreateAction.note:
        final title = await showM3TextPrompt(
          context: context,
          icon: Icons.article_outlined,
          title: context.t('新建笔记页面', 'New note page'),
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
              setState(() => _dest = M3Destination.tasks);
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
        final name = await showM3TextPrompt(
          context: context,
          icon: Icons.create_new_folder_outlined,
          title: context.t('新建文件夹', 'New folder'),
          hint: context.t('输入文件夹名称…', 'Folder name…'),
          confirmLabel: context.t('创建', 'Create'),
        );
        if (name != null && mounted) {
          await sync.createFolder(name: name);
          if (mounted) setState(() => _dest = M3Destination.stream);
        }
    }
  }

  Future<void> _createCal(SyncController sync, CalendarRole role) async {
    final today = dateOnly(DateTime.now());
    final start = role == CalendarRole.countdown ? addDays(today, 1) : today;
    final title = switch (role) {
      CalendarRole.event => context.t('新的日程', 'New event'),
      CalendarRole.countdown => context.t('新的倒计时', 'New countdown'),
      CalendarRole.important => context.t('新的重要日期', 'New important date'),
      CalendarRole.subscription => context.t('新的周期订阅', 'New subscription'),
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
      _M3EditorKind.note => PageEditor(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popEditor(top.itemId),
        onOpenPage: (child) => _openNote(child, push: true),
        onQuickSwitch: () => unawaited(_openSearch()),
      ),
      _M3EditorKind.task => M3TaskEditorPage(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popEditor(top.itemId),
      ),
      _M3EditorKind.schedule => M3ScheduleEditorPage(
        key: top.key,
        sync: sync,
        item: item,
        onClose: () => _popEditor(top.itemId),
      ),
    };
  }

  Widget _currentPage() {
    return switch (_dest) {
      M3Destination.today => M3TodayPage(
        onOpenSchedule: (tab) {
          setState(() {
            _pendingScheduleTab = tab;
            _dest = M3Destination.schedule;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _scheduleKey.currentState?.setTab(tab, focusToday: tab == M3ScheduleTab.month);
          });
        },
        onOpenTasks: (list) {
          setState(() {
            _pendingTaskList = list;
            _dest = M3Destination.tasks;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _tasksKey.currentState?.setSmartList(list);
          });
        },
        onOpenStream: () => setState(() => _dest = M3Destination.stream),
        onOpenFiles: () => setState(() => _dest = M3Destination.files),
        onOpenNote: _openNote,
        onOpenTask: _openTask,
        onOpenCalendar: _openCalendar,
        onQuickCreate: () => unawaited(_quickCreate()),
      ),
      M3Destination.stream => M3StreamPage(
        key: _streamKey,
        onOpenNote: _openNote,
        onOpenTask: _openTask,
      ),
      M3Destination.tasks => M3TasksPage(
        key: _tasksKey,
        initialList: _pendingTaskList,
        onOpenTask: _openTask,
      ),
      M3Destination.schedule => M3SchedulePage(
        key: _scheduleKey,
        initialTab: _pendingScheduleTab,
        onOpenItem: _openCalendar,
      ),
      M3Destination.files => const M3FilesPage(),
      M3Destination.trash => M3TrashPage(key: _trashKey),
      M3Destination.settings => const M3SettingsPage(),
    };
  }

  List<({M3Destination dest, IconData icon, IconData selectedIcon, String label})> _primaryDests(BuildContext context) => [
    (dest: M3Destination.today, icon: Icons.wb_sunny_outlined, selectedIcon: Icons.wb_sunny_rounded, label: context.t('今日', 'Today')),
    (dest: M3Destination.stream, icon: Icons.inbox_outlined, selectedIcon: Icons.inbox_rounded, label: context.t('信息流', 'Stream')),
    (dest: M3Destination.tasks, icon: Icons.task_alt_outlined, selectedIcon: Icons.task_alt_rounded, label: context.t('任务', 'Tasks')),
    (dest: M3Destination.schedule, icon: Icons.calendar_month_outlined, selectedIcon: Icons.calendar_month_rounded, label: context.t('日程', 'Schedule')),
    (dest: M3Destination.files, icon: Icons.folder_outlined, selectedIcon: Icons.folder_rounded, label: context.t('文件', 'Files')),
  ];

  Widget? _statusBanner(BuildContext context) {
    final sync = _sync;
    final scheme = Theme.of(context).colorScheme;
    if (sync != null && sync.pinChallenge != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: M3ExpressiveCard(
          color: scheme.errorContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.shield_outlined, color: scheme.onErrorContainer, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.t('服务器指纹已变更，同步已暂停保护。', 'Server fingerprint changed. Sync paused.'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
                ),
              ),
              FilledButton(
                onPressed: sync.acceptNewPin,
                child: Text(context.t('信任新指纹', 'Trust')),
              ),
            ],
          ),
        ),
      );
    }
    if (sync != null && sync.authExpired) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: M3ExpressiveCard(
          color: scheme.errorContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.lock_clock_outlined, color: scheme.onErrorContainer, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.t('登录会话已过期，请重新登录以恢复同步。', 'Session expired. Sign in again to resume sync.'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
                ),
              ),
              FilledButton(
                onPressed: () => unawaited(sync.logout()),
                child: Text(context.t('重新登录', 'Sign in')),
              ),
            ],
          ),
        ),
      );
    }
    final updater = UpdateService.instance;
    if (updater.phase == UpdatePhase.available && !updater.bannerDismissed && updater.available != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: M3ExpressiveCard(
          color: scheme.primaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.system_update_outlined, color: scheme.onPrimaryContainer, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.t(
                    '发现新版本 v${updater.available!.version}，点击立即更新。',
                    'SyncNotes v${updater.available!.version} is available.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onPrimaryContainer),
                ),
              ),
              TextButton(
                onPressed: updater.dismissBanner,
                child: Text(context.t('稍后', 'Later')),
              ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: () => unawaited(updater.applyUpdate()),
                child: Text(context.t('立即更新', 'Update')),
              ),
            ],
          ),
        ),
      );
    }
    if (sync != null && sync.status == SyncStatus.offline) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: M3ExpressiveCard(
          color: scheme.tertiaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.cloud_off_rounded, color: scheme.onTertiaryContainer, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.t('当前离线，修改会保存在本地并自动重连。', 'Offline · edits are queued locally.'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onTertiaryContainer),
                ),
              ),
              FilledButton.tonal(
                onPressed: () => unawaited(sync.reconnect(manual: true)),
                child: Text(context.t('立即重连', 'Reconnect')),
              ),
            ],
          ),
        ),
      );
    }
    return null;
  }

  Widget _buildDesktopTopHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    final sync = _sync;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width;
    final tightTablet = width < 820;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Padding(
            padding: EdgeInsets.fromLTRB(tightTablet ? 16 : 28, 16, tightTablet ? 16 : 28, 8),
            child: Row(
              children: [
                // Brand Mark
                InkWell(
                  borderRadius: BorderRadius.circular(M3Tokens.rControl),
                  onTap: () => unawaited(_selectDest(M3Destination.today)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(Icons.shield_outlined, color: scheme.onPrimary, size: 20),
                      ),
                      if (!tightTablet) ...[
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('SyncNotes', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            Text(
                              context.t('端到端加密工作区', 'Encrypted workspace'),
                              style: tt.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: tightTablet ? 12 : 24),
                // Centered Global Search Pill (Ctrl+K)
                if (sync != null)
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Material(
                          color: scheme.surfaceContainerLow,
                          shape: StadiumBorder(
                            side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const Key('m3RailSearch'),
                            onTap: () => unawaited(_openSearch()),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                              child: Row(
                                children: [
                                  Icon(Icons.search_rounded, size: 18, color: scheme.onSurfaceVariant),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OpticalText(
                                      tightTablet
                                          ? context.t('搜索工作区…', 'Search…')
                                          : context.t('搜索速记、文档、任务或加密文件…', 'Search notes, tasks, or files…'),
                                      style: (tt.bodyMedium ?? const TextStyle(fontSize: 14)).copyWith(
                                        color: scheme.onSurfaceVariant,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                  if (!tightTablet)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: scheme.surfaceContainerHigh,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: OpticalText(
                                        'Ctrl+K',
                                        softWrap: false,
                                        overflow: TextOverflow.visible,
                                        style: (tt.labelSmall ?? const TextStyle(fontSize: 12)).copyWith(
                                          color: scheme.onSurfaceVariant,
                                          fontFeatures: M3Tokens.tabular,
                                          height: 1.15,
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
                  )
                else
                  const Spacer(),
                SizedBox(width: tightTablet ? 10 : 16),
                // Right Encrypted Sync Pill + Quick Actions + Avatar
                if (sync != null) ...[
                  M3SyncPill(sync: sync, compact: tightTablet),
                  const SizedBox(width: 8),
                ],
                IconButton(
                  key: const Key('m3Nav-trash'),
                  tooltip: context.t('回收站', 'Trash'),
                  style: IconButton.styleFrom(
                    backgroundColor: _dest == M3Destination.trash && _editorStack.isEmpty
                        ? scheme.primaryContainer
                        : scheme.surfaceContainerLow,
                    foregroundColor: _dest == M3Destination.trash && _editorStack.isEmpty
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  icon: Icon(
                    _dest == M3Destination.trash ? Icons.delete_rounded : Icons.delete_outline_rounded,
                    size: 19,
                  ),
                  onPressed: () => unawaited(_selectDest(M3Destination.trash)),
                ),
                const SizedBox(width: 6),
                IconButton(
                  key: const Key('m3ThemeToggle'),
                  tooltip: isDark ? context.t('切换到浅色', 'Light theme') : context.t('切换到深色', 'Dark theme'),
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerLow,
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 19),
                  onPressed: () => app?.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark),
                ),
                if (sync != null) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => unawaited(_selectDest(M3Destination.settings)),
                    child: UserAvatar(
                      username: sync.session?.username,
                      avatarBytes: sync.userAvatarBytes,
                      avatarColorHex: sync.userAvatarColor,
                      size: 36,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopFloatingDock(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final width = MediaQuery.sizeOf(context).width;
    final tightDock = width < 820;
    final items = [
      ..._primaryDests(context),
      (
        dest: M3Destination.settings,
        label: context.t('设置', 'Settings'),
        icon: Icons.tune_rounded,
        selectedIcon: Icons.tune_rounded,
      ),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                M3FrostedSurface(
                  key: const Key('m3FloatingDock'),
                  borderRadius: BorderRadius.circular(M3Tokens.rPill),
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final d in items) ...[
                        Material(
                          color: _dest == d.dest && _editorStack.isEmpty
                              ? scheme.primaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(M3Tokens.rPill),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: Key('m3Nav-${d.dest.name}'),
                            onTap: () => unawaited(_selectDest(d.dest)),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: tightDock ? 12 : 16,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _dest == d.dest ? d.selectedIcon : d.icon,
                                    size: 19,
                                    color: _dest == d.dest && _editorStack.isEmpty
                                        ? scheme.onPrimaryContainer
                                        : scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                  OpticalText(
                                    d.label,
                                    softWrap: false,
                                    overflow: TextOverflow.visible,
                                    style: (tt.labelLarge ?? const TextStyle(fontSize: 14)).copyWith(
                                      fontSize: tightDock ? 13 : 14,
                                      fontWeight: _dest == d.dest ? FontWeight.w600 : FontWeight.w500,
                                      color: _dest == d.dest && _editorStack.isEmpty
                                          ? scheme.onPrimaryContainer
                                          : scheme.onSurfaceVariant,
                                      height: 1.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_sync != null) ...[
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 52,
                    height: 52,
                    child: FloatingActionButton(
                      heroTag: null,
                      key: const Key('m3RailFab'),
                      tooltip: context.t('新建', 'Create'),
                      onPressed: () => unawaited(_quickCreate()),
                      child: const Icon(Icons.edit_square, size: 22),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileTopBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final app = context.findAncestorStateOfType<SyncNotesAppState>();
    final sync = _sync;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final todayLunar = lunarCellLabel(DateTime.now()) ?? '';
    final title = switch (_dest) {
      M3Destination.today =>
        todayLunar.isNotEmpty ? context.t('今日 · $todayLunar', 'Today') : context.t('今日', 'Today'),
      M3Destination.stream => context.t('信息流', 'Stream'),
      M3Destination.tasks => context.t('任务', 'Tasks'),
      M3Destination.schedule => context.t('日程', 'Schedule'),
      M3Destination.files => context.t('文件', 'Files'),
      M3Destination.trash => context.t('回收站', 'Trash'),
      M3Destination.settings => context.t('设置', 'Settings'),
    };
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        child: M3FrostedSurface(
          borderRadius: BorderRadius.circular(M3Tokens.rPill),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.shield_outlined, color: scheme.onPrimary, size: 16),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (sync != null) ...[
                M3SyncPill(sync: sync, compact: true),
                const SizedBox(width: 2),
              ],
              IconButton(
                key: const Key('m3MobileSearch'),
                tooltip: context.t('搜索', 'Search'),
                icon: const Icon(Icons.search_rounded, size: 19),
                visualDensity: VisualDensity.compact,
                onPressed: () => unawaited(_openSearch()),
              ),
              PopupMenuButton<String>(
                key: const Key('m3MobileMore'),
                icon: const Icon(Icons.more_vert_rounded, size: 19),
                onSelected: (v) {
                  if (v == 'trash') unawaited(_selectDest(M3Destination.trash));
                  if (v == 'settings') unawaited(_selectDest(M3Destination.settings));
                  if (v == 'theme') app?.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'trash',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.delete_outline_rounded),
                      title: Text(ctx.t('回收站', 'Trash')),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'settings',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.settings_outlined),
                      title: Text(ctx.t('设置与界面切换', 'Settings & UI Mode')),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'theme',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                      title: Text(isDark ? ctx.t('切换到浅色', 'Light theme') : ctx.t('切换到深色', 'Dark theme')),
                    ),
                  ),
                ],
              ),
              if (sync != null)
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => unawaited(_selectDest(M3Destination.settings)),
                  child: UserAvatar(
                    username: sync.session?.username,
                    avatarBytes: sync.userAvatarBytes,
                    avatarColorHex: sync.userAvatarColor,
                    size: 28,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileFloatingDock(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = _primaryDests(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Row(
          children: [
            Expanded(
              child: M3FrostedSurface(
                key: const Key('m3FloatingDock'),
                borderRadius: BorderRadius.circular(M3Tokens.rPill),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final d in primary)
                      Expanded(
                        child: InkWell(
                          key: Key('m3Dock-${d.dest.name}'),
                          borderRadius: BorderRadius.circular(M3Tokens.rPill),
                          onTap: () => unawaited(_selectDest(d.dest)),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: _dest == d.dest ? scheme.primaryContainer : Colors.transparent,
                              borderRadius: BorderRadius.circular(M3Tokens.rPill),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _dest == d.dest ? d.selectedIcon : d.icon,
                                  size: 20,
                                  color: _dest == d.dest ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  d.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    fontSize: 12,
                                    fontWeight: _dest == d.dest ? FontWeight.w600 : FontWeight.w500,
                                    color: _dest == d.dest ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_sync != null) ...[
              const SizedBox(width: 10),
              FloatingActionButton(
                heroTag: null,
                key: const Key('m3MobileFab'),
                onPressed: () => unawaited(_quickCreate()),
                child: const Icon(Icons.edit_square, size: 22),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = M3Tokens.isCompact(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 100;
    final editor = _activeEditorWidget();
    final banner = _statusBanner(context);
    final wallPath = _sync?.appSettings.wallpaperPath;

    Widget contentArea = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: KeyedSubtree(
        key: ValueKey(_dest),
        child: _currentPage(),
      ),
    );

    Widget body;
    if (editor != null) {
      // Dedicated full-canvas editor (full-screen on mobile, full workspace pane on desktop)
      body = editor;
    } else if (compact) {
      body = Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMobileTopBar(context),
              ?banner,
              Expanded(child: contentArea),
            ],
          ),
          if (!keyboardOpen)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildMobileFloatingDock(context),
            ),
        ],
      );
    } else {
      // Stitch M3 Expressive Desktop Canvas: Clean Top Header + Floating Frosted Pill Dock
      body = Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildDesktopTopHeader(context),
              ?banner,
              Expanded(child: contentArea),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildDesktopFloatingDock(context),
          ),
        ],
      );
    }

    final screenW = MediaQuery.sizeOf(context).width;
    final snackSide = compact ? 16.0 : ((screenW - 420) / 2).clamp(16.0, 600.0);
    final baseTheme = Theme.of(context);
    Widget shell = Theme(
      data: baseTheme.copyWith(
        snackBarTheme: baseTheme.snackBarTheme.copyWith(
          insetPadding: EdgeInsets.fromLTRB(snackSide, 0, snackSide, 100),
        ),
      ),
      child: Scaffold(
        key: const Key('m3WorkspaceShell'),
        body: WallpaperLayer(
          path: wallPath,
          color: baseTheme.colorScheme.surface,
          child: body,
        ),
      ),
    );

    // Drag-and-drop file upload anywhere on the workspace
    final sync = _sync;
    if (sync != null) {
      shell = FileDropZone(
        sync: sync,
        child: shell,
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => unawaited(_openSearch()),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => unawaited(_openSearch()),
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape &&
              !_isTypingText() &&
              (_editorStack.isNotEmpty || _dest != M3Destination.today)) {
            unawaited(_handleBack());
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) => unawaited(_onBackPressed(didPop)),
          child: shell,
        ),
      ),
    );
  }
}
