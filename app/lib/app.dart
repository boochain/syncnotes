import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n/strings.dart';
import 'pages/login_page.dart';
import 'platform/android_service.dart';
import 'platform/desktop.dart';
import 'platform/support.dart';
import 'sync/app_lock.dart';
import 'sync/controller.dart';
import 'sync/settings_prefs.dart';
import 'theme/colors.dart';
import 'theme/font_loader.dart';
import 'theme/motion.dart';
import 'theme/theme.dart';
import 'theme/typography.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/app_shell.dart';

/// Provides [SyncController] to the signed-in shell.
class AppScope extends InheritedNotifier<SyncController> {
  const AppScope({super.key, required SyncController controller, required super.child})
      : super(notifier: controller);

  static SyncController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier;

  static SyncController of(BuildContext context) {
    final c = maybeOf(context);
    assert(c != null, 'AppScope not found');
    return c!;
  }
}

/// Root widget. Theme, typography, auth and the navigation shell live here.
class SyncNotesApp extends StatefulWidget {
  const SyncNotesApp({
    super.key,
    this.themeMode,
    this.requireAuth = true,
    this.prefs,
    this.httpClient,
    this.controller,
    this.pollInterval = const Duration(seconds: 20),
  });

  /// Tests can pin a theme; the running app starts in [ThemeMode.system].
  final ThemeMode? themeMode;

  /// Foundation widget tests set this to false so they can exercise the shell
  /// without a running server or a saved session.
  final bool requireAuth;

  final SharedPreferences? prefs;
  final http.Client? httpClient;
  final SyncController? controller;
  final Duration pollInterval;

  @override
  State<SyncNotesApp> createState() => SyncNotesAppState();
}

class SyncNotesAppState extends State<SyncNotesApp> {
  late ThemeMode _mode = widget.themeMode ?? ThemeMode.system;
  AppFontPreset _fontPreset = AppFontPreset.noto;
  AppLocaleMode _localeMode = AppLocaleMode.zh;
  SyncController? controller;
  bool _booting = false;
  bool _fgsUp = false;
  bool? _signedIn;

  ThemeMode get themeMode => _mode;
  AppFontPreset get fontPreset => _fontPreset;
  AppLocaleMode get localeMode => _localeMode;
  AppLang get activeLang => resolveAppLang(_localeMode);

  void setThemeMode(ThemeMode mode) {
    setState(() => _mode = mode);
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setThemeMode(mode);
    }
  }

  void setFontPreset(AppFontPreset preset) {
    FontTokens.activePreset = preset;
    setState(() => _fontPreset = preset);
    unawaited(AppFonts.ensureFullLoaded(preset));
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setFontPreset(preset);
    }
  }

  void setLocaleMode(AppLocaleMode mode) {
    AppI18n.current = resolveAppLang(mode);
    setState(() => _localeMode = mode);
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setLocaleMode(mode);
    }
  }

  void _loadTheme(SharedPreferences prefs) {
    final settings = AppSettings(prefs);
    if (widget.themeMode == null) {
      _mode = settings.themeMode();
    }
    _fontPreset = settings.fontPreset();
    _localeMode = settings.localeMode();
    FontTokens.activePreset = _fontPreset;
    AppI18n.current = resolveAppLang(_localeMode);
  }

  @override
  void initState() {
    super.initState();
    FontTokens.activePreset = AppFontPreset.noto;
    AppI18n.current = AppLang.zh;
    if (widget.controller != null) {
      controller = widget.controller;
      _loadTheme(controller!.prefs);
    } else if (widget.prefs != null) {
      _loadTheme(widget.prefs!);
      if (widget.requireAuth) {
        _booting = true;
        _boot();
      }
    } else if (widget.requireAuth) {
      _booting = true;
      _boot();
    }
  }

  Future<void> _boot() async {
    final prefs = widget.prefs ?? await SharedPreferences.getInstance();
    final c = SyncController(prefs: prefs, httpClient: widget.httpClient, pollInterval: widget.pollInterval);
    final hasSession = c.restoreLocal();
    if (!mounted) {
      c.dispose();
      return;
    }
    setState(() {
      controller = c;
      _booting = false;
      _loadTheme(prefs);
    });
    _onSessionChanged();
    if (hasSession) {
      unawaited(c.connectOnline());
    }
  }

  void _onSessionChanged() {
    final signedIn = controller?.signedIn ?? false;
    if (_signedIn == signedIn) return;
    _signedIn = signedIn;
    _bindDesktop(signedIn ? controller : null);
    unawaited(_syncAndroidService(signedIn));
  }

  void _bindDesktop(SyncController? c) {
    if (!isDesktop || inFlutterTest) return;
    DesktopShell.instance.onRestore = c == null
        ? null
        : () {
            c.onAppResumed();
          };
  }

  Future<void> _syncAndroidService(bool signedIn) async {
    if (!AndroidSyncService.supported) return;
    if (signedIn && !_fgsUp) {
      AndroidSyncService.init(autoRunOnBoot: true);
      _fgsUp = await AndroidSyncService.start();
    } else if (!signedIn && _fgsUp) {
      await AndroidSyncService.stop();
      _fgsUp = false;
    }
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      controller?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    FontTokens.activePreset = _fontPreset;
    final lang = resolveAppLang(_localeMode);
    AppI18n.current = lang;
    final home = _home();
    final lockPrefs = widget.prefs ?? controller?.prefs;
    final materialApp = MaterialApp(
      title: 'SyncNotes',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AppScrollBehavior(),
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: _mode,
      locale: AppI18n.flutterLocale,
      supportedLocales: const [Locale('zh', 'CN'), Locale('en_US'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final brightness = Theme.of(context).brightness;
        if (isDesktop && !inFlutterTest) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(DesktopShell.instance.syncWindowTheme(brightness));
          });
        }
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemOverlayFor(brightness, AppColors.of(brightness)),
          child: lockPrefs == null
              ? (child ?? const SizedBox.shrink())
              : AppLockGate(lock: AppLock(lockPrefs), child: child ?? const SizedBox.shrink()),
        );
      },
      home: home,
    );
    return AppPreferencesScope(
      lang: lang,
      localeMode: _localeMode,
      fontKey: fontPresetWire(_fontPreset),
      child: controller == null ? materialApp : AppScope(controller: controller!, child: materialApp),
    );
  }

  Widget _home() {
    if (!widget.requireAuth) return const AppShell();
    if (_booting || controller == null || !controller!.ready) {
      return Builder(
        builder: (context) => Scaffold(
          key: const Key('bootSplash'),
          backgroundColor: AppColors.ofContext(context).canvas,
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return ListenableBuilder(
      listenable: controller!,
      builder: (context, _) {
        _onSessionChanged();
        if (!controller!.signedIn) {
          return LoginPage(controller: controller!);
        }
        return RecoveryCodeGate(controller: controller!, child: const AppShell());
      },
    );
  }
}

/// Blocks on the one-time recovery code after register, even if login is already gone.
class RecoveryCodeGate extends StatefulWidget {
  const RecoveryCodeGate({super.key, required this.controller, required this.child});

  final SyncController controller;
  final Widget child;

  @override
  State<RecoveryCodeGate> createState() => _RecoveryCodeGateState();
}

class _RecoveryCodeGateState extends State<RecoveryCodeGate> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  @override
  void didUpdateWidget(covariant RecoveryCodeGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  Future<void> _maybeShow() async {
    final code = widget.controller.pendingRecoveryCode;
    if (!mounted || _shown || code == null || code.isEmpty) return;
    _shown = true;
    await showRecoveryCodeDialog(context, code);
    widget.controller.pendingRecoveryCode = null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
