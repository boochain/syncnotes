import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../calendar/model.dart';
import '../l10n/strings.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import '../widgets/ui.dart';
import 'studio_theme.dart';

/// Pure Gaussian frosted glass surface for subtle bars/overlays.
/// ALWAYS renders opaque matte on native Windows (snow-screen fix).
class StudioFrost extends StatelessWidget {
  const StudioFrost({
    super.key,
    required this.child,
    this.color,
    this.opacity,
    this.border,
    this.borderRadius,
    this.shadows,
    this.padding,
    this.sigma = 22,
  });

  final Widget child;
  final Color? color;
  final double? opacity;
  final BoxBorder? border;
  final BorderRadius? borderRadius;
  final List<BoxShadow>? shadows;
  final EdgeInsetsGeometry? padding;
  final double sigma;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final blurOn = StudioTokens.allowBlur(context, enabled: StudioConfigScope.frostedOf(context));
    final radius = borderRadius ?? BorderRadius.zero;
    final base = color ?? p.sidebar;
    final alpha = opacity ?? (blurOn ? (p.isDark ? 0.82 : 0.86) : 1.0);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: base.withValues(alpha: alpha),
        borderRadius: radius,
        border: border,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (!blurOn) {
      return RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
          child: ClipRRect(borderRadius: radius, child: box),
        ),
      );
    }
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: box,
          ),
        ),
      ),
    );
  }
}

enum StudioBtnVariant { primary, subtle, outline, ghost, danger }

/// Single unified optically-aligned push button for the entire Studio UI.
/// Guarantees icon at 0.0px vertical center and Chinese/Latin text optically
/// matched to the exact same visual baseline (`<= 0.5px`).
class StudioButton extends StatelessWidget {
  const StudioButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = StudioBtnVariant.primary,
    this.height = 32,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final StudioBtnVariant variant;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final enabled = onPressed != null;
    final (bg, fg, borderColor) = switch (variant) {
      StudioBtnVariant.primary => (p.accent, p.onAccent, Colors.transparent),
      StudioBtnVariant.subtle => (p.fill, p.ink, Colors.transparent),
      StudioBtnVariant.outline => (Colors.transparent, p.ink, p.border),
      StudioBtnVariant.ghost => (Colors.transparent, p.ink2, Colors.transparent),
      StudioBtnVariant.danger => (p.dangerSoft, p.danger, Colors.transparent),
    };
    final br = BorderRadius.circular(p.pillButtons ? 999 : p.controlRadius);
    return Opacity(
      opacity: enabled ? 1.0 : 0.42,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: br,
          side: borderColor == Colors.transparent ? BorderSide.none : BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          hoverColor: variant == StudioBtnVariant.primary ? Colors.white.withValues(alpha: 0.10) : p.hover,
          child: SizedBox(
            height: height,
            width: expand ? double.infinity : null,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: variant == StudioBtnVariant.ghost ? 8 : (icon != null ? 11 : 13),
              ),
              child: Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 15, color: fg),
                    const SizedBox(width: 6),
                  ],
                  OpticalText(
                    label,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: variant == StudioBtnVariant.ghost ? FontWeight.w500 : FontWeight.w600,
                      color: fg,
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
}

/// Crisp square monochrome icon button (zero oversized 48dp desktop bloat).
class StudioIconButton extends StatelessWidget {
  const StudioIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.active = false,
    this.danger = false,
    this.size = 30,
    this.iconSize = 16,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool active;
  final bool danger;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final fg = danger ? p.danger : (active ? p.accent : p.ink2);
    final btn = Material(
      color: active ? p.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(p.controlRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        hoverColor: p.hover,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(child: Icon(icon, size: iconSize, color: fg)),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Option item for [StudioSegmented].
class StudioOption<T> {
  const StudioOption({required this.value, required this.label, this.key});
  final T value;
  final String label;
  final Key? key;
}

/// Clean Linear / Apple-grade sliding segmented control with optical alignment.
class StudioSegmented<T> extends StatelessWidget {
  const StudioSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.height = 30,
    this.expand = false,
  });

  final List<StudioOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final rTrack = p.pillButtons ? 999.0 : p.controlRadius;
    final rThumb = p.pillButtons ? 999.0 : (p.controlRadius - 2).clamp(4.0, 12.0);
    Widget buildSeg(StudioOption<T> opt) {
      final active = opt.value == selected;
      final child = Semantics(
        button: true,
        selected: active,
        label: opt.label,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          height: height - 4,
          decoration: BoxDecoration(
            color: active ? (p.isDark ? const Color(0xFF2B2D36) : Colors.white) : Colors.transparent,
            borderRadius: BorderRadius.circular(rThumb),
            boxShadow: active && !p.isDark
                ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))]
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: opt.key,
              onTap: () => onSelected(opt.value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                child: Center(
                  child: OpticalText(
                    opt.label,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? p.ink : p.ink2,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: child) : child;
    }

    final track = Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(rTrack),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            buildSeg(options[i]),
          ],
        ],
      ),
    );
    return expand ? track : SingleChildScrollView(scrollDirection: Axis.horizontal, child: track);
  }
}

/// Crisp single-header pane bar (50px height, 1px bottom hairline, ZERO duplicate titles!).
class StudioPaneHeader extends StatelessWidget {
  const StudioPaneHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.center,
    this.trailing = const [],
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? center;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Container(
      height: StudioTokens.headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: p.canvas,
        border: Border(bottom: BorderSide(color: p.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 8),
          ],
          if (center == null)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  OpticalText(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                      letterSpacing: -0.15,
                      height: 1.2,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OpticalText(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: p.ink3,
                          fontFeatures: StudioTokens.tabular,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            )
          else ...[
            OpticalText(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: p.ink,
                letterSpacing: -0.15,
                height: 1.2,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Center(child: center!)),
            const SizedBox(width: 12),
          ],
          for (var i = 0; i < trailing.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            trailing[i],
          ],
        ],
      ),
    );
  }
}

/// Compact recessed search input matching Linear / Apple Notes density.
class StudioSearchInput extends StatelessWidget {
  const StudioSearchInput({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.autofocus = false,
    this.height = 32,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(p.controlRadius),
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: 13, color: p.ink, height: 1.25),
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          hintText: hint,
          hintStyle: TextStyle(fontSize: 13, color: p.ink3),
          prefixIcon: Icon(CupertinoIcons.search, size: 14, color: p.ink3),
          prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 28),
          suffixIcon: controller.text.isEmpty
              ? null
              : GestureDetector(
                  onTap: () {
                    controller.clear();
                    onChanged('');
                  },
                  child: Icon(CupertinoIcons.clear_circled_solid, size: 14, color: p.ink3),
                ),
          suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        ),
      ),
    );
  }
}

/// Quiet sync dot + status label (tap to sync / reconnect).
class StudioSyncBadge extends StatelessWidget {
  const StudioSyncBadge({super.key, required this.sync, this.iconOnly = false});

  final SyncController sync;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final status = sync.status;
    final expired = sync.authExpired;
    final dot = expired || status == SyncStatus.offline
        ? p.danger
        : (status == SyncStatus.online ? p.success : p.accent);
    final busy = !expired && (status == SyncStatus.connecting || status == SyncStatus.syncing);
    final label = expired
        ? context.t('登录过期', 'Expired')
        : switch (status) {
            SyncStatus.online => context.t('已同步', 'Synced'),
            SyncStatus.connecting => context.t('连接中', 'Connecting'),
            SyncStatus.syncing => context.t('同步中', 'Syncing'),
            SyncStatus.offline => context.t('离线 · 重连', 'Offline'),
            SyncStatus.signedOut => context.t('未登录', 'Signed out'),
          };
    void onTap() {
      if (busy) return;
      if (expired) {
        sync.logout();
      } else if (status == SyncStatus.offline) {
        sync.reconnect(manual: true);
      } else {
        sync.syncNow();
      }
    }

    return Tooltip(
      message: label,
      child: InkWell(
        key: const Key('studioSyncBadge'),
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: iconOnly ? 6 : 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox(
                  width: 9,
                  height: 9,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: dot),
                )
              else
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
              if (!iconOnly) ...[
                const SizedBox(width: 6),
                OpticalText(
                  label,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: expired || status == SyncStatus.offline ? p.danger : p.ink3,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Calm, minimalist empty state (no cartoon boxes or loud badges).
class StudioEmpty extends StatelessWidget {
  const StudioEmpty({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 28, color: p.ink3),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.ink),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.ink3, height: 1.45),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 14),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean Apple / Things 3 circular task checkbox.
class StudioCheckbox extends StatelessWidget {
  const StudioCheckbox({
    super.key,
    required this.checked,
    required this.onTap,
    this.overdue = false,
    this.size = 18,
  });

  final bool checked;
  final VoidCallback? onTap;
  final bool overdue;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: checked ? p.accent : Colors.transparent,
            border: Border.all(
              color: checked ? p.accent : (overdue ? p.danger : p.ink3),
              width: 1.5,
            ),
          ),
          child: checked
              ? Icon(CupertinoIcons.checkmark, size: size * 0.62, color: p.onAccent)
              : null,
        ),
      ),
    );
  }
}

/// Relative time string with clean Chinese/English phrasing.
String studioRelativeTime(DateTime dt, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final diff = ref.difference(dt);
  if (diff.inSeconds.abs() < 60) return tr('刚刚', 'Now');
  if (diff.inMinutes < 60 && !diff.isNegative) return tr('${diff.inMinutes}分钟前', '${diff.inMinutes}m');
  if (diff.inHours < 24 && dt.day == ref.day && !diff.isNegative) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
  if (diff.inDays < 7 && !diff.isNegative) return tr('${diff.inDays}天前', '${diff.inDays}d');
  if (dt.year == ref.year) return '${dt.month}/${dt.day}';
  return '${dt.year}/${dt.month}/${dt.day}';
}

Future<bool> showStudioConfirm({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final p = StudioPalette.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        StudioButton(
          variant: StudioBtnVariant.ghost,
          label: cancelLabel ?? ctx.t('取消', 'Cancel'),
          onPressed: () => Navigator.pop(ctx, false),
        ),
        const SizedBox(width: 6),
        StudioButton(
          variant: destructive ? StudioBtnVariant.danger : StudioBtnVariant.primary,
          label: confirmLabel,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );
  // Keep palette referenced for lints when unused.
  assert(p.ink.a >= 0);
  return ok == true;
}

Future<String?> showStudioTextPrompt({
  required BuildContext context,
  required String title,
  required String hint,
  String initialValue = '',
  String? confirmLabel,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _StudioTextPrompt(
      title: title,
      hint: hint,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
    ),
  );
}

class _StudioTextPrompt extends StatefulWidget {
  const _StudioTextPrompt({
    required this.title,
    required this.hint,
    required this.initialValue,
    this.confirmLabel,
  });

  final String title;
  final String hint;
  final String initialValue;
  final String? confirmLabel;

  @override
  State<_StudioTextPrompt> createState() => _StudioTextPromptState();
}

class _StudioTextPromptState extends State<_StudioTextPrompt> {
  late final _ctl = TextEditingController(text: widget.initialValue);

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
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
        child: TextField(
          controller: _ctl,
          autofocus: true,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(hintText: widget.hint),
        ),
      ),
      actions: [
        StudioButton(
          variant: StudioBtnVariant.ghost,
          label: context.t('取消', 'Cancel'),
          onPressed: () => Navigator.pop(context),
        ),
        const SizedBox(width: 6),
        StudioButton(
          label: widget.confirmLabel ?? context.t('确定', 'Confirm'),
          onPressed: _submit,
        ),
      ],
    );
  }
}

/// Linear / Spotlight-grade Command Palette (`Ctrl+K` / `⌘K`).
Future<void> showStudioCommandPalette({
  required BuildContext context,
  required SyncController sync,
  required void Function(Item item) onOpenItem,
  required VoidCallback onNewNote,
  required VoidCallback onNewTask,
  required VoidCallback onNewEvent,
  required VoidCallback onUploadFile,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _StudioCommandPalette(
      sync: sync,
      onOpenItem: onOpenItem,
      onNewNote: onNewNote,
      onNewTask: onNewTask,
      onNewEvent: onNewEvent,
      onUploadFile: onUploadFile,
    ),
  );
}

class _StudioCommandPalette extends StatefulWidget {
  const _StudioCommandPalette({
    required this.sync,
    required this.onOpenItem,
    required this.onNewNote,
    required this.onNewTask,
    required this.onNewEvent,
    required this.onUploadFile,
  });

  final SyncController sync;
  final void Function(Item item) onOpenItem;
  final VoidCallback onNewNote;
  final VoidCallback onNewTask;
  final VoidCallback onNewEvent;
  final VoidCallback onUploadFile;

  @override
  State<_StudioCommandPalette> createState() => _StudioCommandPaletteState();
}

class _StudioCommandPaletteState extends State<_StudioCommandPalette> {
  final _ctl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final q = _q.trim().toLowerCase();
    final hits = widget.sync.items.values
        .where((i) => i.lifecycle == Lifecycle.active && i.type != 'profile' && i.type != 'block' && !isTemplate(i))
        .where((i) => q.isEmpty || matchesQuery(i, q) || blockTextMatches(i, widget.sync.items, q))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    Widget cmdRow(IconData icon, String label, String trailing, VoidCallback onTap) {
      return InkWell(
        onTap: onTap,
        hoverColor: p.hover,
        borderRadius: BorderRadius.circular(p.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 15, color: p.ink2),
              const SizedBox(width: 10),
              Expanded(
                child: OpticalText(
                  label,
                  style: TextStyle(fontSize: 13.5, color: p.ink, height: 1.25),
                ),
              ),
              const SizedBox(width: 8),
              OpticalText(
                trailing,
                style: TextStyle(fontSize: 11.5, color: p.ink3, height: 1.2),
              ),
            ],
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 500),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: StudioSearchInput(
                key: const Key('studioCommandSearch'),
                controller: _ctl,
                autofocus: true,
                height: 38,
                hint: context.t('搜索笔记、待办、日程、文件或输入命令…', 'Search notes, tasks, events, files…'),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Divider(height: 1, color: p.divider),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(8),
                children: [
                  if (q.isEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                      child: Text(
                        context.t('快速操作', 'QUICK ACTIONS'),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3),
                      ),
                    ),
                    cmdRow(CupertinoIcons.doc_text, context.t('新建笔记页面', 'New note page'), context.t('笔记', 'Note'), () {
                      Navigator.pop(context);
                      widget.onNewNote();
                    }),
                    cmdRow(CupertinoIcons.checkmark_circle, context.t('新建待办任务', 'New task'), context.t('待办', 'Task'), () {
                      Navigator.pop(context);
                      widget.onNewTask();
                    }),
                    cmdRow(CupertinoIcons.calendar, context.t('新建日程 / 倒计时', 'New event / countdown'), context.t('日历', 'Calendar'), () {
                      Navigator.pop(context);
                      widget.onNewEvent();
                    }),
                    cmdRow(CupertinoIcons.cloud_upload, context.t('上传加密文件', 'Upload encrypted file'), context.t('文件', 'File'), () {
                      Navigator.pop(context);
                      widget.onUploadFile();
                    }),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                      child: Text(
                        context.t('最近更新', 'RECENT'),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.ink3),
                      ),
                    ),
                  ],
                  if (hits.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          context.t('未找到匹配内容', 'No matching items'),
                          style: TextStyle(fontSize: 13, color: p.ink3),
                        ),
                      ),
                    )
                  else
                    for (final item in hits.take(20))
                      cmdRow(
                        isCalendarType(item.type)
                            ? CupertinoIcons.calendar
                            : TaskRecord.isTaskItem(item)
                                ? CupertinoIcons.checkmark_circle
                                : isNoteType(item.type)
                                    ? CupertinoIcons.doc_text
                                    : item.isFile
                                        ? CupertinoIcons.doc
                                        : item.isFolder
                                            ? CupertinoIcons.folder
                                            : CupertinoIcons.text_quote,
                        item.displayTitle,
                        isCalendarType(item.type)
                            ? calendarRoleLabel(CalendarEntry.fromItem(item)?.role ?? CalendarRole.event)
                            : typeLabel(item.type),
                        () {
                          Navigator.pop(context);
                          widget.onOpenItem(item);
                        },
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
