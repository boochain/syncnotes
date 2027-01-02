import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/typography.dart';

final _tokenPattern = RegExp(
  r'(//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/|"(\\.|[^"\\])*"|'
  r"'(\\.|[^'\\])*'|`(\\.|[^`\\])*`|"
  r'\b\d+(?:\.\d+)?\b|\b[A-Za-z_][\w]*\b|[^\w\s])',
  multiLine: true,
);

const _keywords = {
  'if', 'else', 'for', 'while', 'return', 'class', 'void', 'int', 'var',
  'final', 'const', 'true', 'false', 'null', 'this', 'new', 'await', 'async',
  'import', 'export', 'from', 'function', 'def', 'fn', 'let', 'pub', 'use',
  'struct', 'enum', 'match', 'switch', 'case', 'break', 'continue', 'try',
  'catch', 'throw', 'extends', 'implements', 'static', 'override', 'late',
  'typedef', 'with', 'in', 'of', 'and', 'or', 'not', 'elif', 'lambda',
  'package', 'part', 'library', 'required', 'yield', 'super', 'get', 'set',
  'bool', 'double', 'String', 'List', 'Map', 'Set', 'Future', 'Stream',
  'i32', 'i64', 'u32', 'u64', 'usize', 'mut', 'impl', 'trait', 'where',
  'self', 'Self', 'mod', 'crate', 'unsafe', 'dyn', 'move', 'ref',
  'select', 'insert', 'update', 'delete', 'into', 'values',
  'default', 'typeof', 'instanceof',
};

/// Lightweight syntax coloring for the code block. Keywords, strings,
/// comments and numbers only — not a full language grammar.
TextSpan highlightCode(String source, TextStyle base, AppColors colors) {
  final keyword = base.copyWith(color: colors.accent, fontWeight: FontWeight.w600);
  final string = base.copyWith(color: colors.success);
  final comment = base.copyWith(color: colors.text3, fontStyle: FontStyle.italic);
  final number = base.copyWith(color: colors.warning);
  final punct = base.copyWith(color: colors.text2);

  final children = <InlineSpan>[];
  var cursor = 0;
  for (final m in _tokenPattern.allMatches(source)) {
    if (m.start > cursor) {
      children.add(TextSpan(text: source.substring(cursor, m.start), style: base));
    }
    final tok = m.group(0)!;
    TextStyle style = base;
    if (tok.startsWith('//') || tok.startsWith('#') || tok.startsWith('/*')) {
      style = comment;
    } else if (tok.startsWith('"') || tok.startsWith("'") || tok.startsWith('`')) {
      style = string;
    } else if (RegExp(r'^\d').hasMatch(tok)) {
      style = number;
    } else if (_keywords.contains(tok) || _keywords.contains(tok.toLowerCase())) {
      style = keyword;
    } else if (RegExp(r'^[^\w\s]$').hasMatch(tok)) {
      style = punct;
    }
    children.add(TextSpan(text: tok, style: style));
    cursor = m.end;
  }
  if (cursor < source.length) {
    children.add(TextSpan(text: source.substring(cursor), style: base));
  }
  if (children.isEmpty) return TextSpan(text: source, style: base);
  return TextSpan(style: base, children: children);
}

TextStyle markStyle(TextStyle base, Set<String> marks, AppColors colors) {
  var s = base;
  if (marks.contains('bold')) {
    final w = base.fontWeight?.value ?? 400;
    s = s.copyWith(fontWeight: w >= 600 ? FontWeight.w800 : FontWeight.w600);
  }
  if (marks.contains('italic')) s = s.copyWith(fontStyle: FontStyle.italic);
  if (marks.contains('strikethrough')) {
    final existing = s.decoration;
    s = s.copyWith(
      decoration: TextDecoration.combine([
        if (existing != null && existing != TextDecoration.none) existing,
        TextDecoration.lineThrough,
      ]),
    );
  }
  if (marks.contains('code')) {
    s = s.copyWith(
      fontFamily: FontTokens.mono,
      fontFamilyFallback: FontTokens.monoFallback,
      backgroundColor: colors.fill,
    );
  }
  if (marks.contains('link')) {
    final existing = s.decoration;
    s = s.copyWith(
      color: colors.accent,
      decoration: TextDecoration.combine([
        if (existing != null && existing != TextDecoration.none) existing,
        TextDecoration.underline,
      ]),
    );
  }
  return s;
}
