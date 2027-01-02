import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';

/// Active UI language (`zh` = Simplified Chinese, `en` = English).
enum AppLang { zh, en }

/// User-selected language preference.
/// Defaults to [zh] when unset so existing Chinese workflows and widget tests
/// behave deterministically; users can switch to [en] or [system] anytime.
enum AppLocaleMode { zh, en, system }

AppLocaleMode localeModeFromWire(String? raw) => switch (raw) {
  'en' => AppLocaleMode.en,
  'system' => AppLocaleMode.system,
  _ => AppLocaleMode.zh,
};

String localeModeWire(AppLocaleMode mode) => switch (mode) {
  AppLocaleMode.zh => 'zh',
  AppLocaleMode.en => 'en',
  AppLocaleMode.system => 'system',
};

AppLang resolveAppLang(AppLocaleMode mode) {
  return switch (mode) {
    AppLocaleMode.zh => AppLang.zh,
    AppLocaleMode.en => AppLang.en,
    AppLocaleMode.system =>
      PlatformDispatcher.instance.locale.languageCode.toLowerCase().startsWith('en')
          ? AppLang.en
          : AppLang.zh,
  };
}

/// Lightweight, zero-codegen bilingual i18n state.
abstract final class AppI18n {
  static AppLang current = AppLang.zh;

  static void setLocaleMode(AppLocaleMode mode) {
    current = resolveAppLang(mode);
  }

  static bool get isEn => current == AppLang.en;

  static Locale get flutterLocale =>
      isEn ? const Locale('en', 'US') : const Locale('zh', 'CN');
}

/// Inline bilingual selector usable anywhere (models, menus, widgets).
String tr(String zh, String en) => AppI18n.isEn ? en : zh;

/// Inherited notifier scope so widgets rebuild immediately on language or font switch.
class AppPreferencesScope extends InheritedWidget {
  const AppPreferencesScope({
    super.key,
    required this.lang,
    required this.localeMode,
    required this.fontKey,
    required super.child,
  });

  final AppLang lang;
  final AppLocaleMode localeMode;
  final String fontKey;

  static AppLang langOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppPreferencesScope>()?.lang ??
      AppI18n.current;

  @override
  bool updateShouldNotify(AppPreferencesScope oldWidget) =>
      oldWidget.lang != lang ||
      oldWidget.localeMode != localeMode ||
      oldWidget.fontKey != fontKey;
}

extension TrBuildContext on BuildContext {
  bool get isEn => AppPreferencesScope.langOf(this) == AppLang.en;

  String t(String zh, String en) => isEn ? en : zh;
}
