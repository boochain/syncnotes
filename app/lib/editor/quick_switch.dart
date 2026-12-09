import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';
import '../tasks/model.dart';
import 'page_tree.dart';

/// Ctrl+K quick switcher for pages, notes, tasks and calendar items.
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
      width: 480,
      maxWidth: 520,
      padding: EdgeInsets.zero,
      child: _QuickSwitchBody(pages: entries, currentId: currentId, all: items),
    ),
  );
}

class _QuickSwitchBody extends StatefulWidget {
  const _QuickSwitchBody({required this.pages, this.currentId, this.all = const {}});
  final List<Item> pages;

  /// Every item, so page bodies stored as blocks can be searched.
  final Map<String, Item> all;
  final String? currentId;

  @override
  State<_QuickSwitchBody> createState() => _QuickSwitchBodyState();
}

class _QuickSwitchBodyState extends State<_QuickSwitchBody> {
  final _query = TextEditingController();
  int _index = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<Item> get _hits {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) return widget.pages;
    return [
      for (final p in widget.pages)
        if (p.displayTitle.toLowerCase().contains(q) || matchesQuery(p, q) || blockTextMatches(p, widget.all, q)) p,
    ];
  }

  void _confirm() {
    final hits = _hits;
    if (hits.isEmpty) return;
    final i = _index.clamp(0, hits.length - 1);
    Navigator.pop(context, hits[i]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final hits = _hits;
    if (_index >= hits.length) _index = 0;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => setState(() {
              if (hits.isNotEmpty) _index = (_index + 1) % hits.length;
            }),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => setState(() {
              if (hits.isNotEmpty) _index = (_index - 1 + hits.length) % hits.length;
            }),
        const SingleActivator(LogicalKeyboardKey.enter): _confirm,
      },
      child: Focus(
        autofocus: true,
        child: Column(
          key: const Key('quickSwitch'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.s),
              child: TextField(
                key: const Key('quickSwitchQuery'),
                controller: _query,
                autofocus: true,
                style: AppText.body.style.copyWith(color: colors.text),
                decoration: InputDecoration(
                  hintText: '跳转到页面或任务…',
                  hintStyle: AppText.body.style.copyWith(color: colors.text3),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onChanged: (_) => setState(() => _index = 0),
                onSubmitted: (_) => _confirm(),
              ),
            ),
            Divider(height: 1, color: colors.separator),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: hits.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(Space.l),
                      child: Text('没有匹配的页面', style: AppText.body.style.copyWith(color: colors.text3)),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: hits.length,
                      itemBuilder: (context, i) {
                        final item = hits[i];
                        final on = i == _index;
                        return InkWell(
                          key: Key('quickSwitchItem-${item.id}'),
                          onTap: () => Navigator.pop(context, item),
                          child: ColoredBox(
                            color: on ? colors.selected : Colors.transparent,
                            child: SizedBox(
                              height: Sizes.control + 8,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: Space.l),
                                child: Row(
                                  children: [
                                    if (item.payload['icon'] case final String icon)
                                      Text(icon, style: AppText.body.style)
                                    else
                                      Icon(
                                        item.type == 'task' ? Icons.assignment_outlined : Icons.description_outlined,
                                        size: 16,
                                        color: colors.text2,
                                      ),
                                    const SizedBox(width: Space.s),
                                    Expanded(
                                      child: Text(
                                        item.displayTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.body.style.copyWith(color: colors.text),
                                      ),
                                    ),
                                    if (item.id == widget.currentId)
                                      Text('当前', style: AppText.caption.style.copyWith(color: colors.text3)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: Space.s),
          ],
        ),
      ),
    );
  }
}
