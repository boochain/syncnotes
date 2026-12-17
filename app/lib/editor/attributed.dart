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

  void bind(EditorBlock block, {required TextStyle baseStyle, required AppColors colors}) {
    this.baseStyle = baseStyle;
    this.colors = colors;
    isCode = block.type == BlockType.code;
    spans = block.spans;
    if (text != block.text) {
      final caret = selection.extentOffset.clamp(0, block.text.length);
      value = TextEditingValue(
        text: block.text,
        selection: TextSelection.collapsed(offset: caret),
      );
    }
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? baseStyle;
    if (isCode) return highlightCode(text, base, colors);
    if (spans.isEmpty) return TextSpan(text: text, style: base);
    final pts = <int>{0, text.length};
    for (final s in spans) {
      pts.add(s.start.clamp(0, text.length));
      pts.add(s.end.clamp(0, text.length));
    }
    final sorted = pts.toList()..sort();
    final children = <InlineSpan>[];
    for (var i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (b <= a) continue;
      children.add(TextSpan(
        text: text.substring(a, b),
        style: markStyle(base, marksAt(spans, a), colors),
      ));
    }
    return TextSpan(style: base, children: children);
  }
}
