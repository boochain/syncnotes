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

const _barPalette = [
  Color(0xFF2F6FDE), // blue
  Color(0xFF2E9E5B), // green
  Color(0xFFE08A1E), // orange
  Color(0xFF8E5BD6), // purple
  Color(0xFFD6477C), // pink
  Color(0xFF1F9AA8), // teal
];

/// Fill of a bar in the month grid. A colour the user picked wins; subscriptions
/// without one get a stable colour from their id so neighbours can be told apart.
Color barColor({required String? name, required CalendarRole role, required String id, required AppColors colors}) {
  final picked = name == null || name.trim().isEmpty ? null : name;
  if (picked != null) return calendarColor(picked, role, colors);
  if (role == CalendarRole.subscription) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return _barPalette[h % _barPalette.length];
  }
  return roleColor(role, colors);
}

/// Text colour with the better contrast on [fill].
Color onBarColor(Color fill) {
  const light = Color(0xFFFFFFFF);
  const dark = Color(0xFF1B1B1F);
  double ratio(Color a, Color b) {
    final la = a.computeLuminance() + 0.05;
    final lb = b.computeLuminance() + 0.05;
    return la > lb ? la / lb : lb / la;
  }

  return ratio(fill, light) >= ratio(fill, dark) ? light : dark;
}
