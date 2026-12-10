/// Shared building blocks for the v0.9 visual language (Fluent 2 desktop,
/// Material 3 Android, Notion-like web). Pages compose these instead of
/// hand-rolling headers, chips and empty states. See docs/v0.9-design-system.md.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'frost.dart';
import 'wallpaper.dart';

/// True when the pointer is a mouse (desktop, web). Hover-only affordances
/// stay visible on touch platforms.
bool get hoverCapable =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Large page title with an optional context line and a command bar.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.bottom,
    this.compact = false,
    this.padding,
  });

  final String title;
  final Widget? subtitle;
  final List<Widget> actions;
  final Widget? bottom;

  /// Narrow layouts use the headline size; wide ones use [AppText.display].
  final bool compact;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Padding(
      padding:
          padding ??
          // Same gutter as the content below it (one layout grid).
          EdgeInsets.fromLTRB(
            compact ? PageInsets.mobile : PageInsets.desktop,
            compact ? Space.m : Space.xl,
            compact ? PageInsets.mobile : PageInsets.desktop,
            Space.l,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            // Actions line up with the title line (not the title+subtitle block).
            crossAxisAlignment: title.isEmpty ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (title.isNotEmpty)
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (compact ? AppText.headline : AppText.display).style.copyWith(color: colors.text),
                      ),
                    if (subtitle != null) ...[
                      if (title.isNotEmpty) const SizedBox(height: 2),
                      DefaultTextStyle.merge(
                        style: AppText.caption.style.copyWith(color: colors.text2),
                        child: subtitle!,
                      ),
                    ],
                  ],
                ),
              ),
              for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: Space.xs + 2), actions[i]],
            ],
          ),
          if (bottom != null) ...[const SizedBox(height: Space.m), bottom!],
        ],
      ),
    );
  }
}

class Segment<T> {
  const Segment({required this.value, required this.label, this.icon, this.count, this.key, this.tooltip});

  final T value;
  final String label;
  final IconData? icon;
  final int? count;
  final Key? key;
  final String? tooltip;
}

/// Pill segmented control: a sunken track with a raised thumb on the
/// selected segment (Windows 11 / iOS style). Icon-only when [iconOnly].
class PillSegmented<T> extends StatelessWidget {
  const PillSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.iconOnly = false,
    this.dense = false,
    this.expand = false,
  });

  final List<Segment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool iconOnly;
  final bool dense;

  /// Fill the available width; every segment gets an equal share.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final height = dense ? Sizes.compact : m.control;
    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: baseWash(colors), borderRadius: BorderRadius.circular(m.controlRadius + 2)),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final s in segments)
            if (expand) Expanded(child: _segment(context, colors, s, height)) else _segment(context, colors, s, height),
        ],
      ),
    );
  }

  Widget _segment(BuildContext context, AppColors colors, Segment<T> s, double height) {
    final on = s.value == selected;
    final fg = on ? colors.text : colors.text2;
    Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (s.icon != null) Icon(s.icon, size: 16, color: on ? colors.accent : fg),
        if (s.icon != null && !iconOnly) const SizedBox(width: Space.xs + 2),
        if (!iconOnly) Text(s.label, style: (on ? AppText.bodyStrong : AppText.body).style.copyWith(color: fg)),
        if (!iconOnly && s.count != null && s.count! > 0) ...[
          const SizedBox(width: Space.xs + 2),
          Text('${s.count}', style: AppText.caption.style.copyWith(color: colors.text3)),
        ],
      ],
    );
    content = AnimatedContainer(
      duration: Motion.of(context, Motion.micro),
      curve: MotionCurves.standard,
      padding: EdgeInsets.symmetric(horizontal: iconOnly ? 0 : Space.m),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? cardFill(colors) : Colors.transparent,
        borderRadius: BorderRadius.circular(iconOnly ? Radii.pill : Metrics.of(context).controlRadius),
        boxShadow: on ? restShadow(colors.isDark) : null,
      ),
      child: expand ? FittedBox(fit: BoxFit.scaleDown, child: content) : content,
    );
    if (iconOnly) {
      // Icon-only segments are perfect circles: a square whose side equals the
      // track's inner height (track height minus the 2px inset on each side).
      final side = height - 4;
      content = SizedBox.square(dimension: side, child: content);
    }
    final tap = Semantics(
      button: true,
      selected: on,
      label: s.label,
      child: InkWell(
        key: s.key,
        onTap: () => onChanged(s.value),
        borderRadius: BorderRadius.circular(iconOnly ? Radii.pill : Metrics.of(context).controlRadius),
        child: content,
      ),
    );
    return iconOnly ? Tooltip(message: s.tooltip ?? s.label, child: tap) : tap;
  }
}

/// A keyboard hint like "Ctrl K".
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(color: baseWash(colors), borderRadius: BorderRadius.circular(Radii.extraSmall)),
      child: Text(
        label,
        style: AppText.label.style.copyWith(color: colors.text3, fontSize: 11, height: 14 / 11),
      ),
    );
  }
}

/// Bare monochrome leading glyph (no gray/tinted backing box).
/// [tint] and [size] are kept for API compatibility; danger items keep danger ink.
class TintedIconTile extends StatelessWidget {
  const TintedIconTile({super.key, this.icon, this.emoji, required this.tint, this.size});

  final IconData? icon;
  final String? emoji;
  final CategoryTint tint;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final glyph = size != null ? size!.clamp(16.0, m.leadGlyph) : m.leadGlyph;
    final fg = tint.foreground == colors.danger ? colors.danger : colors.text2;
    return SizedBox.square(
      dimension: m.leadTile,
      child: Center(
        child: emoji != null
            ? Text(emoji!, style: TextStyle(fontSize: glyph - 2, height: 1))
            : Icon(icon, size: glyph, color: fg),
      ),
    );
  }
}

/// Small metadata chip (tag, due date, size, domain).
class MetaChip extends StatelessWidget {
  const MetaChip({super.key, required this.label, this.icon, this.tint, this.strong = false});

  final String label;
  final IconData? icon;
  final CategoryTint? tint;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    // Flat neutral metadata. Only a status color (danger) survives; types,
    // priorities and tags are plain gray text.
    final fg = tint != null && tint!.foreground == colors.danger ? colors.danger : colors.text2;
    return SizedBox(
      height: 20,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (strong ? AppText.label : AppText.caption).style.copyWith(color: fg, fontSize: 12.5, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Colored dot + label for sync state.
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 8, this.ring});
  final Color color;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: ring == null ? null : Border.all(color: ring!, width: 2),
      ),
    );
  }
}

/// Icon + title + helpful copy + primary action, centered.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.tint = 'message',
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final String tint;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: colors.text3),
              const SizedBox(height: Space.l),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              if (message != null) ...[
                const SizedBox(height: Space.xs + 2),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: AppText.body.style.copyWith(color: colors.text2),
                ),
              ],
              if (action != null) ...[const SizedBox(height: Space.l), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Placeholder rows while the first sync runs.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 6});
  final int rows;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: colors.fill, borderRadius: BorderRadius.circular(Radii.extraSmall)),
    );
    return ListView.builder(
      key: const Key('inboxSkeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
      itemCount: rows,
      itemBuilder: (context, i) => Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.s + 2),
        child: Row(
          children: [
            Container(
              width: Sizes.iconTile,
              height: Sizes.iconTile,
              decoration: BoxDecoration(color: colors.fill, borderRadius: BorderRadius.circular(10)),
            ),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(160.0 + (i % 3) * 60, 12),
                  const SizedBox(height: Space.s),
                  bar(100.0 + (i % 2) * 120, 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Blur of every frosted pane: WinUI Acrylic's blur amount is 30.
const frostSigma = 30.0;

/// Fill of a content-layer card on the base layer (Windows 11 "card pattern":
/// the content layer is split into cards, no outer container). Light: white
/// on the grey base; dark: a lighter grey on the dark base. Over a wallpaper
/// the card stays nearly opaque so text keeps 4.5:1.
Color cardFill(AppColors colors) => colors.isDark ? colors.elevated : colors.background;

/// Fill of a pane: opaque without a wallpaper; over one, translucent by
/// exactly as much as keeps the weakest text at AA ([frostAlphaFor]).
Color paneFill(BuildContext context, AppColors colors, {Color? base, Color? text}) {
  final fill = base ?? cardFill(colors);
  if (!WallpaperScope.of(context)) return fill;
  final a = frostAlphaFor(
    tint: fill,
    text: text ?? colors.text3,
    dark: colors.isDark,
    tone: WallpaperScope.toneOf(context),
  );
  return fill.withValues(alpha: a);
}

/// Neutral wash for controls that sit directly on the base layer (segmented
/// track, chips). Replaces outlines.
Color baseWash(AppColors colors) =>
    colors.isDark ? Colors.white.withValues(alpha: 0.07) : Colors.black.withValues(alpha: 0.05);

/// One content-layer card: fill + 1px hairline + faint ambient, never nested.
/// Corner radius comes from [Metrics.cardRadius] unless [radius] is given.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({super.key, required this.child, this.padding, this.radius, this.hovered = false});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? radius;

  /// Pointer is over the card: Fluent shadow4-shaped lift.
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final r = BorderRadius.circular(radius ?? Metrics.of(context).cardRadius);
    final body = Material(
      type: MaterialType.transparency,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    // Over a wallpaper the card is one frosted pane: blur + tint, no second
    // blur behind it. Elsewhere it is a plain fill.
    final frosted = WallpaperScope.of(context);
    return AnimatedContainer(
      duration: Motion.of(context, Motion.hover),
      curve: MotionCurves.standard,
      decoration: BoxDecoration(
        color: frosted ? null : cardFill(colors),
        borderRadius: r,
        boxShadow: hovered ? hoverShadow(colors.isDark) : restShadow(colors.isDark),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: r,
        border: Border.all(color: cardStroke(colors.isDark), width: 1),
      ),
      child: frosted
          ? FrostSurface(sigma: frostSigma, tint: paneFill(context, colors), borderRadius: r, child: body)
          : ClipRRect(borderRadius: r, child: body),
    );
  }
}

/// Grouped settings card (Windows 11 Settings / Android Settings).
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, required this.children, this.footer});

  final String? title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Text(title!, style: AppText.label.style.copyWith(color: colors.text2)),
            ),
          // Desktop: Windows 11 Settings pattern, one card per setting with a
          // 4px gap. Phones: one grouped card with inset dividers (Android /
          // iOS settings). Never a card inside a card either way.
          if (Metrics.of(context) == Metrics.desktop)
            for (var i = 0; i < children.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : Metrics.desktop.cardGap),
                child: SurfaceCard(child: children[i]),
              )
          else
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: Metrics.mobile.rowPadH + Metrics.mobile.leadTile + Metrics.mobile.leadGap,
                        endIndent: Metrics.mobile.rowPadH,
                        color: colors.separator,
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.s),
              child: Text(footer!, style: AppText.caption.style.copyWith(color: colors.text3)),
            ),
        ],
      ),
    );
  }
}

/// Shows [child] only while the pointer is over [area] (or it has focus).
/// On touch platforms the child is always visible, so nothing is hidden.
class HoverReveal extends StatefulWidget {
  const HoverReveal({super.key, required this.builder});

  final Widget Function(BuildContext context, bool hovered) builder;

  @override
  State<HoverReveal> createState() => _HoverRevealState();
}

class _HoverRevealState extends State<HoverReveal> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (f) => setState(() => _hover = f),
        child: widget.builder(context, _hover || !hoverCapable),
      ),
    );
  }
}

/// "刚刚", "5 分钟前", "14:20", "昨天", "周三", "11月30日", "2025年3月2日".
String relativeTime(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final diff = n.difference(t);
  String two(int v) => v.toString().padLeft(2, '0');
  if (diff.inSeconds < 60 && !diff.isNegative) return '刚刚';
  if (diff.inMinutes < 60 && !diff.isNegative) return '${diff.inMinutes} 分钟前';
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final days = today.difference(day).inDays;
  if (days == 0) return '${two(t.hour)}:${two(t.minute)}';
  if (days == 1) return '昨天';
  if (days < 7 && days > 0) return const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][t.weekday - 1];
  if (t.year == n.year) return '${t.month}月${t.day}日';
  return '${t.year}年${t.month}月${t.day}日';
}

/// Date buckets for grouped lists (Outlook / Apple Mail).
enum DateBucket { today, yesterday, thisWeek, thisMonth, earlier }

DateBucket dateBucket(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final days = today.difference(day).inDays;
  if (days <= 0) return DateBucket.today;
  if (days == 1) return DateBucket.yesterday;
  if (days < 7) return DateBucket.thisWeek;
  if (days < 31) return DateBucket.thisMonth;
  return DateBucket.earlier;
}

String dateBucketLabel(DateBucket b) => switch (b) {
  DateBucket.today => '今天',
  DateBucket.yesterday => '昨天',
  DateBucket.thisWeek => '本周',
  DateBucket.thisMonth => '本月',
  DateBucket.earlier => '更早',
};

/// Round icon button on the base layer: neutral fill, no outline. Size is the
/// platform control height (32 / 40); touch keeps a 48dp target.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.buttonKey,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Material(
          color: active ? colors.accentContainer : baseWash(colors),
          shape: const CircleBorder(),
          child: InkWell(
            key: buttonKey,
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(
              dimension: m.control,
              child: Icon(
                icon,
                size: m == Metrics.desktop ? 16 : 20,
                color: !enabled
                    ? colors.text3.withValues(alpha: 0.45)
                    : active
                    ? colors.onAccentContainer
                    : colors.text2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The one primary action of a page ("新建"): compact accent fill, platform
/// control height, control corner. Label hidden on narrow windows.
class PrimaryActionChip extends StatelessWidget {
  const PrimaryActionChip({super.key, required this.label, this.compact = false, this.menu = false});

  final String label;
  final bool compact;
  final bool menu;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    return Container(
      height: m.control,
      width: compact ? m.control : null,
      padding: compact ? null : const EdgeInsets.symmetric(horizontal: Space.m),
      // Only the square variant centers its glyph; a labelled chip must
      // shrink-wrap (an aligned Container would fill the header width).
      alignment: compact ? Alignment.center : null,
      decoration: BoxDecoration(
        color: colors.accentFill,
        borderRadius: BorderRadius.circular(compact ? m.control / 2 : m.controlRadius),
      ),
      child: compact
          ? Tooltip(
              message: label,
              child: Icon(AppIcons.add, size: 20, color: colors.onAccent),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.add, size: 16, color: colors.onAccent),
                const SizedBox(width: Space.xs + 2),
                Text(label, style: AppText.bodyStrong.style.copyWith(color: colors.onAccent)),
                if (menu) ...[
                  const SizedBox(width: Space.xs),
                  Icon(AppIcons.chevronDown, size: 16, color: colors.onAccent.withValues(alpha: 0.85)),
                ],
              ],
            ),
    );
  }
}

/// Page header used by inbox, tasks and calendar: title + status centered on
/// the content column, the primary action compact at the top right, one
/// centered control group below. Desktop shows the title; on phones the app
/// bar already shows it, so only the status line remains.
class CenteredHeader extends StatelessWidget {
  const CenteredHeader({
    super.key,
    required this.title,
    required this.status,
    required this.controls,
    this.action,
    this.leading,
    this.below = const [],
    this.showTitle = true,
    this.titleKey = const Key('pageTitle'),
  });

  final Key titleKey;
  final String title;
  final Widget status;
  final List<Widget> controls;
  final Widget? action;
  final Widget? leading;
  final List<Widget> below;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final wide = m == Metrics.desktop;
    // Phone inside the shell: the status becomes the app bar subtitle (M3
    // title/subtitle pair, 2dp apart) and the primary action joins the end of
    // the control row, so nothing pushes the status off-centre.
    final scope = wide || showTitle ? null : ShellStatusScope.maybeOf(context);
    if (scope != null) {
      final row = [...controls, ?action];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _StatusPublisher(notifier: scope, status: status),
          if (row.isNotEmpty)
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  key: const Key('headerControls'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < row.length; i++) ...[if (i > 0) const SizedBox(width: Space.s), row[i]],
                  ],
                ),
              ),
            ),
          ...below,
        ],
      );
    }
    final titleBlock = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTitle)
          Text(
            title,
            key: titleKey,
            maxLines: 1,
            style: (wide ? AppText.display : AppText.headline).style.copyWith(color: colors.text),
          ),
        if (showTitle) const SizedBox(height: 2),
        DefaultTextStyle.merge(
          style: AppText.caption.style.copyWith(color: colors.text2),
          child: status,
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: wide ? 120 : 48),
              child: titleBlock,
            ),
            if (leading != null) Align(alignment: Alignment.centerLeft, child: leading),
            if (action != null) Align(alignment: Alignment.centerRight, child: action),
          ],
        ),
        if (controls.isNotEmpty) ...[
          const SizedBox(height: Space.m),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                key: const Key('headerControls'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < controls.length; i++) ...[if (i > 0) const SizedBox(width: Space.s), controls[i]],
                ],
              ),
            ),
          ),
        ],
        ...below,
      ],
    );
  }
}


/// Provided by the narrow app shell: the page header publishes its status line
/// here and the shell shows it as the app bar subtitle.
class ShellStatusScope extends InheritedWidget {
  const ShellStatusScope({super.key, required this.notifier, required super.child});
  final ValueNotifier<Widget?> notifier;

  static ValueNotifier<Widget?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellStatusScope>()?.notifier;

  @override
  bool updateShouldNotify(ShellStatusScope oldWidget) => oldWidget.notifier != notifier;
}

class _StatusPublisher extends StatefulWidget {
  const _StatusPublisher({required this.notifier, required this.status});
  final ValueNotifier<Widget?> notifier;
  final Widget status;

  @override
  State<_StatusPublisher> createState() => _StatusPublisherState();
}

class _StatusPublisherState extends State<_StatusPublisher> {
  void _publish() {
    final status = widget.status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.notifier.value = status;
    });
  }

  @override
  void initState() {
    super.initState();
    _publish();
  }

  @override
  void didUpdateWidget(_StatusPublisher oldWidget) {
    super.didUpdateWidget(oldWidget);
    _publish();
  }

  @override
  void dispose() {
    final n = widget.notifier;
    final mine = widget.status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(n.value, mine)) n.value = null;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
