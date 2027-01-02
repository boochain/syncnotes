import 'package:flutter/material.dart';

import '../theme/colors.dart';
import 'block.dart';
import 'highlight.dart';
import 'spans.dart';

/// Text controller that paints [EditorBlock] spans (or code highlighting).
class AttributedController extends TextEditingController {
  AttributedController({super.text});

  List<InlineSpanMark> spans = [];
  bool isCode = false;
  late TextStyle baseStyle;
  late AppColors colors;

  /// Updates styling metadata for `buildTextSpan` without mutating [value]
  /// (safe to call inside `build()`).
  void setPaintConfig(
    EditorBlock block, {
    required TextStyle baseStyle,
    required AppColors colors,
  }) {
    this.baseStyle = baseStyle;
    this.colors = colors;
    isCode = block.type == BlockType.code;
    spans = block.spans;
  }

  /// Syncs external model text changes into the controller outside `build()`,
  /// while preserving active IME composing runs (e.g. Pinyin / Shuangpin).
  void syncTextFromBlock(EditorBlock block) {
    isCode = block.type == BlockType.code;
    spans = block.spans;
    final composingActive = value.composing.isValid && !value.composing.isCollapsed;
    if (text != block.text && !composingActive) {
      final caret = selection.extentOffset.clamp(0, block.text.length);
      value = TextEditingValue(
        text: block.text,
        selection: TextSelection.collapsed(offset: caret),
      );
    }
  }

  void bind(EditorBlock block, {required TextStyle baseStyle, required AppColors colors}) {
    setPaintConfig(block, baseStyle: baseStyle, colors: colors);
    syncTextFromBlock(block);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? baseStyle;
    final hasComposing =
        withComposing && value.composing.isValid && !value.composing.isCollapsed;
    if (isCode && !hasComposing) return highlightCode(text, base, colors);
    if (spans.isEmpty && !hasComposing) return TextSpan(text: text, style: base);
    final pts = <int>{0, text.length};
    if (!isCode) {
      for (final s in spans) {
        pts.add(s.start.clamp(0, text.length));
        pts.add(s.end.clamp(0, text.length));
      }
    }
    final compStart = hasComposing ? value.composing.start.clamp(0, text.length) : -1;
    final compEnd = hasComposing ? value.composing.end.clamp(0, text.length) : -1;
    if (hasComposing && compEnd > compStart) {
      pts.add(compStart);
      pts.add(compEnd);
    }
    final sorted = pts.toList()..sort();
    final children = <InlineSpan>[];
    for (var i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (b <= a) continue;
      var runStyle = isCode ? base : markStyle(base, marksAt(spans, a), colors);
      if (hasComposing && a >= compStart && b <= compEnd) {
        runStyle = runStyle.copyWith(
          decoration: TextDecoration.combine([
            if (runStyle.decoration != null) runStyle.decoration!,
            TextDecoration.underline,
          ]),
        );
      }
      children.add(TextSpan(
        text: text.substring(a, b),
        style: runStyle,
      ));
    }
    return TextSpan(style: base, children: children);
  }
}
