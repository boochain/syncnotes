import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
import '../tasks/actions.dart';
import '../tasks/lists.dart';
import '../tasks/model.dart';
import '../tasks/plan.dart';
import '../tasks/progress.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/item_card.dart';
import '../widgets/list_motion.dart';
import '../widgets/page_motion.dart';
import '../widgets/progress_ring.dart';
import '../widgets/shell_shortcuts.dart';
import '../widgets/stage.dart';
import '../widgets/ui.dart';
import '../widgets/wallpaper.dart';
import 'inbox_actions.dart';
import 'task_editor.dart';
import 'task_quick_add.dart';
import 'trash_page.dart';

class TasksPage extends StatefulWidget {
  const TasksPage({super.key, this.initialList, this.onOpenTask, this.onOpenSourcePage});

  final SmartList? initialList;
  final void Function(Item task, {bool push, Rect? origin})? onOpenTask;
  final void Function(Item page)? onOpenSourcePage;

  @override
  State<TasksPage> createState() => TasksPageState();
}

class TasksPageState extends State<TasksPage> {
  late SmartList _list = widget.initialList ?? SmartList.overview;

  void setList(SmartList list) {
    if (!mounted) return;
    setState(() => _list = list);
  }
  String? _tag;
  String _board = 'list';
  TaskSort _sort = TaskSort.importance;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  bool _searchOpen = false;
  final _motion = KeyedListMotion<TaskRecord>((t) => t.id);
  final _stack = <String>[];
  Rect? _openOrigin;
  final _editor = GlobalKey<TaskEditorState>();

  String? get openTaskId => _stack.isEmpty ? null : _stack.last;

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }

  void _closeSearch() {
    _search.clear();
    setState(() {
      _searchOpen = false;
      _query = '';
    });
  }

  @override
  void dispose() {
    _motion.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void openTask(Item item, {bool push = false}) {
    if (!TaskRecord.isTaskItem(item)) return;
    if (widget.onOpenTask != null) {
      final origin = push ? null : OpenOrigin.take();
      widget.onOpenTask!(item, push: push, origin: origin);
      return;
    }
    setState(() {
      if (push) {
        if (_stack.isEmpty || _stack.last != item.id) _stack.add(item.id);
        _openOrigin = null;
      } else {
        _stack
          ..clear()
          ..add(item.id);
        _openOrigin = OpenOrigin.take();
      }
    });
  }

  bool handleBack() {
    if (_stack.isEmpty) return false;
    if (_stack.length > 1) {
      unawaited(_editor.currentState?.flush());
      setState(() => _stack.removeLast());
      return true;
    }
    final ed = _editor.currentState;
    if (ed != null) {
      unawaited(ed.close());
    } else {
      setState(() => _stack.clear());
    }
    return true;
  }

  Future<void> _create(SyncController sync) async {
    final quick = await promptQuickTask(context);
    if (quick == null || quick.title.isEmpty || !mounted) return;
    final item = await sync.createTask(title: quick.title);
    if (quick.dueAt != null || quick.importance != TaskImportance.none || quick.recur != null) {
      final task = TaskRecord.fromItem(item);
      if (quick.dueAt != null) {
        task.dueAt = quick.dueAt;
        task.allDay = quick.allDay;
      }
      task.importance = quick.importance;
      if (quick.recur != null) setTaskRecur(task, quick.recur!);
      await sync.enqueueUpdate(item.id, payload: task.toPayload());
    }
    if (mounted && quick.openEditor) openTask(item);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final sync = AppScope.maybeOf(context);
    final openId = openTaskId;
    final openItem = openId == null ? null : sync?.items[openId];
    return CallbackShortcuts(
      bindings: offWebKeyBindings(LogicalKeyboardKey.keyF, _openSearch),
      child: Focus(
        child: PageFrame(
          pageKey: const Key('pageTasks'),
          child: OpenFromOrigin(
            open: openItem != null && sync != null,
            origin: _openOrigin,
            background: _dashboard(context, colors, sync),
            foreground: openItem != null && sync != null
                ? TaskEditor(
                    key: _editor,
                    sync: sync,
                    item: openItem,
                    onClose: () => setState(() => _stack.clear()),
                    onOpenTask: (task) => openTask(task, push: true),
                    onOpenSource: widget.onOpenSourcePage,
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Widget _dashboard(BuildContext context, AppColors colors, SyncController? sync) {
    final byId = sync == null ? <String, TaskRecord>{} : taskIndex(sync.items);
    final now = DateTime.now();
    final counts = overviewCounts(byId, now: now);
    final rows = selectTasks(byId: byId, list: _list, sort: _sort, query: _query, tag: _tag, now: now);
    final tags = allTaskTags(byId.values);
    final listCounts = {
      for (final l in SmartList.values)
        if (l != SmartList.overview) l: selectTasks(byId: byId, list: l, now: now).length,
    };
    void toggleTag(String t) => setState(() {
      _tag = _tag?.toLowerCase() == t.toLowerCase() ? null : t;
    });
    final wide = PageInsets.isWide(MediaQuery.sizeOf(context));
    final overWall = WallpaperScope.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final rail = constraints.maxWidth >= 640;
        final main = _taskMain(context, colors, sync, byId, counts, rows, wide: wide, rail: rail, now: now);
        if (!rail) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: overWall
                      ? Colors.transparent
                      : colors.background.withValues(alpha: colors.isDark ? 0.50 : 0.65),
                  border: Border(bottom: BorderSide(color: colors.separator)),
                ),
                child: SizedBox(
                  height: 40,
                  child: Stack(
                    children: [
                      ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(Space.m, 5, Space.xl, 5),
                        children: [
                          for (final list in _visibleLists)
                            Padding(
                              padding: const EdgeInsets.only(right: Space.xs + 2),
                              child: _RailItem(
                                key: Key('taskList-${list.name}'),
                                icon: _listIcon(list),
                                label: smartListLabel(list),
                                count: listCounts[list],
                                selected: _list == list,
                                danger: list == SmartList.overdue,
                                compact: true,
                                onTap: () => setState(() => _list = list),
                              ),
                            ),
                          if (tags.isNotEmpty || _tag != null) ...[
                            const SizedBox(width: Space.xs),
                            if (_tag != null && !tags.any((e) => e.$1.toLowerCase() == _tag!.toLowerCase()))
                              Padding(
                                padding: const EdgeInsets.only(right: Space.xs + 2),
                                child: _RailItem(
                                  key: Key('taskTag-${_tag!}'),
                                  icon: AppIcons.hash,
                                  label: _tag!,
                                  selected: true,
                                  compact: true,
                                  onTap: () => toggleTag(_tag!),
                                ),
                              ),
                            for (final (t, count) in tags)
                              Padding(
                                padding: const EdgeInsets.only(right: Space.xs + 2),
                                child: _RailItem(
                                  key: Key('taskTag-$t'),
                                  icon: AppIcons.hash,
                                  label: t,
                                  count: count,
                                  selected: _tag?.toLowerCase() == t.toLowerCase(),
                                  compact: true,
                                  onTap: () => toggleTag(t),
                                ),
                              ),
                          ],
                        ],
                      ),
                      if (!overWall)
                        Positioned(
                          top: 0,
                          bottom: 0,
                          right: 0,
                          width: 24,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    colors.background.withValues(alpha: 0),
                                    colors.background,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(child: main),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 184,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: overWall ? Colors.transparent : colors.sidebar,
                  border: overWall ? null : Border(right: BorderSide(color: colors.separator, width: 1)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Continuous top chrome matching the main workspace header.
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: overWall ? Colors.transparent : colors.sidebar,
                        border: Border(bottom: BorderSide(color: colors.separator)),
                      ),
                      child: SizedBox(
                        height: 60,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.m + 4),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              context.t('智能列表', 'Smart Lists'),
                              style: AppText.label.style.copyWith(color: colors.text3, fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(Space.s + 2, Space.m, Space.s + 2, Space.l),
                        children: [
                          for (final list in _visibleLists) ...[
                            if (list == SmartList.incomplete) const SizedBox(height: Space.m),
                            _RailItem(
                              key: Key('taskList-${list.name}'),
                              icon: _listIcon(list),
                              label: smartListLabel(list),
                              count: listCounts[list],
                              selected: _list == list,
                              danger: list == SmartList.overdue,
                              onTap: () => setState(() => _list = list),
                            ),
                          ],
                          if (tags.isNotEmpty || _tag != null) ...[
                            const SizedBox(height: Space.l),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(Space.s + 2, 0, Space.s + 2, Space.s),
                              child: Text(
                                context.t('标签', 'Tags'),
                                style: AppText.label.style.copyWith(color: colors.text3),
                              ),
                            ),
                            if (_tag != null && !tags.any((e) => e.$1.toLowerCase() == _tag!.toLowerCase()))
                              _RailItem(
                                key: Key('taskTag-${_tag!}'),
                                icon: AppIcons.hash,
                                label: _tag!,
                                selected: true,
                                onTap: () => toggleTag(_tag!),
                              ),
                            for (final (t, count) in tags)
                              _RailItem(
                                key: Key('taskTag-$t'),
                                icon: AppIcons.hash,
                                label: t,
                                count: count,
                                selected: _tag?.toLowerCase() == t.toLowerCase(),
                                onTap: () => toggleTag(t),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: main),
          ],
        );
      },
    );
  }

  static const _visibleLists = <SmartList>[
    SmartList.overview,
    SmartList.today,
    SmartList.upcoming,
    SmartList.overdue,
    SmartList.inProgress,
    SmartList.incomplete,
    SmartList.done,
    SmartList.milestone,
  ];

  static IconData _listIcon(SmartList list) => switch (list) {
    SmartList.overview => AppIcons.overview,
    SmartList.today => AppIcons.today,
    SmartList.upcoming => AppIcons.upcoming,
    SmartList.overdue => AppIcons.overdue,
    SmartList.inProgress => AppIcons.inProgress,
    SmartList.atRisk => AppIcons.atRisk,
    SmartList.incomplete => AppIcons.circle,
    SmartList.done => AppIcons.checkCircleOutline,
    SmartList.milestone => AppIcons.flag,
  };

  Widget _taskMain(
    BuildContext context,
    AppColors colors,
    SyncController? sync,
    Map<String, TaskRecord> byId,
    OverviewCounts counts,
    List<TaskRecord> rows, {
    required bool wide,
    required bool rail,
    required DateTime now,
  }) {
    final open = byId.values.where((t) => t.isOpen).length;
    final hPad = wide ? PageInsets.desktop : PageInsets.mobile;
    final m = Metrics.of(context);

    Widget wrapColumn(Widget child) {
      if (!wide) return child;
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: LayoutMax.tasksList),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );
    }

    final search = SizedBox(
      height: Sizes.input,
      child: TextField(
        key: const Key('taskSearch'),
        controller: _search,
        focusNode: _searchFocus,
        style: AppText.body.style.copyWith(color: colors.text, fontSize: 13.5),
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: context.t('搜索任务…', 'Search tasks…'),
          isDense: true,
          prefixIcon: Icon(AppIcons.search, size: 16),
          prefixIconConstraints: const BoxConstraints.tightFor(width: 34, height: Sizes.input),
          contentPadding: const EdgeInsets.only(right: Space.m),
          fillColor: paneFill(context, colors),
        ),
        onChanged: (v) => setState(() => _query = v),
      ),
    );
    final sort = PopupMenuButton<TaskSort>(
      key: const Key('taskSort'),
      tooltip: '${context.t('排序', 'Sort')}：${taskSortLabel(_sort)}',
      initialValue: _sort,
      onSelected: (v) => setState(() => _sort = v),
      itemBuilder: (context) => [
        for (final s in TaskSort.values)
          PopupMenuItem(
            value: s,
            height: m.rowOneLine,
            child: Text(context.isEn ? 'By ${taskSortLabel(s)}' : '按${taskSortLabel(s)}'),
          ),
      ],
      child: IgnorePointer(
        child: RoundIconButton(
          icon: AppIcons.sort,
          tooltip: '${context.t('排序', 'Sort')}：${taskSortLabel(_sort)}',
          onTap: () {},
        ),
      ),
    );
    final board = PillSegmented<String>(
      selected: _board,
      iconOnly: !rail,
      onChanged: (v) => setState(() => _board = v),
      segments: [
        Segment(key: const Key('taskBoard-list'), value: 'list', label: context.t('列表', 'List'), icon: AppIcons.viewList),
        Segment(key: const Key('taskBoard-gantt'), value: 'gantt', label: context.t('甘特', 'Gantt'), icon: AppIcons.viewTimeline),
        Segment(key: const Key('taskBoard-burndown'), value: 'burndown', label: context.t('燃尽', 'Burndown'), icon: AppIcons.viewBurndown),
      ],
    );
    final create = sync == null
        ? null
        : InkWell(
            key: const Key('taskCreate'),
            borderRadius: BorderRadius.circular(Radii.small),
            onTap: () => unawaited(_create(sync)),
            child: PrimaryActionChip(label: context.t('新建任务', 'New task'), compact: !wide),
          );
    final searchOpen = _searchOpen || _query.isNotEmpty;
    final hasTopPanel =
        _board == 'gantt' || _board == 'burndown' || (_list == SmartList.overview && sync != null && _board == 'list');

    final listBody = rows.isEmpty
        ? EmptyState(
            key: const Key('taskEmpty'),
            icon: sync == null ? AppIcons.lock : AppIcons.checkCircleOutline,
            title: sync == null
                ? context.t('登录后即可建立任务', 'Sign in to manage tasks')
                : (_query.isNotEmpty
                      ? context.t('没有匹配的任务', 'No matching tasks')
                      : context.t('${smartListLabel(_list)}里没有任务', 'No tasks in ${smartListLabel(_list)}')),
            message: sync == null
                ? null
                : context.t('还没有符合条件的任务。点「新建任务」添加一项，或把页面里的待办块加入任务仪表盘。', 'Click "New task" to create one, or track a page to-do block here.'),
            tint: 'task',
          )
        : Builder(
            builder: (context) {
              final drawn = _motion.merge(
                rows,
                rebuild: () {
                  if (mounted) setState(() {});
                },
                enabled: !Motion.reduced(context),
                scope: (_list, _sort, _query, _board, _tag),
              );
              return ListView.builder(
                padding: EdgeInsets.fromLTRB(hPad, hasTopPanel ? 0 : (wide ? Space.l : Space.m), hPad, Space.xl),
                itemCount: drawn.length,
                itemBuilder: (context, i) {
                  final d = drawn[i];
                  final leaving = _motion.isLeaving(d.key);
                  final entering = _motion.isEntering(d.key);
                  return wrapColumn(
                    MotionRow(
                      key: ValueKey('${d.key}${entering ? '#in' : ''}'),
                      entering: entering,
                      leaving: leaving,
                      onGone: () => _motion.gone(d.key),
                      child: _row(context, colors, sync!, byId, d.item, now),
                    ),
                  );
                },
              );
            },
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CenteredHeader(
          title: smartListLabel(_list),
          showTitle: wide,
          spreadNarrow: true,
          belowMaxWidth: LayoutMax.tasksList,
          status: Text(
            sync == null
                ? context.t('智能列表、加权进度、子任务与健康状态同步管理。', 'Smart lists, weighted progress, subtasks, and health tracking.')
                : (context.isEn
                      ? '$open open${counts.overdue > 0 ? ' · ${counts.overdue} overdue' : ''}${_tag != null ? ' · #$_tag' : ''}'
                      : '$open 项未完成${counts.overdue > 0 ? ' · ${counts.overdue} 项逾期' : ''}${_tag != null ? ' · #$_tag' : ''}'),
            key: const Key('taskStatus'),
          ),
          action: create,
          controls: sync == null
              ? const []
              : [
                  board,
                  if (wide || searchOpen)
                    RoundIconButton(
                      buttonKey: const Key('taskSearchToggle'),
                      icon: AppIcons.search,
                      tooltip: context.t('搜索（Ctrl F）', 'Search (Ctrl+F)'),
                      active: searchOpen,
                      onTap: searchOpen ? _closeSearch : _openSearch,
                    ),
                  sort,
                ],
          below: [
            if (sync != null && searchOpen)
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: search),
          ],
        ),
        if (_board == 'gantt') _panel(colors, hPad, wide, _gantt(colors, rows)),
        if (_board == 'burndown') _panel(colors, hPad, wide, _burndown(colors, sync, byId)),
        if (_list == SmartList.overview && sync != null && _board == 'list')
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, wide ? Space.l : Space.m, hPad, Space.m),
            child: wrapColumn(_overview(colors, counts, wide)),
          ),
        Expanded(child: listBody),
      ],
    );
  }

  Widget _panel(AppColors colors, double hPad, bool wide, Widget child) {
    final card = SurfaceCard(padding: const EdgeInsets.all(Space.l), child: child);
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, wide ? Space.l : Space.m, hPad, Space.m),
      child: wide
          ? Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: LayoutMax.tasksList),
                child: SizedBox(width: double.infinity, child: card),
              ),
            )
          : card,
    );
  }

  Widget _overview(AppColors colors, OverviewCounts c, bool wide) {
    Widget stat(String key, String label, int count, SmartList list, {bool danger = false, bool warn = false}) {
      final valueColor = count == 0
          ? colors.text3
          : (danger ? colors.danger : (warn ? colors.warning : colors.text));
      return Expanded(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key(key),
            borderRadius: BorderRadius.circular(Radii.medium),
            onTap: () => setState(() => _list = list),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.s),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$count',
                    maxLines: 1,
                    style: AppText.title.style.copyWith(
                      color: valueColor,
                      fontSize: 18,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.style.copyWith(color: colors.text2),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final stats = [
      stat('taskCard-overdue', context.t('逾期', 'Overdue'), c.overdue, SmartList.overdue, danger: true),
      stat('taskCard-today', context.t('今天', 'Today'), c.today, SmartList.today),
      stat('taskCard-inProgress', context.t('进行中', 'In progress'), c.inProgress, SmartList.inProgress),
      stat('taskCard-weekDone', context.t('本周完成', 'Done this week'), c.completedThisWeek, SmartList.done),
    ];
    final summaryText = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.t('总进度', 'Progress'), style: AppText.bodyStrong.style.copyWith(color: colors.text)),
        const SizedBox(height: 2),
        Text(
          c.totalActive == 0
              ? context.t('还没有任务', 'No tasks yet')
              : context.t('${c.doneCount}/${c.totalActive} 已完成', '${c.doneCount}/${c.totalActive} done'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppText.caption.style.copyWith(color: colors.text2),
        ),
      ],
    );

    if (!wide) {
      return SurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s + 2),
        child: Column(
          key: const Key('taskOverview'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ProgressRing(value: c.overallProgress, size: 30, showPercent: true, color: colors.accentFill),
                const SizedBox(width: Space.s + 2),
                Expanded(child: summaryText),
              ],
            ),
            const SizedBox(height: Space.s),
            Divider(height: 1, color: colors.separator),
            const SizedBox(height: Space.xxs),
            Row(children: stats),
          ],
        ),
      );
    }
    return SurfaceCard(
      padding: EdgeInsets.symmetric(horizontal: Metrics.desktop.rowPadH, vertical: Space.s + 2),
      child: Row(
        key: const Key('taskOverview'),
        children: [
          ProgressRing(value: c.overallProgress, size: 38, showPercent: true, color: colors.accentFill),
          const SizedBox(width: Space.m),
          summaryText,
          const SizedBox(width: Space.l),
          Container(width: 1, height: 34, color: colors.separator),
          const SizedBox(width: Space.m),
          Expanded(child: Row(children: stats)),
        ],
      ),
    );
  }

  Future<void> _toggleDone(SyncController sync, TaskRecord task) async {
    final was = task.isDone;
    await applyTaskStatus(sync, task.id, was ? TaskStatus.todo : TaskStatus.done);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        persist: false,
        duration: const Duration(seconds: 4),
        content: Text(
          was
              ? context.t('已标为未完成', 'Marked incomplete')
              : context.t(
                  '已完成「${task.title.isEmpty ? '（无标题）' : task.title}」',
                  'Completed "${task.title.isEmpty ? '(Untitled)' : task.title}"',
                ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          key: const Key('undoDone'),
          label: context.t('撤销', 'Undo'),
          onPressed: () => applyTaskStatus(sync, task.id, was ? TaskStatus.done : TaskStatus.todo),
        ),
      ),
    );
  }

  List<ItemMenuEntry> _taskMenu(SyncController sync, TaskRecord task) => [
    ItemMenuEntry(
      key: 'taskActionOpen',
      label: tr('打开', 'Open'),
      icon: AppIcons.open,
      onSelected: () {
        final item = sync.items[task.id];
        if (item != null) openTask(item);
      },
    ),
    ItemMenuEntry(
      key: 'taskActionDone',
      label: task.isDone ? tr('标为未完成', 'Mark incomplete') : tr('标为已完成', 'Mark complete'),
      icon: task.isDone ? AppIcons.undo : AppIcons.check,
      onSelected: () => _toggleDone(sync, task),
    ),
    ItemMenuEntry(
      key: 'taskActionTags',
      label: tr('标签', 'Tags'),
      icon: AppIcons.tag,
      onSelected: () async {
        if (!mounted) return;
        final tags = await showTagEditor(context: context, sync: sync, current: taskTags(task));
        if (tags != null) await sync.enqueueUpdate(task.id, payload: {'tags': tags});
      },
    ),
    ItemMenuEntry(
      key: 'taskActionTrash',
      label: tr('移入回收站', 'Move to Trash'),
      icon: AppIcons.trash(),
      danger: true,
      group: 1,
      onSelected: () async {
        await sync.trashItem(task.id);
        if (mounted) showTrashUndoBar(context, sync, [task.id]);
      },
    ),
  ];

  Widget _row(
    BuildContext context,
    AppColors colors,
    SyncController sync,
    Map<String, TaskRecord> byId,
    TaskRecord task,
    DateTime now,
  ) {
    final m = Metrics.of(context);
    final progress = taskProgress(task.id, byId);
    final health = taskHealth(task.id, byId);
    final closed = task.isDone || task.isCancelled;
    final overdue = health == TaskHealth.overdue && !closed;
    final urgent = task.importance == TaskImportance.urgent && !closed;
    final meta = <String>[
      if (task.dueAt != null) _dueLabel(task, now),
      if (task.importance != TaskImportance.none && !closed && !urgent) importanceLabel(task.importance),
      if (task.items.isNotEmpty)
        tr('子任务 ${task.items.where((i) => i.done).length}/${task.items.length}', 'Subtasks ${task.items.where((i) => i.done).length}/${task.items.length}'),
      if (task.milestone) tr('里程碑', 'Milestone'),
      for (final t in taskTags(task)) '#$t',
    ].take(3).toList();
    final ringColor = switch (health) {
      TaskHealth.done => colors.success,
      TaskHealth.overdue => colors.danger,
      _ => colors.accentFill,
    };
    final title = task.title.isEmpty ? tr('（无标题）', '(Untitled)') : task.title;

    return Padding(
      padding: EdgeInsets.only(bottom: m.cardGap),
      child: ItemCard(
        key: Key('taskRow-${task.id}'),
        done: task.isDone,
        pinnedAccent: task.milestone && !closed,
        menuTitle: title,
        semanticLabel: title,
        onTap: () {
          final item = sync.items[task.id];
          if (item != null) openTask(item);
        },
        onToggleDone: () => _toggleDone(sync, task),
        menuEntries: () => _taskMenu(sync, task),
        child: HoverReveal(
          builder: (rowCtx, hovered) {
            final showHoverActions = hoverCapable && hovered;
            final btnSize = m.trailing - 4;
            final restTrailing = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (urgent) ...[
                  Tooltip(
                    message: tr('紧急', 'Urgent'),
                    child: Semantics(
                      label: tr('紧急', 'Urgent'),
                      child: StatusDot(color: colors.danger, size: 6),
                    ),
                  ),
                  if (progress > 0 && !closed) const SizedBox(width: Space.xs + 2),
                ],
                if (progress > 0 && !closed) ...[
                  ProgressRing(value: progress, size: 14, color: ringColor),
                  const SizedBox(width: Space.xs + 2),
                  Text('${(progress * 100).round()}%', style: AppText.caption.style.copyWith(color: colors.text3)),
                ],
              ],
            );

            return ItemRowContent(
              lead: LeadIcon(
                key: Key('taskLead-${task.id}'),
                icon: task.milestone ? AppIcons.flag : AppIcons.task,
                done: task.isDone,
                active: task.milestone && !closed,
              ),
              title: Text(
                title,
                key: Key('taskTitle-${task.id}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RowText.title(context).copyWith(
                  color: closed ? colors.text3 : colors.text,
                  decoration: task.isDone ? TextDecoration.lineThrough : null,
                  decorationColor: colors.text3,
                ),
              ),
              titleTrailing: [
                const SizedBox(width: Space.s),
                if (!hoverCapable)
                  restTrailing
                else
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerRight,
                    children: [
                      AnimatedOpacity(
                        opacity: showHoverActions ? 0 : 1,
                        duration: Motion.of(rowCtx, Motion.hover),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                          child: Align(alignment: Alignment.centerRight, child: restTrailing),
                        ),
                      ),
                      Positioned.fill(
                        child: OverflowBox(
                          alignment: Alignment.centerRight,
                          minWidth: 0,
                          maxWidth: btnSize * 2 + 6,
                          maxHeight: btnSize,
                          child: IgnorePointer(
                            ignoring: !showHoverActions,
                            child: AnimatedOpacity(
                              opacity: showHoverActions ? 1 : 0,
                              duration: Motion.of(rowCtx, Motion.hover),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: task.isDone ? tr('标为未完成', 'Mark incomplete') : tr('标为已完成', 'Mark complete'),
                                    icon: Icon(
                                      task.isDone ? AppIcons.undo : AppIcons.check,
                                      size: m.icon + 2,
                                      color: task.isDone ? colors.text2 : colors.success,
                                    ),
                                    style: IconButton.styleFrom(
                                      minimumSize: Size.square(btnSize),
                                      fixedSize: Size.square(btnSize),
                                      padding: EdgeInsets.zero,
                                      backgroundColor: cardFill(colors),
                                    ),
                                    onPressed: () => _toggleDone(sync, task),
                                  ),
                                  Builder(
                                    builder: (btnCtx) => IconButton(
                                      key: Key('taskMore-${task.id}'),
                                      tooltip: '更多操作',
                                      icon: Icon(AppIcons.more, size: m.icon + 2, color: colors.text2),
                                      style: IconButton.styleFrom(
                                        minimumSize: Size.square(btnSize),
                                        fixedSize: Size.square(btnSize),
                                        padding: EdgeInsets.zero,
                                        backgroundColor: cardFill(colors),
                                      ),
                                      onPressed: () {
                                        final r = globalRectOfContext(btnCtx);
                                        showItemMenu(
                                          rowCtx,
                                          entries: _taskMenu(sync, task),
                                          position: r?.bottomLeft,
                                          title: title,
                                        );
                                      },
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
              ],
              secondary: meta.isEmpty && !closed
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        closed ? context.t('已完成', 'Completed') : meta.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RowText.secondary(
                          context,
                        ).copyWith(color: overdue && meta.isNotEmpty ? colors.danger : colors.text2),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }

  String _dueLabel(TaskRecord task, DateTime now) {
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAt!);
    final days = DateUtils.dateOnly(due).difference(DateUtils.dateOnly(now)).inDays;
    final day = switch (days) {
      0 => tr('今天', 'Today'),
      1 => tr('明天', 'Tomorrow'),
      -1 => tr('昨天', 'Yesterday'),
      _ => AppI18n.isEn
          ? (due.year == now.year ? '${due.month}/${due.day}' : '${due.year}/${due.month}/${due.day}')
          : (due.year == now.year ? '${due.month}月${due.day}日' : '${due.year}/${due.month}/${due.day}'),
    };
    if (task.allDay) return day;
    String two(int n) => n.toString().padLeft(2, '0');
    return '$day ${two(due.hour)}:${two(due.minute)}';
  }

  String _shortDate(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${t.month}/${t.day}';
  }

  static const _ganttRows = 12;

  Widget _gantt(AppColors colors, List<TaskRecord> rows) {
    final sync = AppScope.maybeOf(context);
    final bars = ganttBars(rows);
    if (bars.isEmpty) {
      return Text(
        tr('这些任务还没有开始或截止日期，甘特图是空的。', 'No tasks with start or due dates for the timeline yet.'),
        style: AppText.caption.style.copyWith(color: colors.text3),
      );
    }
    final start = ganttWindowStart(bars);
    final end = ganttWindowEnd(bars);
    final shown = bars.take(_ganttRows).toList();
    final label = AppText.caption.style.copyWith(color: colors.text3, fontFeatures: const [FontFeature.tabularFigures()]);
    final nowDay = DateUtils.dateOnly(DateTime.now());
    final spanDays = DateTime.utc(end.year, end.month, end.day)
            .difference(DateTime.utc(start.year, start.month, start.day))
            .inDays +
        1;
    final todayOffset = DateTime.utc(nowDay.year, nowDay.month, nowDay.day)
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays;
    final todayFrac = (todayOffset >= 0 && todayOffset < spanDays) ? (todayOffset + 0.5) / spanDays : null;

    return Column(
      key: const Key('taskGantt'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(width: 116 + Space.m),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final startIsToday = DateUtils.isSameDay(start, nowDay);
                  final endIsToday = DateUtils.isSameDay(end, nowDay);
                  final showMiddleToday =
                      todayFrac != null && !startIsToday && !endIsToday && todayFrac > 0.14 && todayFrac < 0.86;
                  return SizedBox(
                    height: 18,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _shortDate(start.millisecondsSinceEpoch),
                            key: const Key('taskGanttFrom'),
                            style: startIsToday
                                ? label.copyWith(color: colors.accent, fontWeight: FontWeight.w600)
                                : label,
                          ),
                        ),
                        if (showMiddleToday)
                          Positioned(
                            left: (todayFrac * constraints.maxWidth - 16).clamp(32.0, constraints.maxWidth - 64.0),
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: Text(
                                tr('今天', 'Today'),
                                style: AppText.caption.style.copyWith(
                                  color: colors.accent,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            _shortDate(end.millisecondsSinceEpoch),
                            key: const Key('taskGanttTo'),
                            style: endIsToday
                                ? label.copyWith(color: colors.accent, fontWeight: FontWeight.w600)
                                : label,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.xs + 2),
        for (final bar in shown)
          InkWell(
            borderRadius: BorderRadius.circular(Radii.extraSmall),
            onTap: () {
              final item = sync?.items[bar.id];
              if (item != null) openTask(item);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 116,
                    child: Text(
                      bar.title.isEmpty ? tr('（无标题）', '(Untitled)') : bar.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.style.copyWith(
                        color: bar.done ? colors.text3 : colors.text,
                        decoration: bar.done ? TextDecoration.lineThrough : null,
                        decorationColor: colors.text3,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Semantics(
                      label:
                          '${bar.title} ${_shortDate(bar.start.millisecondsSinceEpoch)} 至 ${_shortDate(bar.end.millisecondsSinceEpoch)}${bar.done ? '，已完成' : ''}',
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final left = bar.spanStart(start, end) * constraints.maxWidth;
                          final right = bar.spanEndInclusive(start, end) * constraints.maxWidth;
                          final width = (right - left).clamp(6.0, constraints.maxWidth - left);
                          return SizedBox(
                            height: 10,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned.fill(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(color: colors.fill, borderRadius: BorderRadius.circular(5)),
                                  ),
                                ),
                                Positioned(
                                  left: left,
                                  width: width,
                                  top: 0,
                                  bottom: 0,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: bar.done ? colors.success.withValues(alpha: 0.5) : colors.accentFill,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                  ),
                                ),
                                if (todayFrac != null)
                                  Positioned(
                                    left: (todayFrac * constraints.maxWidth).clamp(0.0, constraints.maxWidth - 1.5),
                                    top: -2,
                                    bottom: -2,
                                    width: 1.5,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: colors.accent.withValues(alpha: 0.65),
                                        borderRadius: BorderRadius.circular(1),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (bars.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              tr('还有 ${bars.length - shown.length} 项未画出，可用左侧清单缩小范围。', '${bars.length - shown.length} more tasks hidden — filter via the sidebar.'),
              key: const Key('taskGanttMore'),
              style: label,
            ),
          ),
      ],
    );
  }

  List<BurndownPoint> _burndownHistory(SyncController? sync, int open, int minutes) {
    final userId = sync?.session?.userId;
    final today = DateTime.now();
    if (sync == null || userId == null) {
      return recordBurndown(const [], day: today, openCount: open, remainingMinutes: minutes);
    }
    final key = 'syncnotes9.burndown.$userId';
    List<BurndownPoint> stored = const [];
    final raw = sync.prefs.getString(key);
    if (raw != null) {
      try {
        stored = decodeBurndown(jsonDecode(raw));
      } catch (_) {}
    }
    final next = recordBurndown(stored, day: today, openCount: open, remainingMinutes: minutes);
    final last = stored.isEmpty ? null : stored.last;
    if (last == null ||
        last.openCount != open ||
        last.remainingMinutes != minutes ||
        !DateUtils.isSameDay(last.day, today)) {
      unawaited(sync.prefs.setString(key, jsonEncode(encodeBurndown(next))));
    }
    return next;
  }

  Widget _burndown(AppColors colors, SyncController? sync, Map<String, TaskRecord> byId) {
    final open = byId.values.where((task) => task.isOpen).length;
    final minutes = byId.values.where((task) => task.isOpen).fold<int>(0, (sum, task) => sum + workMinutes(task));
    final history = _burndownHistory(sync, open, minutes);
    final recent = history.length > 30 ? history.sublist(history.length - 30) : history;
    final point = history.last;
    return Column(
      key: const Key('taskBurndown'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            '未完成 ${point.openCount} 项 · 已记工时 ${point.remainingMinutes ~/ 60} 小时 ${point.remainingMinutes % 60} 分',
            '${point.openCount} open · ${point.remainingMinutes ~/ 60}h ${point.remainingMinutes % 60}m logged',
          ),
          style: AppText.caption.style.copyWith(color: colors.text2, fontFeatures: const [FontFeature.tabularFigures()]),
        ),
        const SizedBox(height: Space.s),
        if (recent.length < 2)
          Text(
            tr('燃尽曲线按天记录在这台设备上，明天起就能看到变化。', 'Burndown records daily on this device; trend appears starting tomorrow.'),
            key: const Key('taskBurndownEmpty'),
            style: AppText.caption.style.copyWith(color: colors.text3),
          )
        else
          Semantics(
            label: '最近 ${recent.length} 天未完成任务数，从 ${recent.first.openCount} 到 ${recent.last.openCount}',
            child: SizedBox(
              key: const Key('taskBurndownChart'),
              height: 84,
              child: CustomPaint(
                painter: _BurndownPainter(points: recent, line: colors.accentFill, grid: colors.separator),
              ),
            ),
          ),
      ],
    );
  }
}

class _BurndownPainter extends CustomPainter {
  _BurndownPainter({required this.points, required this.line, required this.grid});

  final List<BurndownPoint> points;
  final Color line;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final top = points.map((p) => p.openCount).fold<int>(1, (a, b) => a > b ? a : b);
    final first = DateUtils.dateOnly(points.first.day);
    final span = DateUtils.dateOnly(points.last.day).difference(first).inHours / 24;
    final days = span <= 0 ? 1.0 : span;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), gridPaint);
    canvas.drawLine(Offset(0, size.height * 0.5), Offset(size.width, size.height * 0.5), gridPaint);

    final path = Path();
    final fillPath = Path();
    Offset? lastPt;
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final x = (DateUtils.dateOnly(p.day).difference(first).inHours / 24) / days * size.width;
      final y = size.height - (p.openCount / top) * (size.height - 10) - 5;
      final pt = Offset(x, y);
      lastPt = pt;
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    if (lastPt != null) {
      fillPath
        ..lineTo(lastPt.dx, size.height)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [line.withValues(alpha: 0.16), line.withValues(alpha: 0.0)],
          ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (lastPt != null) {
      canvas.drawCircle(lastPt, 3.2, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_BurndownPainter old) => old.points != points || old.line != line || old.grid != grid;
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.danger = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final int? count;
  final bool selected;
  final bool danger;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final fg = selected ? colors.text : colors.text2;
    final iconColor = selected ? colors.accentFill : (danger && (count ?? 0) > 0 ? colors.danger : colors.text2);
    final showCount = count != null && count! > 0;
    final activeBg = compact
        ? colors.accentContainer
        : (colors.isDark ? colors.elevated : colors.background);
    final br = BorderRadius.circular(Radii.small);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 0 : 1),
      child: Semantics(
        button: true,
        selected: selected,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: br,
            border: selected && !compact ? Border.all(color: cardStroke(colors.isDark), width: 0.9) : null,
            boxShadow: selected && !compact && !colors.isDark ? restShadow(false) : null,
          ),
          child: Material(
            color: selected ? activeBg : Colors.transparent,
            borderRadius: br,
            child: InkWell(
              onTap: onTap,
              borderRadius: br,
              hoverColor: baseWash(colors),
              child: Container(
                height: compact ? 30 : Sizes.navItem,
                padding: EdgeInsets.symmetric(horizontal: compact ? 10 : Space.s + 2),
                child: Row(
                  mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(icon, size: 15, color: iconColor),
                    const SizedBox(width: Space.s),
                    if (compact)
                      OpticalText(
                        label,
                        style: (selected ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(
                          color: selected ? colors.onAccentContainer : fg,
                          fontSize: 12.5,
                        ),
                      )
                    else
                      Expanded(
                        child: OpticalText(
                          label,
                          style: (selected ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(color: fg, fontSize: 13),
                        ),
                      ),
                    if (showCount) ...[
                      const SizedBox(width: Space.xs + 2),
                      Container(
                        height: 18,
                        constraints: const BoxConstraints(minWidth: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: danger
                              ? colors.danger.withValues(alpha: 0.13)
                              : (selected ? colors.accentContainer : baseWash(colors)),
                          borderRadius: BorderRadius.circular(Radii.pill),
                        ),
                        child: OpticalText(
                          '$count',
                          style: AppText.label.buttonStyle.copyWith(
                            color: danger
                                ? colors.danger
                                : (selected ? colors.onAccentContainer : colors.text3),
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
