/// Month-grid bar: one piece of a continuous strip inside a week row.
library;

import 'package:flutter/material.dart';

import '../calendar/colors.dart';
import '../calendar/spans.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';

/// Space kept free at a rounded end, so a bar does not touch the cell edge.
const barEndInset = 4.0;

/// Where a segment starts and how wide it is, inside a row [cellW] per column.
({double left, double width}) barSegmentRect(RowSegment s, double cellW) {
  final left = s.startCol * cellW + (s.continuesBefore ? 0 : barEndInset);
  final right = (s.endCol + 1) * cellW - (s.continuesAfter ? 0 : barEndInset);
  return (left: left, width: right > left ? right - left : 0);
}

class MonthBarSegment extends StatefulWidget {
  const MonthBarSegment({
    super.key,
    required this.segment,
    required this.cellW,
    required this.height,
    required this.labelSize,
    required this.colors,
    required this.onOpen,
  });

  final RowSegment segment;
  final double cellW;
  final double height;
  final double labelSize;
  final AppColors colors;

  /// Called with the bar's own context so the editor can grow out of it.
  final void Function(BuildContext context, String itemId) onOpen;

  @override
  State<MonthBarSegment> createState() => _MonthBarSegmentState();
}

class _MonthBarSegmentState extends State<MonthBarSegment> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.segment;
    final span = s.span;
    final colors = widget.colors;
    final base = barColor(name: span.color, role: span.role, id: span.itemId, colors: colors);
    final muted = span.muted;
    // Tinted, not saturated: a soft wash of the item colour with a solid
    // leading stripe and a darker (light theme) or lighter (dark theme) label,
    // like Outlook and Google Calendar all-day chips.
    final wash = muted ? (colors.isDark ? 0.14 : 0.08) : (colors.isDark ? 0.30 : 0.16);
    var fill = Color.alphaBlend(base.withValues(alpha: wash), colors.background);
    if (_hover || _focused) fill = Color.alphaBlend(base.withValues(alpha: 0.12), fill);
    final fg = muted
        ? colors.text2
        : (colors.isDark ? Color.lerp(base, Colors.white, 0.55)! : Color.lerp(base, Colors.black, 0.45)!);
    final stripe = muted ? base.withValues(alpha: 0.5) : base;
    const r = Radius.circular(5);
    final shape = BorderRadius.horizontal(
      left: s.continuesBefore ? Radius.zero : r,
      right: s.continuesAfter ? Radius.zero : r,
    );
    final rect = barSegmentRect(s, widget.cellW);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final label = TextStyle(
      fontFamily: AppText.caption.style.fontFamily,
      fontFamilyFallback: AppText.caption.style.fontFamilyFallback,
      fontSize: widget.labelSize,
      height: 1.1,
      fontWeight: FontWeight.w500,
      color: fg,
    );
    final billingDays = s.billingCols;
    return Builder(
      builder: (triggerContext) => Semantics(
        button: true,
        label: span.label,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onOpen(triggerContext, span.itemId);
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onOpen(triggerContext, span.itemId),
            child: SizedBox(
              width: rect.width,
              height: widget.height,
              child: AnimatedContainer(
                duration: reduce ? Duration.zero : const Duration(milliseconds: 120),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: shape,
                  border: _focused ? Border.all(color: colors.accent, width: 1.5) : null,
                ),
                child: ClipRRect(
                  borderRadius: shape,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Row(
                          children: [
                            if (!s.continuesBefore) Container(width: 3, color: stripe),
                            SizedBox(
                              width: s.continuesBefore ? 12 : 5,
                              child: s.continuesBefore
                                  ? Icon(Icons.chevron_left_rounded, size: 12, color: fg.withValues(alpha: 0.7))
                                  : null,
                            ),
                            Expanded(
                              child: Text(
                                span.label,
                                key: Key('barLabel-${span.key}-${s.row}'),
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                textScaler: TextScaler.noScaling,
                                style: label,
                              ),
                            ),
                            SizedBox(
                              width: s.continuesAfter ? 12 : 5,
                              child: s.continuesAfter
                                  ? Icon(Icons.chevron_right_rounded, size: 12, color: fg.withValues(alpha: 0.7))
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      for (final col in billingDays)
                        Positioned(
                          // Centre of the day column, in this bar's own coordinates.
                          left: (col - s.startCol + 0.5) * widget.cellW - (s.continuesBefore ? 0 : barEndInset) - 1.5,
                          bottom: 1,
                          child: Container(
                            key: Key('barBill-${span.key}-${s.row}-$col'),
                            width: 3,
                            height: 3,
                            decoration: BoxDecoration(color: stripe, shape: BoxShape.circle),
                          ),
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
