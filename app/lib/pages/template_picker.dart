import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

List<Item> templateItems(Map<String, Item> items) {
  final list = [
    for (final i in items.values)
      if (i.lifecycle == Lifecycle.active && isNoteType(i.type) && isTemplate(i)) i,
  ];
  list.sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
  return list;
}

/// Pick a template. Returns its id.
Future<String?> showTemplatePicker(BuildContext context, SyncController sync) {
  final templates = templateItems(sync.items);
  return showOverlayCard<String>(
    context: context,
    builder: (context) {
      final colors = AppColors.ofContext(context);
      return OverlayCard(
        scrollable: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('从模板新建', 'New from Template'), style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.s),
            if (templates.isEmpty)
              Text(
                tr('还没有模板。在页面的「更多」菜单或条目的操作里选「另存为模板」。', 'No templates yet. Choose "Save as template" from a page menu.'),
                style: AppText.caption.style.copyWith(color: colors.text3),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final t in templates)
                      ListTile(
                        key: Key('templatePick-${t.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.description_outlined, size: 20),
                        title: Text(t.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => Navigator.of(context).pop(t.id),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: Key('templateOpen-${t.id}'),
                              tooltip: tr('编辑模板', 'Edit template'),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => Navigator.of(context).pop('open:${t.id}'),
                            ),
                            IconButton(
                              key: Key('templateDelete-${t.id}'),
                              tooltip: tr('删除模板', 'Delete template'),
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () => Navigator.of(context).pop('delete:${t.id}'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('取消', 'Cancel'))),
            ),
          ],
        ),
      );
    },
  );
}
