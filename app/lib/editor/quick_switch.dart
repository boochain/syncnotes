import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../widgets/ui.dart';
import 'page_tree.dart';

/// Ctrl+K Spotlight / Linear-style command switcher for pages, tasks and calendar items.
Future<Item?> showQuickSwitchDialog({
  required BuildContext context,
  required Map<String, Item> items,
  String? currentId,
}) {
  final pages = searchablePages(items);
  final tasks = [
    for (final item in items.values)
      if (item.lifecycle == Lifecycle.active && TaskRecord.isTaskItem(item)) item,
  ];
  tasks.sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
  final calendar = [
    for (final item in items.values)
      if (item.lifecycle == Lifecycle.active && isCalendarType(item.type)) item,
  ];
  calendar.sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
  final entries = [...pages, ...tasks, ...calendar];
  return showOverlayCard<Item>(
    context: context,
    builder: (context) => OverlayCard(
      width: 520,
      maxWidth: 560,
      padding: EdgeInsets.zero,
      scrollable: false,
      child: _QuickSwitchBody(pages: entries, currentId: currentId, all: items),
    ),
  );
}

class _QuickSwitchBody extends StatefulWidget {
  const _QuickSwitchBody({required this.pages, this.currentId, this.all = const {}});
  final List<Item> pages;
  final Map<String, Item> all;
  final String? currentId;

  @override
  State<_QuickSwitchBody> createState() => _QuickSwitchBodyState();
}

class _QuickSwitchBodyState extends State<_QuickSwitchBody> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  late final Map<String, String> _blockIndex;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _blockIndex = _buildBlockTextIndex(widget.all);
  }

  static Map<String, String> _buildBlockTextIndex(Map<String, Item> items) {
    final children = <String, List<Item>>{};
    for (final item in items.values) {
      if (item.type != 'block' || item.lifecycle != Lifecycle.active) continue;
      final pid = item.parentId;
      if (pid != null) children.putIfAbsent(pid, () => []).add(item);
    }
    final out = <String, String>{};
    for (final item in items.values) {
      if (!isNoteType(item.type) || item.lifecycle != Lifecycle.active) continue;
      final buf = StringBuffer();
      final stack = <String>[item.id];
      final seen = <String>{item.id};
      while (stack.isNotEmpty) {
        final id = stack.removeLast();
        for (final b in children[id] ?? const <Item>[]) {
          if (!seen.add(b.id)) continue;
          final t = b.payload['text'];
          if (t is String && t.isNotEmpty) buf..write(t.toLowerCase())..write('\n');
          final u = b.payload['url'];
          if (u is String && u.isNotEmpty) buf..write(u.toLowerCase())..write('\n');
          stack.add(b.id);
        }
      }
      if (buf.isNotEmpty) out[item.id] = buf.toString();
    }
    return out;
  }

  bool get _isComposing =>
      _query.value.composing.isValid && !_query.value.composing.isCollapsed;

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  int _score(Item item, String q) {
    final title = item.displayTitle.toLowerCase();
    if (title == q) return 100;
    if (title.startsWith(q)) return 80;
    if (title.contains(q)) return 60;
    if (itemTags(item).any((t) => t.toLowerCase().contains(q))) return 45;
    if (matchesQuery(item, q)) return 30;
    final indexed = _blockIndex[item.id];
    if (indexed != null && indexed.contains(q)) return 20;
    return 0;
  }

  List<Item> get _hits {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) return widget.pages;
    final scored = <(Item, int)>[];
    for (final p in widget.pages) {
      final s = _score(p, q);
      if (s > 0) scored.add((p, s));
    }
    scored.sort((a, b) {
      final c = b.$2.compareTo(a.$2);
      if (c != 0) return c;
      return a.$1.displayTitle.toLowerCase().compareTo(b.$1.displayTitle.toLowerCase());
    });
    return [for (final e in scored) e.$1];
  }

  void _step(int delta, int count) {
    if (count == 0) return;
    final next = (_index + delta + count) % count;
    setState(() => _index = next);
    if (_scroll.hasClients) {
      const itemExtent = Sizes.control + 10.0;
      final targetTop = next * itemExtent;
      final targetBottom = targetTop + itemExtent;
      final viewTop = _scroll.offset;
      final viewBottom = viewTop + _scroll.position.viewportDimension;
      if (targetTop < viewTop) {
        _scroll.jumpTo(targetTop.clamp(0.0, _scroll.position.maxScrollExtent));
      } else if (targetBottom > viewBottom) {
        _scroll.jumpTo((targetBottom - _scroll.position.viewportDimension).clamp(0.0, _scroll.position.maxScrollExtent));
      }
    }
  }

  void _confirm() {
    final hits = _hits;
    if (hits.isEmpty) return;
    final i = _index.clamp(0, hits.length - 1);
    Navigator.pop(context, hits[i]);
  }

  IconData _iconFor(Item item) {
    if (TaskRecord.isTaskItem(item)) return AppIcons.task;
    if (isCalendarType(item.type)) return AppIcons.calendar();
    return AppIcons.page;
  }

  String _kindLabel(Item item) {
    if (TaskRecord.isTaskItem(item)) return tr('任务', 'Task');
    if (isCalendarType(item.type)) return tr('日历', 'Calendar');
    return tr('页面', 'Page');
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final hits = _hits;
    if (_index >= hits.length) _index = 0;
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (_isComposing) return KeyEventResult.ignored;
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _step(1, hits.length);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _step(-1, hits.length);
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.enter) {
          _confirm();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
          key: const Key('quickSwitch'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
              child: Row(
                children: [
                  Icon(AppIcons.search, size: 18, color: colors.text3),
                  const SizedBox(width: Space.s + 2),
                  Expanded(
                    child: TextField(
                      key: const Key('quickSwitchQuery'),
                      controller: _query,
                      autofocus: true,
                      textAlignVertical: TextAlignVertical.center,
                      style: AppText.body.style.copyWith(color: colors.text, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: context.t('跳转到页面、任务或日程…', 'Jump to page, task, or event…'),
                        hintStyle: AppText.body.style.copyWith(color: colors.text3, fontSize: 15),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.fromLTRB(0, 0, 0, 2),
                      ),
                      onChanged: (_) => setState(() => _index = 0),
                      onSubmitted: (_) => _confirm(),
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  const KeyCap('ESC'),
                ],
              ),
            ),
            Divider(height: 1, color: colors.separator),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 336),
              child: hits.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(Space.xl),
                      child: Text(
                        context.t('没有匹配的页面', 'No matching results'),
                        style: AppText.body.style.copyWith(color: colors.text3),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(Space.xs + 2),
                      shrinkWrap: true,
                      itemCount: hits.length,
                      itemBuilder: (context, i) {
                        final item = hits[i];
                        final on = i == _index;
                        final current = item.id == widget.currentId;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: InkWell(
                            key: Key('quickSwitchItem-${item.id}'),
                            borderRadius: BorderRadius.circular(Radii.small),
                            onHover: (h) {
                              if (h && _index != i) setState(() => _index = i);
                            },
                            onTap: () => Navigator.pop(context, item),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: on ? colors.selected : Colors.transparent,
                                borderRadius: BorderRadius.circular(Radii.small),
                              ),
                              child: SizedBox(
                                height: Sizes.control + 8,
                                child: Padding(
                                  // 6px list padding + 10px item padding = 16px, matching the search icon & footer axis.
                                  padding: const EdgeInsets.symmetric(horizontal: Space.s + 2),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 18,
                                        child: Center(
                                          child: Icon(
                                            AppIcons.resolvePageIcon(item.payload['icon'] as String?) ?? _iconFor(item),
                                            size: 17,
                                            color: on ? colors.accentFill : colors.text2,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: Space.s + 2),
                                      Expanded(
                                        child: OpticalText(
                                          item.displayTitle,
                                          style: (on ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(
                                            color: colors.text,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: Space.s),
                                      if (current)
                                        Container(
                                          height: 20,
                                          padding: const EdgeInsets.symmetric(horizontal: 7),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: colors.accentContainer,
                                            borderRadius: BorderRadius.circular(Radii.pill),
                                          ),
                                          child: OpticalText(
                                            context.t('当前', 'Current'),
                                            softWrap: false,
                                            overflow: TextOverflow.visible,
                                            style: AppText.caption.buttonStyle.copyWith(
                                              color: colors.onAccentContainer,
                                              fontSize: 11,
                                            ),
                                          ),
                                        )
                                      else
                                        OpticalText(
                                          _kindLabel(item),
                                          softWrap: false,
                                          overflow: TextOverflow.visible,
                                          style: AppText.caption.buttonStyle.copyWith(color: colors.text3, fontSize: 11.5),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (hoverCapable && hits.isNotEmpty) ...[
              Divider(height: 1, color: colors.separator),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                child: Row(
                  children: [
                    const KeyCap('↑↓'),
                    const SizedBox(width: 5),
                    OpticalText(
                      context.t('选择', 'Navigate'),
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: AppText.caption.buttonStyle.copyWith(color: colors.text3, fontSize: 11.5),
                    ),
                    const SizedBox(width: Space.m),
                    const KeyCap('Enter'),
                    const SizedBox(width: 5),
                    OpticalText(
                      context.t('打开', 'Open'),
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: AppText.caption.buttonStyle.copyWith(color: colors.text3, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ] else
              const SizedBox(height: Space.xs),
          ],
        ),
      );
  }
}
