/// Shared building blocks for the SyncNotes visual language: v0.8.5 Apple HIG
/// clarity + Linear surface hierarchy + Material 3 touch targets.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'frost.dart';
import 'wallpaper.dart';

/// True when the primary pointer supports hover (desktop, web).
bool get hoverCapable =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Single-line label optically centered against neighboring icons and button /
/// pill containers across Noto Sans SC, SyncNotes WenKai, and system fonts.
///
/// When [style] is omitted, inherits [DefaultTextStyle] (for example inside
/// `FilledButton`, `OutlinedButton`, `TextButton`, and `FilterChip`) and shifts
/// only the text glyphs by [FontTokens.opticalCenterDy] while leaving sibling
/// icons at their exact geometric vertical center.
class OpticalText extends StatelessWidget {
  const OpticalText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.softWrap,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;
  final bool? softWrap;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style;
    final effectiveSize = style?.fontSize ?? base.fontSize ?? 14.0;
    final dy = FontTokens.opticalCenterDy(effectiveSize);
    final resolvedStyle = style == null
        ? const TextStyle(leadingDistribution: TextLeadingDistribution.even)
        : style!.copyWith(leadingDistribution: TextLeadingDistribution.even);
    final label = Text(
      text,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      textAlign: textAlign,
      textHeightBehavior: FontTokens.buttonTextHeightBehavior,
      style: resolvedStyle,
    );
    if (dy == 0) return label;
    return Transform.translate(offset: Offset(0, dy), child: label);
  }
}

/// Crisp, sleek Apple/Fluent/Linear toggle switch with zero invisible right
/// inset so its right edge lands flush with sibling buttons and chevrons.
class AlignedSwitch extends StatelessWidget {
  const AlignedSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.adaptive = false,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool adaptive;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final compact = m == Metrics.desktop;
    final width = compact ? 38.0 : 44.0;
    final height = compact ? 22.0 : 26.0;
    final knob = height - 4.0;
    final enabled = onChanged != null;
    final trackColor = value
        ? colors.accentFill
        : (colors.isDark ? const Color(0xFF343640) : const Color(0xFFDCDCE2));
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.pill),
          onTap: enabled ? () => onChanged!(!value) : null,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.48,
            child: AnimatedContainer(
              duration: Motion.of(context, const Duration(milliseconds: 150)),
              curve: MotionCurves.emphasizedDecelerate,
              width: width,
              height: height,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(Radii.pill),
                border: value
                    ? null
                    : Border.all(
                        color: colors.isDark ? const Color(0x1EFFFFFF) : const Color(0x14000000),
                        width: 0.75,
                      ),
              ),
              child: AnimatedAlign(
                duration: Motion.of(context, const Duration(milliseconds: 150)),
                curve: MotionCurves.emphasizedDecelerate,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: knob,
                  height: knob,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x28000000),
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Trailing disclosure chevron shifted right to cancel empty glyph sidebearing
/// so its visible tip aligns flush with buttons and switches above it.
class AlignedChevron extends StatelessWidget {
  const AlignedChevron({super.key, this.size = 18, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(4, 0),
      child: Icon(
        AppIcons.chevronRight,
        size: size,
        color: color ?? AppColors.ofContext(context).text3,
      ),
    );
  }
}

/// Apple / Things 3 inset-grouped card container for editors and forms.
/// Draws clean 1px hairline dividers between direct child rows.
class EditorCard extends StatelessWidget {
  const EditorCard({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final items = children.where((w) => w is! SizedBox || (w.height ?? 0) > 0 || (w.width ?? 0) > 0).toList();
    return SurfaceCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0 && padding == EdgeInsets.zero)
              Divider(height: 1, thickness: 1, indent: Space.l, endIndent: Space.l, color: colors.separator),
            items[i],
          ],
        ],
      ),
    );
  }
}

/// Uniform-height grouped form row inside an [EditorCard].
/// Guarantees every label aligns at `cardLeft + 16px` and every trailing value,
/// switch, or chevron lands dead-flush at `cardRight - 16px`.
class EditorRow extends StatelessWidget {
  const EditorRow({
    super.key,
    required this.label,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final String label;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final desktop = Metrics.of(context) == Metrics.desktop;
    final body = ConstrainedBox(
      constraints: BoxConstraints(minHeight: desktop ? 44 : 48),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: Space.l,
          vertical: subtitle == null ? Space.s + 1 : Space.s + 2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: AppText.body.style.copyWith(color: colors.text),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: AppText.caption.style.copyWith(color: colors.text3),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: Space.m),
              trailing!,
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return body;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: body,
      ),
    );
  }
}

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
  final bool compact;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Padding(
      padding:
          padding ??
          EdgeInsets.fromLTRB(
            compact ? PageInsets.mobile : PageInsets.desktop,
            compact ? Space.m : Space.l,
            compact ? PageInsets.mobile : PageInsets.desktop,
            Space.m,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: title.isEmpty ? CrossAxisAlignment.center : CrossAxisAlignment.center,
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
                        style: (compact ? AppText.title : const TypeStyle(18, 24, FontWeight.w600)).style.copyWith(
                          color: colors.text,
                        ),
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

/// Unified Linear / Apple HIG rounded-rect segmented control: crisp hairline
/// sunken track (`8px` radius) with an elevated floating thumb (`6px` radius).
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
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final height = dense ? Sizes.compact + 2 : m.control;
    final outerR = Radii.small;
    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: baseWash(colors),
        borderRadius: BorderRadius.circular(outerR),
      ),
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
    final thumbFill = colors.isDark ? const Color(0xFF2D2F39) : colors.elevated;
    final innerR = Radii.small - 2;
    final fontSize = dense ? 12.0 : (height <= 30 ? 12.5 : 13.0);
    final padH = iconOnly ? 0.0 : (dense ? 9.0 : 10.0);
    Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (s.icon != null) Icon(s.icon, size: 14, color: on ? colors.accent : fg),
        if (s.icon != null && !iconOnly) const SizedBox(width: Space.xs),
        if (!iconOnly)
          OpticalText(
            s.label,
            style: (on ? AppText.bodyStrong : AppText.body).buttonStyle.copyWith(color: fg, fontSize: fontSize),
          ),
        if (!iconOnly && s.count != null && s.count! > 0) ...[
          const SizedBox(width: Space.xs),
          Container(
            height: 17,
            constraints: const BoxConstraints(minWidth: 17),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? colors.accentContainer : baseWash(colors),
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: OpticalText(
              '${s.count}',
              style: AppText.label.buttonStyle.copyWith(
                color: on ? colors.onAccentContainer : colors.text3,
                fontSize: 10.5,
              ),
            ),
          ),
        ],
      ],
    );
    content = AnimatedContainer(
      duration: Motion.of(context, Motion.micro),
      curve: MotionCurves.standard,
      padding: EdgeInsets.symmetric(horizontal: padH),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? thumbFill : Colors.transparent,
        borderRadius: BorderRadius.circular(innerR),
        border: on && colors.isDark ? Border.all(color: const Color(0x1CFFFFFF), width: 0.75) : null,
        boxShadow: on ? restShadow(colors.isDark) : null,
      ),
      child: expand ? FittedBox(fit: BoxFit.scaleDown, child: content) : content,
    );
    if (iconOnly) {
      final side = height - 6;
      content = SizedBox.square(dimension: side, child: content);
    }
    final semanticLabel = (!iconOnly && s.count != null && s.count! > 0)
        ? '${s.label} ${s.count}'
        : s.label;
    final tap = Semantics(
      button: true,
      selected: on,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: s.key,
          onTap: () => onChanged(s.value),
          borderRadius: BorderRadius.circular(innerR),
          child: content,
        ),
      ),
    );
    return iconOnly ? Tooltip(message: s.tooltip ?? s.label, child: tap) : tap;
  }
}

/// A keyboard shortcut hint pill like "Ctrl K" or "ESC".
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: baseWash(colors),
        borderRadius: BorderRadius.circular(Radii.extraSmall + 1),
        border: Border.all(color: colors.separator.withValues(alpha: 0.7), width: 0.75),
      ),
      child: OpticalText(
        label,
        softWrap: false,
        overflow: TextOverflow.visible,
        style: AppText.label.buttonStyle.copyWith(color: colors.text3, fontSize: 10),
      ),
    );
  }
}

/// Bare monochrome leading glyph (no heavy backing box).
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
    final resolvedIcon = AppIcons.resolvePageIcon(emoji) ?? icon;
    return SizedBox.square(
      dimension: m.leadTile,
      child: Center(
        child: Icon(resolvedIcon, size: glyph, color: fg),
      ),
    );
  }
}

/// Subtle monochrome metadata chip (tag, due date, file size, domain).
class MetaChip extends StatelessWidget {
  const MetaChip({super.key, required this.label, this.icon, this.tint, this.strong = false, this.pill = false});

  final String label;
  final IconData? icon;
  final CategoryTint? tint;
  final bool strong;
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final isDanger = tint != null && tint!.foreground == colors.danger;
    final isAccent = strong && tint != null && !isDanger;
    final fg = isDanger
        ? colors.danger
        : isAccent
        ? colors.onAccentContainer
        : colors.text2;
    final body = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 12.5, color: fg), const SizedBox(width: 3)],
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: OpticalText(
            label,
            style: (strong ? AppText.label : AppText.caption).buttonStyle.copyWith(color: fg, fontSize: 11.5),
          ),
        ),
      ],
    );
    if (pill || strong) {
      return Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isAccent ? colors.accentContainer : baseWash(colors),
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: body,
      );
    }
    return SizedBox(height: 20, child: Align(alignment: Alignment.centerLeft, child: body));
  }
}

/// Colored dot for sync or unread status.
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

/// Monochrome line icon + title + helpful copy + primary action, sitting
/// cleanly on the canvas with zero gray backing tile (Stitch DESIGN.md).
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
        padding: const EdgeInsets.all(Space.xxxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 32, color: colors.text3.withValues(alpha: 0.78)),
              const SizedBox(height: Space.m),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppText.title.style.copyWith(color: colors.text),
              ),
              if (message != null) ...[
                const SizedBox(height: Space.s),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: AppText.body.style.copyWith(color: colors.text2, height: 1.55),
                ),
              ],
              if (action != null) ...[const SizedBox(height: Space.xl), action!],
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
        padding: const EdgeInsets.symmetric(vertical: Space.xs + 2),
        child: SurfaceCard(
          padding: const EdgeInsets.all(Space.m),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(color: colors.fill, borderRadius: BorderRadius.circular(7)),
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
      ),
    );
  }
}

/// Blur radius for frosted panes (ordinary Gaussian blur only).
const frostSigma = 30.0;

/// Fill of a content-layer card on the workspace canvas.
Color cardFill(AppColors colors) => colors.elevated;

/// Fill of a pane: opaque without a wallpaper; translucent over wallpaper while keeping WCAG AA.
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

/// Neutral wash for sunken controls on the base layer.
Color baseWash(AppColors colors) =>
    colors.isDark ? Colors.white.withValues(alpha: 0.075) : Colors.black.withValues(alpha: 0.052);

/// Floating chrome container (quick-send capsule, floating editor format bar):
/// ordinary frosted glass where supported (Android/Linux/macOS), crisp high-alpha
/// matte capsule on Windows and Web (never samples Windows backdrop).
/// Wrapped in [RepaintBoundary] so 120Hz scrolling underneath stays isolated.
class FrostedBar extends StatelessWidget {
  const FrostedBar({
    super.key,
    required this.child,
    this.borderRadius,
    this.enableBlur = true,
    this.focused = false,
    this.padding,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final bool enableBlur;
  final bool focused;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final br = borderRadius ?? BorderRadius.circular(Radii.pill);
    final paused = FrostPauseScope.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final windows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final canBlur = frostUsesBlur(
      enableBlur: enableBlur && !paused,
      reduceMotion: reduce,
      envDisabled: FrostSurface.envDisabled,
      web: kIsWeb,
      windows: windows,
      sigma: 22,
    );
    // Genuine translucent frosted glass when Gaussian blur softens content
    // underneath; crisp near-opaque matte capsule on Windows/Web so unblurred
    // list text never ghosts behind input text.
    final tint = WallpaperScope.of(context)
        ? paneFill(context, colors)
        : colors.elevated.withValues(alpha: canBlur ? (colors.isDark ? 0.80 : 0.82) : 0.985);
    final content = padding == null ? child : Padding(padding: padding!, child: child);
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: br,
          boxShadow: floatingShadow(colors.isDark),
        ),
        child: Stack(
          children: [
            FrostSurface(
              sigma: 22,
              enableBlur: enableBlur && !paused,
              tint: tint,
              borderRadius: br,
              child: content,
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: br,
                    border: Border.all(
                      color: focused ? colors.accent : cardStroke(colors.isDark),
                      width: focused ? 1.5 : 1,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Content-layer card: crisp fill + 1px hairline + soft paper shadow, never nested.
/// Uses lightweight [DecoratedBox] composition instead of layout-animating
/// containers so 120Hz scrolling never drops frames.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({super.key, required this.child, this.padding, this.radius, this.hovered = false});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? radius;
  final bool hovered;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final r = BorderRadius.circular(radius ?? Metrics.of(context).cardRadius);
    final body = Material(
      type: MaterialType.transparency,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    final frosted = WallpaperScope.of(context);
    final stroke = hovered
        ? colors.accent.withValues(alpha: colors.isDark ? 0.34 : 0.22)
        : cardStroke(colors.isDark);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: frosted ? null : cardFill(colors),
        borderRadius: r,
        boxShadow: hovered ? hoverShadow(colors.isDark) : restShadow(colors.isDark),
      ),
      child: Stack(
        children: [
          frosted
              ? FrostSurface(sigma: frostSigma, tint: paneFill(context, colors), borderRadius: r, child: body)
              : ClipRRect(borderRadius: r, child: body),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: r,
                  border: Border.all(color: stroke, width: 1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unified v0.8.5 / Apple HIG / Notion grouped inset section card on both
/// desktop and mobile: one clean rounded card per group with indented hairline
/// dividers, eliminating fragmented per-row card boxes.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, required this.children, this.footer});

  final String? title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final visible = children.where((w) => w is! SizedBox || (w.width != 0 || w.height != 0)).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Text(title!, style: AppText.label.style.copyWith(color: colors.text2)),
            ),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < visible.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: m.rowPadH + m.leadTile + m.leadGap,
                      endIndent: m.rowPadH,
                      color: colors.separator,
                    ),
                  visible[i],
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

/// Shows hover state on pointer devices; stays true on touch so affordances remain reachable.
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
  if (diff.inSeconds.abs() < 60) return tr('刚刚', 'Just now');
  if (diff.inMinutes < 60 && !diff.isNegative) {
    return tr('${diff.inMinutes} 分钟前', '${diff.inMinutes}m ago');
  }
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final days = today.difference(day).inDays;
  if (days == 0) return '${two(t.hour)}:${two(t.minute)}';
  if (days == 1) return tr('昨天', 'Yesterday');
  if (days < 7 && days > 0) {
    return AppI18n.isEn
        ? const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][t.weekday - 1]
        : const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][t.weekday - 1];
  }
  if (AppI18n.isEn) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final m = months[t.month - 1];
    return t.year == n.year ? '$m ${t.day}' : '$m ${t.day}, ${t.year}';
  }
  if (t.year == n.year) return '${t.month}月${t.day}日';
  return '${t.year}年${t.month}月${t.day}日';
}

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
  DateBucket.today => tr('今天', 'Today'),
  DateBucket.yesterday => tr('昨天', 'Yesterday'),
  DateBucket.thisWeek => tr('本周', 'This week'),
  DateBucket.thisMonth => tr('本月', 'This month'),
  DateBucket.earlier => tr('更早', 'Earlier'),
};

/// Quiet Apple/Linear ghost toolbar icon button (`8px` radius): borderless at
/// rest so utility actions never visually compete with the primary CTA or
/// segmented controls; shows a soft tonal wash on hover or when active.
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
    final br = BorderRadius.circular(Radii.small);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Material(
          color: active ? colors.accentContainer : Colors.transparent,
          borderRadius: br,
          child: InkWell(
            key: buttonKey,
            borderRadius: br,
            hoverColor: baseWash(colors),
            onTap: onTap,
            child: SizedBox.square(
              dimension: m.control,
              child: Center(
                child: Icon(
                  icon,
                  size: m == Metrics.desktop ? 16 : 19,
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
      ),
    );
  }
}

/// Primary workspace action button ("新建") sharing the exact `8px` radius and
/// height of [FilledButton], [OutlinedButton], and [PillSegmented].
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
      padding: compact ? null : const EdgeInsets.symmetric(horizontal: 11),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.accentFill,
        borderRadius: BorderRadius.circular(Radii.small),
        boxShadow: colors.isDark
            ? null
            : [BoxShadow(color: colors.accentFill.withValues(alpha: 0.20), blurRadius: 5, offset: const Offset(0, 1.5))],
      ),
      child: compact
          ? Tooltip(
              message: label,
              child: Icon(AppIcons.add, size: 17, color: colors.onAccent),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(AppIcons.add, size: 15, color: colors.onAccent),
                const SizedBox(width: 4),
                OpticalText(
                  label,
                  style: AppText.bodyStrong.buttonStyle.copyWith(color: colors.onAccent, fontSize: 13),
                ),
                if (menu) ...[
                  const SizedBox(width: 2),
                  Icon(AppIcons.chevronDown, size: 14, color: colors.onAccent.withValues(alpha: 0.88)),
                ],
              ],
            ),
    );
  }
}

/// Unified workspace top bar (Linear / Apple macOS / Things 3):
/// - Desktop (`>= 720px`): full-width `52px` chrome strip with a `1px` bottom
///   hairline so every tab anchors its title at the exact same `x = 24px` axis
///   with zero horizontal jumping when switching views.
/// - Phone (`< 720px`): publishes status into the shell navigation bar and
///   renders a structured edge-to-edge sub-toolbar only when controls exist.
class CenteredHeader extends StatelessWidget {
  const CenteredHeader({
    super.key,
    required this.title,
    required this.status,
    required this.controls,
    this.action,
    this.leading,
    this.below = const [],
    this.belowMaxWidth,
    this.showTitle = true,
    this.spreadNarrow = false,
    this.titleKey = const Key('pageTitle'),
  });

  final Key titleKey;
  final String title;
  final Widget status;
  final List<Widget> controls;
  final Widget? action;
  final Widget? leading;
  final List<Widget> below;
  final double? belowMaxWidth;
  final bool showTitle;
  final bool spreadNarrow;

  static bool _isNonEmptyWidget(Widget w) {
    if (w is SizedBox && (w.width == 0 || w.height == 0) && w.child == null) return false;
    return true;
  }

  Widget _wrapBelow(BuildContext context, List<Widget> items, bool wide) {
    final visible = items.where(_isNonEmptyWidget).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    final hPad = wide ? PageInsets.desktop : PageInsets.mobile;
    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: visible,
    );
    if (wide && belowMaxWidth != null) {
      content = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: belowMaxWidth!),
          child: SizedBox(width: double.infinity, child: content),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, Space.s + 2, hPad, 0),
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    final m = Metrics.of(context);
    final wide = m == Metrics.desktop;
    final overWall = WallpaperScope.of(context);
    final scope = wide || showTitle ? null : ShellStatusScope.maybeOf(context);
    if (scope != null) {
      final row = [...controls, ?action];
      final Widget? bar;
      if (row.isEmpty) {
        bar = null;
      } else if (spreadNarrow && controls.isNotEmpty) {
        final trailing = [...controls.skip(1), ?action];
        bar = Row(
          key: const Key('headerControls'),
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: controls.first,
              ),
            ),
            if (trailing.isNotEmpty) ...[
              const SizedBox(width: Space.s),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < trailing.length; i++) ...[
                    if (i > 0) const SizedBox(width: Space.s),
                    trailing[i],
                  ],
                ],
              ),
            ],
          ],
        );
      } else {
        bar = Center(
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
        );
      }
      final belowBox = _wrapBelow(context, below, false);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _StatusPublisher(notifier: scope, status: status),
          if (bar != null)
            DecoratedBox(
              decoration: BoxDecoration(
                color: overWall
                    ? Colors.transparent
                    : colors.background.withValues(alpha: colors.isDark ? 0.60 : 0.72),
                border: Border(bottom: BorderSide(color: colors.separator)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: PageInsets.mobile, vertical: Space.s),
                child: bar,
              ),
            ),
          belowBox,
        ],
      );
    }

    final controlRow = controls.isEmpty
        ? null
        : Row(
            key: const Key('headerControls'),
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < controls.length; i++) ...[if (i > 0) const SizedBox(width: Space.s), controls[i]],
            ],
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final inlineToolbar = controlRow != null && constraints.maxWidth >= 680;
        final titleWidget = showTitle
            ? Text(
                title,
                key: titleKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.headline.style.copyWith(
                  color: colors.text,
                  fontSize: 20,
                  height: 1.25,
                  letterSpacing: -0.2,
                ),
              )
            : null;
        final statusWidget = DefaultTextStyle.merge(
          style: AppText.caption.style.copyWith(color: colors.text2),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          child: status,
        );
        final Widget titleBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ?titleWidget,
            if (titleWidget != null) const SizedBox(height: 2),
            statusWidget,
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: overWall
                    ? Colors.transparent
                    : colors.canvas,
                border: Border(bottom: BorderSide(color: colors.separator.withValues(alpha: 0.72))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 60),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(PageInsets.desktop, 12, PageInsets.desktop, 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (leading != null) ...[leading!, const SizedBox(width: Space.s)],
                          Expanded(child: titleBlock),
                          if (inlineToolbar) ...[
                            const SizedBox(width: Space.m),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: (constraints.maxWidth * 0.65).clamp(240.0, double.infinity)),
                              child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: controlRow),
                            ),
                          ],
                          if (action != null) ...[const SizedBox(width: Space.s + 2), action!],
                        ],
                      ),
                    ),
                  ),
                  if (controlRow != null && !inlineToolbar)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(PageInsets.desktop, 0, PageInsets.desktop, 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: controlRow),
                      ),
                    ),
                ],
              ),
            ),
            _wrapBelow(context, below, wide),
          ],
        );
      },
    );
  }
}

/// Pauses background [FrostedBar] blur when a full-height overlay (such as the
/// phone navigation drawer) covers the page, saving 120Hz GPU fill-rate.
class FrostPauseScope extends InheritedWidget {
  const FrostPauseScope({super.key, required this.paused, required super.child});
  final bool paused;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FrostPauseScope>()?.paused ?? false;

  @override
  bool updateShouldNotify(FrostPauseScope oldWidget) => oldWidget.paused != paused;
}

/// Owner-tracked mobile app-bar subtitle controller.
///
/// Prevents an outgoing destination still finishing its [SharedAxisSwitcher]
/// exit animation from overwriting or clearing the newly mounted destination's
/// status subtitle.
class PhoneStatusController extends ValueNotifier<Widget?> {
  PhoneStatusController() : super(null);

  bool _disposed = false;
  Object? _owner;

  void claim(Object owner, Widget status) {
    if (_disposed) return;
    _owner = owner;
    super.value = status;
  }

  void updateIfOwner(Object owner, Widget status) {
    if (_disposed || !identical(_owner, owner)) return;
    super.value = status;
  }

  void release(Object owner) {
    if (_disposed || !identical(_owner, owner)) return;
    _owner = null;
    super.value = null;
  }

  @override
  set value(Widget? newValue) {
    if (_disposed) return;
    super.value = newValue;
  }

  @override
  void dispose() {
    _disposed = true;
    _owner = null;
    super.dispose();
  }
}

/// Provided by the narrow app shell: the page header publishes its status line
/// here and the shell shows it as the app bar subtitle.
class ShellStatusScope extends InheritedWidget {
  const ShellStatusScope({super.key, required this.notifier, required super.child});
  final PhoneStatusController notifier;

  static PhoneStatusController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellStatusScope>()?.notifier;

  @override
  bool updateShouldNotify(ShellStatusScope oldWidget) => oldWidget.notifier != notifier;
}

class _StatusPublisher extends StatefulWidget {
  const _StatusPublisher({required this.notifier, required this.status});
  final PhoneStatusController notifier;
  final Widget status;

  @override
  State<_StatusPublisher> createState() => _StatusPublisherState();
}

class _StatusPublisherState extends State<_StatusPublisher> {
  void _claim() {
    final status = widget.status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.notifier.claim(this, status);
    });
  }

  void _update() {
    final status = widget.status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.notifier.updateIfOwner(this, status);
    });
  }

  @override
  void initState() {
    super.initState();
    _claim();
  }

  @override
  void didUpdateWidget(_StatusPublisher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notifier != widget.notifier) {
      _claim();
    } else {
      _update();
    }
  }

  @override
  void dispose() {
    final n = widget.notifier;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      n.release(this);
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
