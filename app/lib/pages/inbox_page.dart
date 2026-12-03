import 'package:flutter/material.dart';

import '../app.dart';
import '../sync/controller.dart';
import '../sync/models.dart';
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
  final _composer = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  InboxKind get _kind => switch (_filter) {
        InboxFilter.all => InboxKind.all,
        InboxFilter.messages => InboxKind.messages,
        InboxFilter.notes => InboxKind.notes,
        InboxFilter.files => InboxKind.files,
      };

  Future<void> _send(SyncController sync) async {
    final text = _composer.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await sync.enqueueRecord(text: text);
      _composer.clear();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final insets = PageInsets.of(context, includeTop: true);
    final sync = AppScope.maybeOf(context);
    return Padding(
      padding: insets,
      child: Material(
        key: const Key('pageInbox'),
        color: colors.elevated,
        elevation: Elevation.level1,
        shadowColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.card),
        child: SizedBox.expand(
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('收件箱', style: AppText.headline.style.copyWith(color: colors.text)),
              const SizedBox(height: Space.s),
              if (sync != null)
                _StatusLine(sync: sync)
              else
                Text(
                  '消息、笔记与文件将在后续里程碑接入完整编辑器。此处先固定筛选结构。',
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
              if (sync == null)
                Text(_hint(_filter), style: AppText.caption.style.copyWith(color: colors.text3))
              else
                Expanded(child: _ItemList(items: sync.visible(kind: _kind), empty: _hint(_filter))),
              if (sync != null && (_filter == InboxFilter.all || _filter == InboxFilter.messages)) ...[
                const SizedBox(height: Space.m),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('inboxComposer'),
                        controller: _composer,
                        enabled: !_sending,
                        decoration: const InputDecoration(
                          hintText: '写一条消息并同步…',
                        ),
                        onSubmitted: (_) => _send(sync),
                      ),
                    ),
                    const SizedBox(width: Space.s),
                    FilledButton(
                      key: const Key('inboxSend'),
                      onPressed: _sending ? null : () => _send(sync),
                      child: const Text('发送'),
                    ),
                  ],
                ),
              ],
            ],
          ),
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

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.sync});
  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final label = switch (sync.status) {
      SyncStatus.signedOut => '未登录',
      SyncStatus.connecting => '正在连接…',
      SyncStatus.online => '已同步',
      SyncStatus.offline => '离线',
      SyncStatus.syncing => '正在同步…',
    };
    final extra = sync.statusDetail;
    final queue = sync.outbox.isEmpty ? '' : ' · 待发送 ${sync.outbox.length}';
    return Text(
      key: const Key('inboxSyncStatus'),
      extra == null ? '$label$queue' : '$label · $extra$queue',
      style: AppText.caption.style.copyWith(color: colors.text3),
    );
  }
}

class _ItemList extends StatelessWidget {
  const _ItemList({required this.items, required this.empty});
  final List<Item> items;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    if (items.isEmpty) {
      return Text(empty, style: AppText.caption.style.copyWith(color: colors.text3));
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (context, index) => Divider(height: 1, color: colors.separator),
      itemBuilder: (context, i) {
        final item = items[i];
        final suffix = [
          if (item.pending) '待同步',
          if (item.conflict) '冲突副本',
        ].join(' · ');
        return ListTile(
          key: Key('inboxItem-${item.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            item.title.isEmpty ? '（无正文）' : item.title,
            style: AppText.body.style.copyWith(color: colors.text),
          ),
          subtitle: Text(
            '${item.type}${suffix.isEmpty ? '' : ' · $suffix'}',
            style: AppText.caption.style.copyWith(color: colors.text3),
          ),
        );
      },
    );
  }
}
