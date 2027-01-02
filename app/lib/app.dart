import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'apple/apple_auth.dart';
import 'apple/apple_shell.dart';
import 'apple/apple_theme.dart';
import 'l10n/strings.dart';
import 'm3/m3_auth.dart';
import 'm3/m3_shell.dart';
import 'm3/m3_theme.dart';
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
    this.initialUiMode,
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

  /// Optional override for tests; production defaults to [AppUiMode.m3Expressive]
  /// (persisted via [AppSettings.uiMode] so legacy UI requires explicit confirmation).
  final AppUiMode? initialUiMode;

  @override
  State<SyncNotesApp> createState() => SyncNotesAppState();
}

class SyncNotesAppState extends State<SyncNotesApp> {
  late ThemeMode _mode = widget.themeMode ?? ThemeMode.system;
  AppFontPreset _fontPreset = AppFontPreset.noto;
  AppLocaleMode _localeMode = AppLocaleMode.zh;
  late AppUiMode _uiMode = widget.initialUiMode ?? AppUiMode.m3Expressive;
  M3SeedPalette _m3Seed = M3SeedPalette.googleBlue;
  AppleAccent _appleAccent = AppleAccent.blue;
  bool _m3Frosted = true;
  SyncController? controller;
  bool _booting = false;
  bool _fgsUp = false;
  bool? _signedIn;
  bool? _appLockLocked;
  int _wallpaperRevision = 0;

  void notifyWallpaperChanged() {
    if (mounted) setState(() => _wallpaperRevision++);
  }

  int get wallpaperRevision => _wallpaperRevision;

  ThemeMode get themeMode => _mode;
  AppFontPreset get fontPreset => _fontPreset;
  AppLocaleMode get localeMode => _localeMode;
  AppLang get activeLang => resolveAppLang(_localeMode);
  AppUiMode get uiMode => _uiMode;
  M3SeedPalette get m3Seed => _m3Seed;
  AppleAccent get appleAccent => _appleAccent;
  bool get m3Frosted => _m3Frosted;

  void setUiMode(AppUiMode mode) {
    setState(() => _uiMode = mode);
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setUiMode(mode);
    }
  }

  void setM3Seed(M3SeedPalette seed) {
    setState(() => _m3Seed = seed);
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setM3Seed(seed);
    }
  }

  void setAppleAccent(AppleAccent accent) {
    setState(() => _appleAccent = accent);
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setAppleAccent(accent);
    }
  }

  void setM3Frosted(bool enabled) {
    setState(() => _m3Frosted = enabled);
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setM3Frosted(enabled);
    }
  }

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
    if (widget.initialUiMode == null) {
      _uiMode = settings.uiMode();
    }
    _m3Seed = settings.m3Seed();
    _appleAccent = settings.appleAccent();
    _m3Frosted = settings.m3Frosted;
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
      controller!.addListener(_onSessionChanged);
      _loadTheme(controller!.prefs);
      _onSessionChanged();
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

  @override
  void didUpdateWidget(covariant SyncNotesApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller?.removeListener(_onSessionChanged);
      controller = widget.controller;
      controller?.addListener(_onSessionChanged);
      if (controller != null) {
        _loadTheme(controller!.prefs);
        _onSessionChanged();
      }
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
    c.addListener(_onSessionChanged);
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
    controller?.removeListener(_onSessionChanged);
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
    final uiMode = _uiMode;
    final home = _home(uiMode);
    final lockPrefs = widget.prefs ?? controller?.prefs;
    final materialApp = MaterialApp(
      title: 'SyncNotes',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AppScrollBehavior(),
      theme: switch (uiMode) {
        AppUiMode.m3Expressive => buildM3ExpressiveTheme(Brightness.light, seed: _m3Seed),
        AppUiMode.apple => buildAppleTheme(Brightness.light, accent: _appleAccent),
        AppUiMode.legacy => buildAppTheme(Brightness.light),
      },
      darkTheme: switch (uiMode) {
        AppUiMode.m3Expressive => buildM3ExpressiveTheme(Brightness.dark, seed: _m3Seed),
        AppUiMode.apple => buildAppleTheme(Brightness.dark, accent: _appleAccent),
        AppUiMode.legacy => buildAppTheme(Brightness.dark),
      },
      themeMode: _mode,
      locale: AppI18n.flutterLocale,
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US'), Locale('en')],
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
        final Widget inner;
        if (lockPrefs == null) {
          inner = child ?? const SizedBox.shrink();
        } else {
          final appLock = AppLock(lockPrefs);
          final initialLock = _appLockLocked ?? appLock.enabled;
          inner = switch (uiMode) {
            AppUiMode.m3Expressive => M3AppLockGate(
                lock: appLock,
                initiallyLocked: initialLock,
                onLockChanged: (locked) => _appLockLocked = locked,
                child: child ?? const SizedBox.shrink(),
              ),
            AppUiMode.apple => AppleAppLockGate(
                lock: appLock,
                initiallyLocked: initialLock,
                onLockChanged: (locked) => _appLockLocked = locked,
                child: child ?? const SizedBox.shrink(),
              ),
            AppUiMode.legacy => AppLockGate(
                lock: appLock,
                initiallyLocked: initialLock,
                onLockChanged: (locked) => _appLockLocked = locked,
                child: child ?? const SizedBox.shrink(),
              ),
          };
        }
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: switch (uiMode) {
            AppUiMode.m3Expressive => m3SystemOverlayFor(brightness),
            AppUiMode.apple => appleSystemOverlayFor(brightness),
            AppUiMode.legacy => systemOverlayFor(brightness, AppColors.of(brightness)),
          },
          child: inner,
        );
      },
      home: home,
    );
    Widget rooted = AppPreferencesScope(
      lang: lang,
      localeMode: _localeMode,
      fontKey: fontPresetWire(_fontPreset),
      child: controller == null ? materialApp : AppScope(controller: controller!, child: materialApp),
    );
    if (uiMode == AppUiMode.m3Expressive) {
      rooted = M3ConfigScope(
        frostedEnabled: _m3Frosted,
        seed: _m3Seed,
        child: rooted,
      );
    } else if (uiMode == AppUiMode.apple) {
      rooted = AppleConfigScope(
        frostedEnabled: _m3Frosted,
        accent: _appleAccent,
        child: rooted,
      );
    }
    return rooted;
  }

  Widget _home(AppUiMode uiMode) {
    Widget shellFor(AppUiMode m) => switch (m) {
      AppUiMode.m3Expressive => const M3WorkspaceShell(),
      AppUiMode.apple => const AppleWorkspaceShell(),
      AppUiMode.legacy => const AppShell(),
    };
    Color splashBg(BuildContext context) => switch (uiMode) {
      AppUiMode.m3Expressive => Theme.of(context).colorScheme.surfaceContainerLow,
      AppUiMode.apple => ApplePalette.of(context).canvas,
      AppUiMode.legacy => AppColors.ofContext(context).canvas,
    };
    if (!widget.requireAuth) return shellFor(uiMode);
    if (_booting || controller == null) {
      return Builder(
        builder: (context) => Scaffold(
          key: const Key('bootSplash'),
          backgroundColor: splashBg(context),
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return ListenableBuilder(
      listenable: controller!,
      builder: (context, _) {
        if (!controller!.ready) {
          return Scaffold(
            key: const Key('bootSplash'),
            backgroundColor: splashBg(context),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        if (!controller!.signedIn) {
          return switch (uiMode) {
            AppUiMode.m3Expressive => M3AuthPage(controller: controller!),
            AppUiMode.apple => AppleAuthPage(controller: controller!),
            AppUiMode.legacy => LoginPage(controller: controller!),
          };
        }
        return RecoveryCodeGate(
          controller: controller!,
          uiMode: uiMode,
          child: shellFor(uiMode),
        );
      },
    );
  }
}

/// Blocks on the one-time recovery code after register, even if login is already gone.
class RecoveryCodeGate extends StatefulWidget {
  const RecoveryCodeGate({
    super.key,
    required this.controller,
    required this.child,
    this.uiMode = AppUiMode.legacy,
  });

  final SyncController controller;
  final Widget child;
  final AppUiMode uiMode;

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
    switch (widget.uiMode) {
      case AppUiMode.m3Expressive:
        await showM3RecoveryCodeDialog(context, code);
      case AppUiMode.apple:
        await showAppleRecoveryCodeDialog(context, code);
      case AppUiMode.legacy:
        await showRecoveryCodeDialog(context, code);
    }
    widget.controller.pendingRecoveryCode = null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
