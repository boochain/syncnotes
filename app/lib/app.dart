import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'pages/login_page.dart';
import 'platform/android_service.dart';
import 'platform/desktop.dart';
import 'platform/support.dart';
import 'sync/app_lock.dart';
import 'sync/controller.dart';
import 'sync/settings_prefs.dart';
import 'theme/colors.dart';
import 'theme/motion.dart';
import 'theme/theme.dart';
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
  SyncController? controller;
  bool _booting = false;
  bool _fgsUp = false;
  bool? _signedIn;

  ThemeMode get themeMode => _mode;

  void setThemeMode(ThemeMode mode) {
    setState(() => _mode = mode);
    final prefs = widget.prefs ?? controller?.prefs;
    if (prefs != null) {
      AppSettings(prefs).setThemeMode(mode);
    }
  }

  void _loadTheme(SharedPreferences prefs) {
    if (widget.themeMode != null) return;
    _mode = AppSettings(prefs).themeMode();
  }

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      controller = widget.controller;
      _loadTheme(controller!.prefs);
    } else if (widget.requireAuth) {
      _booting = true;
      _boot();
    }
  }

  Future<void> _boot() async {
    final prefs = widget.prefs ?? await SharedPreferences.getInstance();
    final c = SyncController(prefs: prefs, httpClient: widget.httpClient, pollInterval: widget.pollInterval);
    await c.restore();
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
            unawaited(c.syncNow());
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
    final home = _home();
    final wrapped = controller == null ? home : AppScope(controller: controller!, child: home);
    final lockPrefs = widget.prefs ?? controller?.prefs;
    return MaterialApp(
      title: 'SyncNotes',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AppScrollBehavior(),
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: _mode,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final brightness = Theme.of(context).brightness;
        if (isDesktop && !inFlutterTest) {
          unawaited(DesktopShell.instance.syncWindowTheme(brightness));
        }
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemOverlayFor(brightness, AppColors.of(brightness)),
          child: lockPrefs == null
              ? (child ?? const SizedBox.shrink())
              : AppLockGate(lock: AppLock(lockPrefs), child: child ?? const SizedBox.shrink()),
        );
      },
      home: wrapped,
    );
  }

  Widget _home() {
    if (!widget.requireAuth) return const AppShell();
    if (_booting || controller == null || !controller!.ready) {
      return const Scaffold(
        key: Key('bootSplash'),
        body: Center(child: CircularProgressIndicator()),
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
