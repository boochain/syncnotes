import 'package:flutter/material.dart';

import '../theme/colors.dart';
import 'model.dart';

/// HIG systemPurple used for countdown items.
const countdownPurpleLight = Color(0xFFAF52DE);
const countdownPurpleDark = Color(0xFFBF5AF2);

Color roleColor(CalendarRole role, AppColors colors) => switch (role) {
      CalendarRole.event => colors.accent,
      CalendarRole.subscription => colors.warning,
      CalendarRole.important => colors.danger,
      CalendarRole.countdown => colors.isDark ? countdownPurpleDark : countdownPurpleLight,
    };

Color calendarColor(String? name, CalendarRole? role, AppColors colors) {
  final named = switch (name?.trim().toLowerCase()) {
    'blue' => colors.accent,
    'orange' => colors.warning,
    'red' => colors.danger,
    'purple' => colors.isDark ? countdownPurpleDark : countdownPurpleLight,
    'green' => colors.success,
    'gray' || 'grey' => colors.text3,
    'task' => colors.text2,
    _ => null,
  };
  if (named != null) return named;
  final hex = _parseHex(name);
  if (hex != null) return hex;
  return role != null ? roleColor(role, colors) : colors.accent;
}

Color? _parseHex(String? raw) {
  if (raw == null) return null;
  var s = raw.trim();
  if (s.startsWith('#')) s = s.substring(1);
  if (s.length == 3) {
    s = '${s[0]}${s[0]}${s[1]}${s[1]}${s[2]}${s[2]}';
  }
  if (s.length == 6) s = 'FF$s';
  if (s.length != 8) return null;
  final value = int.tryParse(s, radix: 16);
  if (value == null) return null;
  return Color(value);
}
