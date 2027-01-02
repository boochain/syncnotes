import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../calendar/model.dart';
import '../l10n/strings.dart';
import '../m3/m3_components.dart';
import '../sync/controller.dart';
import '../sync/inbox.dart';
import '../sync/models.dart';
import '../tasks/model.dart';
import '../widgets/ui.dart';
import 'apple_theme.dart';

/// Pure Gaussian frosted vibrancy surface (macOS / iOS material).
///
/// Uses [BackdropFilter] Gaussian blur ONLY when [AppleTokens.allowBlur] is
/// true; ALWAYS renders solid/tinted matte on native Windows (preserving the
/// Windows snow-screen fix). Never uses liquid glass or refraction.
class AppleFrostSurface extends StatelessWidget {
  const AppleFrostSurface({
    super.key,
    required this.child,
    this.borderRadius,
    this.padding,
    this.sigma = 26,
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
    final pal = ApplePalette.of(context);
    final blurOn = !forceMatte && AppleTokens.allowBlur(context, enabled: AppleConfigScope.frostedOf(context));
    final radius = borderRadius ?? BorderRadius.zero;
    final base = tintColor ?? pal.sidebar;
    final alpha = tintOpacity ?? (blurOn ? (pal.isDark ? 0.80 : 0.84) : 1.0);
    final inner = Container(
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
          child: ClipRRect(borderRadius: radius, child: inner),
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
            child: inner,
          ),
        ),
      ),
    );
  }
}

/// Clean Apple card with crisp 14dp corners, 0.5px hairline edge, and whisper shadow.
class AppleCard extends StatelessWidget {
  const AppleCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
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
    final pal = ApplePalette.of(context);
    final br = borderRadius ?? BorderRadius.circular(AppleTokens.rCard);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? pal.card,
        borderRadius: br,
        border: Border.all(color: pal.stroke, width: 0.5),
        boxShadow: pal.isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0A000000),
                  blurRadius: 12,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: br,
        child: Material(
          type: MaterialType.transparency,
          child: onTap == null
              ? Padding(padding: padding, child: child)
              : InkWell(
                  onTap: onTap,
                  borderRadius: br,
                  hoverColor: pal.hover,
                  child: Padding(padding: padding, child: child),
                ),
        ),
      ),
    );
  }
}

/// Authentic iOS / macOS Inset Grouped Table container (`12dp` rounded card
/// with crisp `0.5px` inset hairline separators and quiet section header/footer).
class AppleGroupedSection extends StatelessWidget {
  const AppleGroupedSection({
    super.key,
    this.header,
    this.trailing,
    this.footer,
    required this.children,
    this.dividerIndent = 16,
  });

  final String? header;
  final Widget? trailing;
  final String? footer;
  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (header != null || trailing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 8, 7),
            child: Row(
              children: [
                if (header != null)
                  Expanded(
                    child: Text(
                      header!,
                      style: tt.labelMedium?.copyWith(
                        color: pal.secondaryLabel,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ?trailing,
              ],
            ),
          ),
        AppleCard(
          borderRadius: BorderRadius.circular(AppleTokens.rGroup),
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 0.5,
                    thickness: 0.5,
                    indent: dividerIndent,
                    color: pal.separator,
                  ),
                children[i],
              ],
            ],
          ),
        ),
        if (footer != null && footer!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 7, 12, 0),
            child: Text(
              footer!,
              style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
            ),
          ),
      ],
    );
  }
}

/// Authentic macOS / iOS rounded-square 28×28 icon badge used inside Settings
/// and Apple Reminders smart tiles (never dull gray blocks).
class AppleIconBadge extends StatelessWidget {
  const AppleIconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 28,
    this.iconSize = 16,
    this.circle = false,
  });

  final IconData icon;
  final Color color;
  final double size;
  final double iconSize;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(7),
      ),
      child: Icon(icon, size: iconSize, color: Colors.white),
    );
  }
}

/// Uniform inset-grouped Apple row with strictly centered leading badge, label,
/// optional subtitle, trailing control, and disclosure chevron.
class AppleListRow extends StatelessWidget {
  const AppleListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showChevron = false,
    this.destructive = false,
    this.onTap,
    this.padding,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showChevron;
  final bool destructive;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Padding(
        padding: padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyLarge?.copyWith(
                      color: destructive ? pal.red : pal.label,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: pal.secondaryLabel),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              trailing!,
            ],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(CupertinoIcons.chevron_forward, size: 15, color: pal.tertiaryLabel),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return body;
    return InkWell(
      onTap: onTap,
      hoverColor: pal.hover,
      child: body,
    );
  }
}

/// Option item for [AppleSlidingSegmented].
class AppleSegmentOption<T> {
  const AppleSegmentOption({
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

/// Authentic macOS / iOS Sliding Segmented Control with optically centered
/// Chinese/Latin labels and icons (`<= 0.5px` visual center accuracy).
class AppleSlidingSegmented<T> extends StatelessWidget {
  const AppleSlidingSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.height = 34,
    this.expand = false,
  });

  final List<AppleSegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final dur = AppleMotion.duration(context, AppleMotion.fast);

    Widget buildSeg(AppleSegmentOption<T> opt) {
      final active = opt.value == selected;
      final item = Semantics(
        button: true,
        selected: active,
        label: opt.label,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: dur,
          curve: AppleMotion.easeOut,
          height: height - 4,
          decoration: BoxDecoration(
            color: active ? (pal.isDark ? const Color(0xFF3A3A3C) : Colors.white) : Colors.transparent,
            borderRadius: BorderRadius.circular(AppleTokens.rThumb),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: pal.isDark ? 0.36 : 0.10),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: opt.key,
              borderRadius: BorderRadius.circular(AppleTokens.rThumb),
              onTap: () => onSelected(opt.value),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: Row(
                  mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (opt.icon != null) ...[
                      Icon(
                        opt.icon,
                        size: 14,
                        color: active ? pal.label : pal.secondaryLabel,
                      ),
                      const SizedBox(width: 5),
                    ],
                    OpticalText(
                      opt.label,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: (tt.labelMedium ?? const TextStyle(fontSize: 13)).copyWith(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active ? pal.label : pal.secondaryLabel,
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
      return expand ? Expanded(child: item) : item;
    }

    final track = Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: pal.fill,
        borderRadius: BorderRadius.circular(AppleTokens.rControl),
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
    if (expand) return track;
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: track);
  }
}

enum AppleButtonTone { filled, tinted, gray, plain, destructive }

/// Authentic Apple push button with symmetric vertical bounds + [OpticalText]
/// so leading icon and Chinese/Latin text always share the exact visual center.
class AppleButton extends StatelessWidget {
  const AppleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = AppleButtonTone.filled,
    this.pill = false,
    this.height = 36,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppleButtonTone tone;
  final bool pill;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    final enabled = onPressed != null;
    final (bg, fg) = switch (tone) {
      AppleButtonTone.filled => (pal.accentFill, pal.onAccent),
      AppleButtonTone.tinted => (pal.accentTint, pal.accent),
      AppleButtonTone.gray => (pal.fill, pal.label),
      AppleButtonTone.plain => (Colors.transparent, pal.accent),
      AppleButtonTone.destructive => (pal.red.withValues(alpha: pal.isDark ? 0.22 : 0.12), pal.red),
    };
    final br = BorderRadius.circular(pill ? AppleTokens.rPill : AppleTokens.rControl);
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Material(
        color: bg,
        borderRadius: br,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          borderRadius: br,
          child: SizedBox(
            height: height,
            width: expand ? double.infinity : null,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tone == AppleButtonTone.plain ? 8 : (pill ? 15 : 13),
              ),
              child: Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ],
                  OpticalText(
                    label,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: (tt.labelLarge ?? const TextStyle(fontSize: 13.5)).copyWith(
                      fontSize: 13.5,
                      fontWeight: tone == AppleButtonTone.plain ? FontWeight.w500 : FontWeight.w600,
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

/// Recessed macOS / iOS Search Field (`r = 10`, clean magnifying glass + clear X).
class AppleSearchField extends StatelessWidget {
  const AppleSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.autofocus = false,
    this.height = 36,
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
    final pal = ApplePalette.of(context);
    final hasText = controller.text.isNotEmpty;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: pal.fill,
        borderRadius: BorderRadius.circular(AppleTokens.rControl),
      ),
      alignment: Alignment.center,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: pal.label),
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          hintText: hintText,
          hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(color: pal.tertiaryLabel),
          prefixIcon: Icon(CupertinoIcons.search, size: 16, color: pal.tertiaryLabel),
          prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 32),
          suffixIcon: !hasText
              ? null
              : IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: Icon(CupertinoIcons.clear_circled_solid, size: 16, color: pal.tertiaryLabel),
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

/// Quiet Apple sync status pill (tap to sync now or manually reconnect).
class AppleSyncPill extends StatelessWidget {
  const AppleSyncPill({super.key, required this.sync, this.compact = false});

  final SyncController sync;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
    final status = sync.status;
    final expired = sync.authExpired;
    final dotColor = expired
        ? pal.red
        : switch (status) {
            SyncStatus.online => pal.green,
            SyncStatus.connecting || SyncStatus.syncing => pal.accent,
            SyncStatus.offline => pal.red,
            SyncStatus.signedOut => pal.tertiaryLabel,
          };
    final label = expired
        ? context.t('登录过期', 'Sign in again')
        : switch (status) {
            SyncStatus.online => context.t('已同步', 'Synced'),
            SyncStatus.connecting => context.t('连接中', 'Connecting'),
            SyncStatus.syncing => context.t('同步中', 'Syncing'),
            SyncStatus.offline => context.t('离线 · 重连', 'Offline · Retry'),
            SyncStatus.signedOut => context.t('未登录', 'Signed out'),
          };
    final busy = !expired && (status == SyncStatus.connecting || status == SyncStatus.syncing);
    final isAlert = expired || status == SyncStatus.offline;
    return Material(
      color: isAlert ? pal.red.withValues(alpha: pal.isDark ? 0.22 : 0.12) : pal.fill,
      borderRadius: BorderRadius.circular(AppleTokens.rPill),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('appleSyncPill'),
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
        child: SizedBox(
          height: 28,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (busy)
                  SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(strokeWidth: 1.6, color: dotColor),
                  )
                else
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                  ),
                const SizedBox(width: 6),
                OpticalText(
                  compact && status == SyncStatus.offline && !expired ? context.t('重连', 'Retry') : label,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isAlert ? pal.red : pal.secondaryLabel,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean Apple empty state (quiet SF glyph + centered typography).
class AppleEmptyState extends StatelessWidget {
  const AppleEmptyState({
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
    final pal = ApplePalette.of(context);
    final tt = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: pal.fill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, size: 28, color: pal.secondaryLabel),
              ),
              const SizedBox(height: 14),
              Text(title, textAlign: TextAlign.center, style: tt.titleLarge),
              if (message != null && message!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium?.copyWith(color: pal.secondaryLabel),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 16),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Centered Apple Sheet on desktop/tablet, native modal bottom sheet on mobile.
Future<T?> showAppleAdaptiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxDialogWidth = 500,
}) {
  if (AppleTokens.isCompact(context)) {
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
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.84,
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 18),
          child: builder(ctx),
        ),
      ),
    ),
  );
}

Future<bool> showAppleConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  Key? confirmKey,
}) async {
  final pal = ApplePalette.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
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
              ? FilledButton.styleFrom(backgroundColor: pal.red, foregroundColor: Colors.white)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: OpticalText(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}

Future<String?> showAppleTextPrompt({
  required BuildContext context,
  required String title,
  required String hint,
  String initialValue = '',
  String? confirmLabel,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _AppleTextPromptDialog(
      title: title,
      hint: hint,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
    ),
  );
}

class _AppleTextPromptDialog extends StatefulWidget {
  const _AppleTextPromptDialog({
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
  State<_AppleTextPromptDialog> createState() => _AppleTextPromptDialogState();
}

class _AppleTextPromptDialogState extends State<_AppleTextPromptDialog> {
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
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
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

/// Spotlight-style Apple workspace search modal (`⌘K` / Search button).
Future<void> showAppleWorkspaceSearch({
  required BuildContext context,
  required SyncController sync,
  required void Function(Item item) onOpenNote,
  required void Function(Item item) onOpenTask,
  required void Function(Item item) onOpenCalendar,
  required void Function(Item item) onOpenInboxItem,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _AppleSpotlightDialog(
      sync: sync,
      onOpenNote: onOpenNote,
      onOpenTask: onOpenTask,
      onOpenCalendar: onOpenCalendar,
      onOpenInboxItem: onOpenInboxItem,
    ),
  );
}

class _AppleSpotlightDialog extends StatefulWidget {
  const _AppleSpotlightDialog({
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
  State<_AppleSpotlightDialog> createState() => _AppleSpotlightDialogState();
}

class _AppleSpotlightDialogState extends State<_AppleSpotlightDialog> {
  final _ctl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = ApplePalette.of(context);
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
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppleSearchField(
                key: const Key('appleSpotlightField'),
                controller: _ctl,
                autofocus: true,
                height: 40,
                hintText: context.t('聚焦搜索笔记、任务、日程、文件…', 'Search notes, reminders, calendar, files…'),
                onChanged: (v) => setState(() => _q = v),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: hits.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Text(
                          context.t('没有找到匹配内容', 'No matching items'),
                          style: tt.bodyMedium?.copyWith(color: pal.secondaryLabel),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: hits.take(30).length,
                        separatorBuilder: (_, _) => Divider(height: 0.5, indent: 46, color: pal.separator),
                        itemBuilder: (ctx, i) {
                          final item = hits[i];
                          final isCal = isCalendarType(item.type);
                          final isTask = TaskRecord.isTaskItem(item);
                          final isNote = isNoteType(item.type);
                          final (icon, badgeColor) = isCal
                              ? (CupertinoIcons.calendar, pal.red)
                              : isTask
                                  ? (CupertinoIcons.checkmark_circle_fill, pal.accent)
                                  : isNote
                                      ? (CupertinoIcons.doc_text_fill, pal.orange)
                                      : item.isFile
                                          ? (CupertinoIcons.doc_fill, pal.teal)
                                          : item.isFolder
                                              ? (CupertinoIcons.folder_fill, pal.indigo)
                                              : (CupertinoIcons.chat_bubble_fill, pal.green);
                          final subtitle = isCal
                              ? calendarRoleLabel(CalendarEntry.fromItem(item)?.role ?? CalendarRole.event)
                              : typeLabel(item.type);
                          return AppleListRow(
                            leading: AppleIconBadge(icon: icon, color: badgeColor, size: 28, iconSize: 15),
                            title: item.displayTitle,
                            subtitle: subtitle,
                            showChevron: true,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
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

/// Apple Quick-Create Sheet (reuse M3CreateAction enum for domain actions).
Future<M3CreateAction?> showAppleQuickCreateSheet(BuildContext context) {
  final compact = AppleTokens.isCompact(context);
  return showAppleAdaptiveSheet<M3CreateAction>(
    context: context,
    maxDialogWidth: 500,
    builder: (ctx) {
      final pal = ApplePalette.of(ctx);
      final tt = Theme.of(ctx).textTheme;
      final items = <(M3CreateAction, IconData, Color, String, String)>[
        (M3CreateAction.note, CupertinoIcons.doc_text_fill, pal.orange, ctx.t('新建笔记页面', 'New note page'), ctx.t('块文档编辑器', 'Block-based note')),
        (M3CreateAction.task, CupertinoIcons.checkmark_circle_fill, pal.accent, ctx.t('新建提醒任务', 'New reminder'), ctx.t('截止日期、子任务与旗标', 'Due date, subtasks & priority')),
        (M3CreateAction.event, CupertinoIcons.calendar, pal.red, ctx.t('新建日程', 'New event'), ctx.t('全天或定时提醒', 'All-day or timed event')),
        (M3CreateAction.countdown, CupertinoIcons.timer_fill, pal.indigo, ctx.t('新建倒计时', 'New countdown'), ctx.t('实时日月时分秒倒数', 'Live adaptive countdown')),
        (M3CreateAction.subscription, CupertinoIcons.arrow_2_circlepath, pal.green, ctx.t('新建周期订阅', 'New subscription'), ctx.t('月均/年均账单管理', 'Recurring billing tracker')),
        (M3CreateAction.uploadFile, CupertinoIcons.cloud_upload_fill, pal.teal, ctx.t('上传加密文件', 'Upload files'), ctx.t('端到端加密断点续传', 'Encrypted resumable upload')),
        (M3CreateAction.folder, CupertinoIcons.folder_badge_plus, const Color(0xFF8E8E93), ctx.t('新建文件夹', 'New folder'), ctx.t('整理信息流与文件', 'Organize stream & files')),
      ];
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(ctx.t('新建内容', 'Create New'), style: tt.titleLarge),
                    ),
                  ),
                  if (!compact)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: IconButton(
                        tooltip: ctx.t('关闭', 'Close'),
                        icon: Icon(CupertinoIcons.xmark_circle_fill, size: 22, color: pal.tertiaryLabel),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: AppleGroupedSection(
                    dividerIndent: 56,
                    children: [
                      for (final (action, icon, color, label, sub) in items)
                        AppleListRow(
                          key: Key('appleCreate-${action.name}'),
                          leading: AppleIconBadge(icon: icon, color: color, size: 30, iconSize: 16),
                          title: label,
                          subtitle: sub,
                          showChevron: true,
                          onTap: () => Navigator.pop(ctx, action),
                        ),
                    ],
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
