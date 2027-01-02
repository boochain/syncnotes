import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

List<Item> templateItems(Map<String, Item> items) {
  final list = [
    for (final i in items.values)
      if (i.lifecycle == Lifecycle.active && isNoteType(i.type) && isTemplate(i)) i,
  ];
  list.sort((a, b) => a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase()));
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
        width: 440,
        scrollable: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('从模板新建', 'New from Template'), style: AppText.title.style.copyWith(color: colors.text)),
            const SizedBox(height: Space.xs + 2),
            if (templates.isEmpty) ...[
              Text(
                tr('还没有模板。在页面的「更多」菜单或条目的操作里选「另存为模板」。', 'No templates yet. Choose "Save as template" from a page menu.'),
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
            ] else ...[
              Text(
                tr('选择一个模板以快速创建新页面', 'Choose a template to create a new page'),
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
              const SizedBox(height: Space.m),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: templates.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: colors.separator),
                  itemBuilder: (context, index) {
                    final t = templates[index];
                    return InkWell(
                      key: Key('templatePick-${t.id}'),
                      borderRadius: BorderRadius.circular(Radii.small),
                      onTap: () => Navigator.of(context).pop(t.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.s),
                        child: Row(
                          children: [
                            Icon(
                              AppIcons.resolvePageIcon(t.payload['icon'] as String?) ?? AppIcons.page,
                              size: 18,
                              color: colors.text2,
                            ),
                            const SizedBox(width: Space.s + 2),
                            Expanded(
                              child: Text(
                                t.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.body.style.copyWith(color: colors.text),
                              ),
                            ),
                            IconButton(
                              key: Key('templateOpen-${t.id}'),
                              tooltip: tr('编辑模板', 'Edit template'),
                              icon: Icon(AppIcons.edit, size: 16, color: colors.text2),
                              style: IconButton.styleFrom(
                                minimumSize: const Size.square(28),
                                fixedSize: const Size.square(28),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => Navigator.of(context).pop('open:${t.id}'),
                            ),
                            IconButton(
                              key: Key('templateDelete-${t.id}'),
                              tooltip: tr('删除模板', 'Delete template'),
                              icon: Icon(AppIcons.trash(), size: 16, color: colors.text3),
                              style: IconButton.styleFrom(
                                minimumSize: const Size.square(28),
                                fixedSize: const Size.square(28),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => Navigator.of(context).pop('delete:${t.id}'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: Space.s),
            ],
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
