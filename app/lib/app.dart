import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'theme/theme.dart';
import 'widgets/app_shell.dart';

/// Root widget. Theme, typography and the navigation shell live here;
/// sync/session wiring arrives in milestone M1.
class SyncNotesApp extends StatefulWidget {
  const SyncNotesApp({super.key, this.themeMode});

  /// Tests can pin a theme; the running app starts in [ThemeMode.system].
  final ThemeMode? themeMode;

  @override
  State<SyncNotesApp> createState() => SyncNotesAppState();
}

class SyncNotesAppState extends State<SyncNotesApp> {
  late ThemeMode _mode = widget.themeMode ?? ThemeMode.system;

  ThemeMode get themeMode => _mode;

  void setThemeMode(ThemeMode mode) => setState(() => _mode = mode);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SyncNotes',
      debugShowCheckedModeBanner: false,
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
      home: const AppShell(),
    );
  }
}
