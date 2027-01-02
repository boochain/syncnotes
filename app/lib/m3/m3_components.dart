import 'dart:ui';

import 'package:flutter/material.dart';

import '../calendar/model.dart';
import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import '../widgets/ui.dart';
import 'm3_theme.dart';

/// Material 3 Expressive Gaussian frosted glass surface.
///
/// Uses a real [BackdropFilter] Gaussian blur on Android, Linux, macOS, and Web
/// when frosted glass is enabled; automatically falls back to a crisp tonal
/// matte surface on Windows (preserving the Windows snow-screen fix).
class M3FrostedSurface extends StatelessWidget {
  const M3FrostedSurface({
    super.key,
    required this.child,
    this.borderRadius,
    this.padding,
    this.sigma = 24,
    this.tintColor,
    this.tintOpacity,
    this.border,
    this.shadows,
    this.forceMatte = false,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final double sigma;
  final Color? tintColor;
  final double? tintOpacity;
  final BoxBorder? border;
  final List<BoxShadow>? shadows;
  final bool forceMatte;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final blurOn = !forceMatte && M3Tokens.allowBlur(context, enabled: M3ConfigScope.frostedOf(context));
    final radius = borderRadius ?? BorderRadius.circular(M3Tokens.rCard);
    final baseTint = tintColor ?? (dark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest);
    // Stitch DESIGN.md Gaussian Frosted Glass formula + Windows opaque matte fallback
    final alpha = tintOpacity ?? (blurOn ? (dark ? 0.78 : 0.80) : 1.0);
    final resolvedBorder = border ??
        Border.all(
          color: scheme.outlineVariant.withValues(alpha: blurOn ? (dark ? 0.45 : 0.40) : (dark ? 0.55 : 0.50)),
          width: 1,
        );
    final resolvedShadows = shadows ??
        [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.34 : 0.09),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ];

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: baseTint.withValues(alpha: alpha),
        borderRadius: radius,
        border: resolvedBorder,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );

    if (!blurOn) {
      return RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: radius, boxShadow: resolvedShadows),
          child: ClipRRect(borderRadius: radius, child: inner),
        ),
      );
    }

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: resolvedShadows),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: inner,
          ),
        ),
      ),
    );
  }
}

/// Authentic Android 16 / Material 3 Expressive segmented grouped list:
/// outer edges use 20dp rounding, inner junctions use 6dp rounding with a 2.5dp
/// tonal seam so each row feels tactile and distinct without nested card boxes.
class M3GroupedList extends StatelessWidget {
  const M3GroupedList({
    super.key,
    this.title,
    this.trailing,
    this.footer,
    required this.children,
  });

  final String? title;
  final Widget? trailing;
  final String? footer;
  final List<Widget> children;

  static BorderRadius radiusFor(int index, int count) {
    const outer = Radius.circular(M3Tokens.rGroupOuter);
    const inner = Radius.circular(M3Tokens.rGroupInner);
    if (count <= 1) return const BorderRadius.all(outer);
    if (index == 0) return const BorderRadius.vertical(top: outer, bottom: inner);
    if (index == count - 1) return const BorderRadius.vertical(top: inner, bottom: outer);
    return const BorderRadius.all(inner);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = scheme.brightness == Brightness.dark;
    final tileColor = dark ? scheme.surfaceContainer : scheme.surfaceContainerLowest;
    if (children.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null || trailing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Row(
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      title!,
                      style: tt.labelLarge?.copyWith(color: scheme.primary),
                    ),
                  ),
                ?trailing,
              ],
            ),
          ),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 4),
          Material(
            color: tileColor,
            borderRadius: radiusFor(i, children.length),
            clipBehavior: Clip.antiAlias,
            child: children[i],
          ),
        ],
        if (footer != null && footer!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              footer!,
              style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// Expressive 24dp tonal container card for dashboard widgets & grouped panels.
class M3ExpressiveCard extends StatelessWidget {
  const M3ExpressiveCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.color,
    this.onTap,
    this.borderRadius,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final bg = color ?? (dark ? scheme.surfaceContainer : scheme.surfaceContainerLowest);
    final br = borderRadius ?? BorderRadius.circular(M3Tokens.rCard);
    return Material(
      color: bg,
      borderRadius: br,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : InkWell(
              onTap: onTap,
              borderRadius: br,
              child: Padding(padding: padding, child: child),
            ),
    );
  }
}

/// Expressive empty state with a soft tonal squircle icon badge (no flat gray box).
class M3EmptyState extends StatelessWidget {
  const M3EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(icon, size: 32, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                textAlign: TextAlign.center,
                style: tt.titleLarge?.copyWith(color: scheme.onSurface),
              ),
              if (message != null && message!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 20),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact localized relative timestamp for M3 cards and rows.
String m3RelativeTime(DateTime dt, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final diff = ref.difference(dt);
  if (diff.inSeconds.abs() < 60) return tr('刚刚', 'Just now');
  if (diff.isNegative) {
    return dt.year == ref.year ? '${dt.month}/${dt.day}' : '${dt.year}/${dt.month}/${dt.day}';
  }
  if (diff.inMinutes < 60) return tr('${diff.inMinutes} 分钟前', '${diff.inMinutes}m ago');
  if (diff.inHours < 24 && dt.day == ref.day) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
  if (diff.inDays < 7) return tr('${diff.inDays} 天前', '${diff.inDays}d ago');
  if (dt.year == ref.year) return '${dt.month}/${dt.day}';
  return '${dt.year}/${dt.month}/${dt.day}';
}

/// Crisp sync status pill (tap to sync now or manually reconnect).
class M3SyncPill extends StatelessWidget {
  const M3SyncPill({super.key, required this.sync, this.compact = false});

  final SyncController sync;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final status = sync.status;
    final expired = sync.authExpired;
    final dotColor = expired
        ? scheme.error
        : switch (status) {
            SyncStatus.online => dark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
            SyncStatus.connecting || SyncStatus.syncing => scheme.primary,
            SyncStatus.offline => scheme.error,
            SyncStatus.signedOut => scheme.onSurfaceVariant,
          };
    final label = expired
        ? context.t('登录过期', 'Sign in again')
        : switch (status) {
            SyncStatus.online => context.t('已同步', 'Synced'),
            SyncStatus.connecting => context.t('连接中', 'Connecting'),
            SyncStatus.syncing => context.t('同步中', 'Syncing'),
            SyncStatus.offline => context.t('离线 · 点此重连', 'Offline · Tap to reconnect'),
            SyncStatus.signedOut => context.t('未登录', 'Signed out'),
          };
    final busy = !expired && (status == SyncStatus.connecting || status == SyncStatus.syncing);
    final isAlert = expired || status == SyncStatus.offline;
    return Material(
      color: isAlert
          ? scheme.errorContainer.withValues(alpha: 0.72)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(M3Tokens.rPill),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('m3SyncPill'),
        onTap: busy
            ? null
            : () {
                if (expired) {
                  sync.logout();
                } else if (status == SyncStatus.offline) {
                  sync.reconnect(manual: true);
                } else {
                  sync.syncNow();
                }
              },
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(strokeWidth: 1.8, color: dotColor),
                )
              else
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
              const SizedBox(width: 7),
              OpticalText(
                compact && status == SyncStatus.offline && !expired ? context.t('重连', 'Retry') : label,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: (Theme.of(context).textTheme.labelMedium ?? const TextStyle(fontSize: 12.5)).copyWith(
                  color: isAlert ? scheme.onErrorContainer : scheme.onSurfaceVariant,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable M3 Expressive confirmation dialog.
Future<bool> showM3ConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  IconData? icon,
  bool destructive = false,
  Key? confirmKey,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: icon == null
          ? null
          : Icon(icon, size: 28, color: destructive ? scheme.error : scheme.primary),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: OpticalText(cancelLabel ?? ctx.t('取消', 'Cancel')),
        ),
        FilledButton(
          key: confirmKey,
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: OpticalText(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

/// Reusable M3 single-line text input dialog (e.g. New Page / New Folder / Rename).
Future<String?> showM3TextPrompt({
  required BuildContext context,
  required String title,
  required String hint,
  String initialValue = '',
  String? confirmLabel,
  IconData? icon,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _M3TextPromptDialog(
      title: title,
      hint: hint,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
      icon: icon,
    ),
  );
}

class _M3TextPromptDialog extends StatefulWidget {
  const _M3TextPromptDialog({
    required this.title,
    required this.hint,
    required this.initialValue,
    this.confirmLabel,
    this.icon,
  });

  final String title;
  final String hint;
  final String initialValue;
  final String? confirmLabel;
  final IconData? icon;

  @override
  State<_M3TextPromptDialog> createState() => _M3TextPromptDialogState();
}

class _M3TextPromptDialogState extends State<_M3TextPromptDialog> {
  late final TextEditingController _ctl = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _ctl.text.trim();
    if (v.isEmpty) return;
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: widget.icon == null ? null : Icon(widget.icon, size: 26),
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: _ctl,
          autofocus: true,
          decoration: InputDecoration(hintText: widget.hint),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: OpticalText(context.t('取消', 'Cancel')),
        ),
        FilledButton(
          onPressed: _submit,
          child: OpticalText(widget.confirmLabel ?? context.t('确定', 'Confirm')),
        ),
      ],
    );
  }
}

/// Unified Material 3 Expressive workspace quick search (Ctrl+K / Search Pill).
Future<void> showM3WorkspaceSearch({
  required BuildContext context,
  required SyncController sync,
  required void Function(Item item) onOpenNote,
  required void Function(Item item) onOpenTask,
  required void Function(Item item) onOpenCalendar,
  required void Function(Item item) onOpenInboxItem,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _M3WorkspaceSearchDialog(
      sync: sync,
      onOpenNote: onOpenNote,
      onOpenTask: onOpenTask,
      onOpenCalendar: onOpenCalendar,
      onOpenInboxItem: onOpenInboxItem,
    ),
  );
}

class _M3WorkspaceSearchDialog extends StatefulWidget {
  const _M3WorkspaceSearchDialog({
    required this.sync,
    required this.onOpenNote,
    required this.onOpenTask,
    required this.onOpenCalendar,
    required this.onOpenInboxItem,
  });

  final SyncController sync;
  final void Function(Item item) onOpenNote;
  final void Function(Item item) onOpenTask;
  final void Function(Item item) onOpenCalendar;
  final void Function(Item item) onOpenInboxItem;

  @override
  State<_M3WorkspaceSearchDialog> createState() => _M3WorkspaceSearchDialogState();
}

class _M3WorkspaceSearchDialogState extends State<_M3WorkspaceSearchDialog> {
  final _ctl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final q = _q.trim().toLowerCase();
    final hits = widget.sync.items.values
        .where((i) => i.lifecycle == Lifecycle.active && i.type != 'profile' && i.type != 'block' && !isTemplate(i))
        .where((i) {
          if (q.isEmpty) return true;
          return matchesQuery(i, q) || blockTextMatches(i, widget.sync.items, q);
        })
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 540),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('m3GlobalSearchField'),
                controller: _ctl,
                autofocus: true,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  hintText: context.t('搜索笔记、任务、日程、文件…', 'Search notes, tasks, schedule, files…'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _ctl.clear();
                            setState(() => _q = '');
                          },
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: hits.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Text(
                          context.t('没有找到匹配内容', 'No matching items'),
                          style: tt.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: hits.take(30).length,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (ctx, i) {
                          final item = hits[i];
                          final isCal = isCalendarType(item.type);
                          final isTask = TaskRecord.isTaskItem(item);
                          final isNote = isNoteType(item.type);
                          final icon = isCal
                              ? Icons.event_rounded
                              : isTask
                                  ? Icons.task_alt_rounded
                                  : isNote
                                      ? Icons.article_outlined
                                      : item.isFile
                                          ? Icons.insert_drive_file_outlined
                                          : item.isFolder
                                              ? Icons.folder_outlined
                                              : Icons.chat_bubble_outline_rounded;
                          final subtitle = isCal
                              ? calendarRoleLabel(CalendarEntry.fromItem(item)?.role ?? CalendarRole.event)
                              : typeLabel(item.type);
                          return ListTile(
                            leading: CircleAvatar(
                              radius: 18,
                              backgroundColor: scheme.secondaryContainer.withValues(alpha: 0.65),
                              child: Icon(icon, size: 18, color: scheme.onSecondaryContainer),
                            ),
                            title: Text(item.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () {
                              Navigator.pop(ctx);
                              if (isNote) {
                                widget.onOpenNote(item);
                              } else if (isTask) {
                                widget.onOpenTask(item);
                              } else if (isCal) {
                                widget.onOpenCalendar(item);
                              } else {
                                widget.onOpenInboxItem(item);
                              }
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows a native mobile bottom sheet on compact phone screens, and a clean
/// centered Material 3 Dialog on desktop/tablet screens (never a stretched
/// phone bottom sheet across a wide desktop monitor).
Future<T?> showM3AdaptiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxDialogWidth = 520,
}) {
  if (M3Tokens.isCompact(context)) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: builder,
    );
  }
  return showDialog<T>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxDialogWidth,
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 20),
          child: builder(ctx),
        ),
      ),
    ),
  );
}

enum M3CreateAction { note, task, event, countdown, subscription, uploadFile, folder }

/// Material 3 Expressive Quick-Create picker triggered by the primary FAB:
/// centered 2-column M3 Dialog on desktop/tablet, bottom sheet on mobile.
Future<M3CreateAction?> showM3QuickCreateSheet(BuildContext context) {
  final compact = M3Tokens.isCompact(context);
  return showM3AdaptiveSheet<M3CreateAction>(
    context: context,
    maxDialogWidth: 560,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      final tt = Theme.of(ctx).textTheme;
      final items = <(M3CreateAction, IconData, String, String)>[
        (M3CreateAction.note, Icons.article_outlined, ctx.t('新建笔记页面', 'New note page'), ctx.t('Notion 风格块文档', 'Block-based document')),
        (M3CreateAction.task, Icons.task_alt_rounded, ctx.t('新建任务', 'New task'), ctx.t('截止日期、子任务与优先级', 'Due date, subtasks & priority')),
        (M3CreateAction.event, Icons.event_rounded, ctx.t('新建日程', 'New event'), ctx.t('全天或定时提醒', 'All-day or timed event')),
        (M3CreateAction.countdown, Icons.timer_outlined, ctx.t('新建倒计时', 'New countdown'), ctx.t('实时日月时分秒读秒', 'Live adaptive countdown')),
        (M3CreateAction.subscription, Icons.autorenew_rounded, ctx.t('新建周期订阅', 'New subscription'), ctx.t('自动换算月均/年均账单', 'Recurring billing tracker')),
        (M3CreateAction.uploadFile, Icons.cloud_upload_outlined, ctx.t('上传文件', 'Upload files'), ctx.t('端到端加密断点续传', 'Encrypted resumable upload')),
        (M3CreateAction.folder, Icons.create_new_folder_outlined, ctx.t('新建文件夹', 'New folder'), ctx.t('整理收件箱与文件', 'Organize stream & files')),
      ];
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                      child: Text(ctx.t('快速新建', 'Create new'), style: tt.titleLarge),
                    ),
                  ),
                  if (!compact)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: IconButton(
                        tooltip: ctx.t('关闭', 'Close'),
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: compact
                      ? M3GroupedList(
                          children: [
                            for (final (action, icon, label, sub) in items)
                              ListTile(
                                key: Key('m3Create-${action.name}'),
                                leading: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: scheme.secondaryContainer.withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(icon, size: 20, color: scheme.onSecondaryContainer),
                                ),
                                title: Text(label),
                                subtitle: Text(sub),
                                trailing: Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                                onTap: () => Navigator.pop(ctx, action),
                              ),
                          ],
                        )
                      : LayoutBuilder(
                          builder: (_, box) {
                            final cardW = ((box.maxWidth - 10) / 2).clamp(180.0, 280.0);
                            return Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                for (final (action, icon, label, sub) in items)
                                  SizedBox(
                                    width: cardW,
                                    child: M3ExpressiveCard(
                                      borderRadius: BorderRadius.circular(18),
                                      color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
                                      padding: const EdgeInsets.all(14),
                                      onTap: () => Navigator.pop(ctx, action),
                                      child: Row(
                                        key: Key('m3Create-${action.name}'),
                                        children: [
                                          Container(
                                            width: 38,
                                            height: 38,
                                            decoration: BoxDecoration(
                                              color: scheme.secondaryContainer.withValues(alpha: 0.85),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Icon(icon, size: 19, color: scheme.onSecondaryContainer),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  label,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: tt.titleSmall,
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  sub,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: tt.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Option model for [M3EConnectedButtonGroup] and [M3EFilterGroup].
class M3EButtonOption<T> {
  const M3EButtonOption({
    required this.value,
    required this.label,
    this.icon,
    this.key,
  });

  final T value;
  final String label;
  final IconData? icon;
  final Key? key;
}

/// Official Material 3 Expressive (M3E) Connected Button Group.
///
/// Replaces the deprecated baseline `SegmentedButton`: outer ends are full
/// stadium pills, inner seams use 8dp micro-corners separated by a 2px gap, and
/// the selected segment shape-morphs into a full stadium pill with expressive
/// spring motion.
class M3EConnectedButtonGroup<T> extends StatelessWidget {
  const M3EConnectedButtonGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.tonal = false,
    this.height = 40,
  });

  final List<M3EButtonOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool tonal;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dur = M3EMotion.duration(context, M3EMotion.spatialDuration);
    final selBg = tonal ? scheme.secondaryContainer : scheme.primary;
    final selFg = tonal ? scheme.onSecondaryContainer : scheme.onPrimary;
    final restBg = scheme.surfaceContainerHigh;
    final restFg = scheme.onSurfaceVariant;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            () {
              final opt = options[i];
              final active = opt.value == selected;
              final first = i == 0;
              final last = i == options.length - 1;
              final radius = active
                  ? BorderRadius.circular(M3Tokens.rPill)
                  : BorderRadius.horizontal(
                      left: Radius.circular(first ? M3Tokens.rPill : 8),
                      right: Radius.circular(last ? M3Tokens.rPill : 8),
                    );
              return Semantics(
                button: true,
                selected: active,
                label: opt.label,
                excludeSemantics: true,
                child: AnimatedContainer(
                  duration: dur,
                  curve: M3EMotion.spatial,
                  height: height,
                  decoration: BoxDecoration(
                    color: active ? selBg : restBg,
                    borderRadius: radius,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: opt.key,
                      borderRadius: radius,
                      onTap: () => onSelected(opt.value),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: active ? 18 : 15),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (opt.icon != null) ...[
                              Icon(opt.icon, size: 17, color: active ? selFg : restFg),
                              const SizedBox(width: 6),
                            ],
                            OpticalText(
                              opt.label,
                              softWrap: false,
                              overflow: TextOverflow.visible,
                              style: (tt.labelLarge ?? const TextStyle(fontSize: 13.5)).copyWith(
                                fontSize: 13.5,
                                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                color: active ? selFg : restFg,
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
            }(),
          ],
        ],
      ),
    );
  }
}

/// Official Material 3 Expressive (M3E) Standard Filter Button Group.
///
/// Borderless tonal buttons whose shape morphs from a soft rounded rectangle
/// (12dp) at rest into a full stadium pill (999dp) when selected.
class M3EFilterGroup<T> extends StatelessWidget {
  const M3EFilterGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.wrap = false,
  });

  final List<M3EButtonOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dur = M3EMotion.duration(context, M3EMotion.spatialDuration);

    Widget buildChip(M3EButtonOption<T> opt) {
      final active = opt.value == selected;
      final radius = BorderRadius.circular(active ? M3Tokens.rPill : M3Tokens.rChip);
      return Semantics(
        button: true,
        selected: active,
        label: opt.label,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: dur,
          curve: M3EMotion.spatial,
          height: 36,
          decoration: BoxDecoration(
            color: active ? scheme.secondaryContainer : scheme.surfaceContainerHigh,
            borderRadius: radius,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: opt.key,
              borderRadius: radius,
              onTap: () => onSelected(opt.value),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: active ? 16 : 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (opt.icon != null) ...[
                      Icon(
                        opt.icon,
                        size: 16,
                        color: active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                    ],
                    OpticalText(
                      opt.label,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: (tt.labelMedium ?? const TextStyle(fontSize: 13)).copyWith(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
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

    if (wrap) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final o in options) buildChip(o)],
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            buildChip(options[i]),
          ],
        ],
      ),
    );
  }
}

/// Official Material 3 Expressive (M3E) Split Button:
/// Primary action capsule + 2px gap + trailing menu pill with rotating chevron.
class M3ESplitButton<T> extends StatefulWidget {
  const M3ESplitButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPrimaryPressed,
    required this.menuItems,
    required this.onMenuSelected,
    this.menuTooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPrimaryPressed;
  final List<PopupMenuEntry<T>> menuItems;
  final ValueChanged<T> onMenuSelected;
  final String? menuTooltip;

  @override
  State<M3ESplitButton<T>> createState() => _M3ESplitButtonState<T>();
}

class _M3ESplitButtonState<T> extends State<M3ESplitButton<T>> {
  bool _open = false;

  Future<void> _openMenu(BuildContext btnCtx) async {
    final box = btnCtx.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(btnCtx).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _open = true);
    try {
      final picked = await showMenu<T>(
        context: btnCtx,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(rect.left, rect.bottom + 6, rect.width, 1),
          Offset.zero & overlay.size,
        ),
        items: widget.menuItems,
      );
      if (picked != null && mounted) widget.onMenuSelected(picked);
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dur = M3EMotion.duration(context, M3EMotion.spatialDuration);
    const leftRadius = BorderRadius.horizontal(
      left: Radius.circular(M3Tokens.rPill),
      right: Radius.circular(6),
    );
    final rightRadius = _open
        ? BorderRadius.circular(M3Tokens.rPill)
        : const BorderRadius.horizontal(
            left: Radius.circular(6),
            right: Radius.circular(M3Tokens.rPill),
          );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: scheme.primary,
          borderRadius: leftRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onPrimaryPressed,
            child: SizedBox(
              height: 40,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 14, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.icon, size: 18, color: scheme.onPrimary),
                    const SizedBox(width: 7),
                    OpticalText(
                      widget.label,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: (tt.labelLarge ?? const TextStyle(fontSize: 14)).copyWith(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        Builder(
          builder: (btnCtx) => Tooltip(
            message: widget.menuTooltip ?? context.t('更多新建选项', 'More options'),
            child: AnimatedContainer(
              duration: dur,
              curve: M3EMotion.spatial,
              width: 38,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: rightRadius,
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => _openMenu(btnCtx),
                  child: Center(
                    child: AnimatedRotation(
                      turns: _open ? 0.5 : 0.0,
                      duration: dur,
                      curve: M3EMotion.spatial,
                      child: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: scheme.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Official Material 3 Expressive (M3E) Borderless Full-Pill Search Bar.
class M3ESearchBar extends StatelessWidget {
  const M3ESearchBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.autofocus = false,
    this.height = 44,
    this.onClear,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  final double height;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasText = controller.text.isNotEmpty;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(M3Tokens.rPill),
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          hintText: hintText,
          prefixIcon: Icon(Icons.search_rounded, size: 19, color: scheme.onSurfaceVariant),
          prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 36),
          suffixIcon: !hasText
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 17),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                    onClear?.call();
                  },
                ),
        ),
      ),
    );
  }
}
