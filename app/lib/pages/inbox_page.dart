import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';

/// Inbox host for messages, notes/pages and files/folders.
/// Filters are in-page; they are not separate root destinations.
class InboxPage extends StatefulWidget {
  const InboxPage({super.key});

  @override
  State<InboxPage> createState() => _InboxPageState();
}

enum InboxFilter { all, messages, notes, files }

class _InboxPageState extends State<InboxPage> {
  InboxFilter _filter = InboxFilter.all;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final insets = PageInsets.of(context, includeTop: true);
    return Padding(
      padding: insets,
      child: Material(
        key: const Key('pageInbox'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('收件箱', style: AppText.headline.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              Text(
                '消息、笔记与文件将在后续里程碑接入。此处先固定筛选结构，避免三类内容被拆成互不相通的根级页面。',
                style: AppText.body.style.copyWith(color: colors.text2),
              ),
              const SizedBox(height: Space.m),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.s,
                children: [
                  for (final filter in InboxFilter.values)
                    ChoiceChip(
                      key: Key('inboxFilter-${filter.name}'),
                      label: Text(_label(filter)),
                      selected: _filter == filter,
                      onSelected: (_) => setState(() => _filter = filter),
                    ),
                ],
              ),
              const SizedBox(height: Space.m),
              Text(
                _hint(_filter),
                style: AppText.caption.style.copyWith(color: colors.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _label(InboxFilter f) => switch (f) {
        InboxFilter.all => '全部',
        InboxFilter.messages => '消息',
        InboxFilter.notes => '笔记',
        InboxFilter.files => '文件',
      };

  String _hint(InboxFilter f) => switch (f) {
        InboxFilter.all => '将显示消息、笔记（含页面）与文件（含文件夹）。',
        InboxFilter.messages => '快速消息将显示在这里。',
        InboxFilter.notes => 'Markdown 笔记与 Notion 式页面将显示在这里。',
        InboxFilter.files => '文件与文件夹将显示在这里。',
      };
}
