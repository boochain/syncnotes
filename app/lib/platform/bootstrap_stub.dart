import 'package:shared_preferences/shared_preferences.dart';

/// No desktop / Android native bootstrap on web.
Future<void> preparePlatform(SharedPreferences prefs) async {}
