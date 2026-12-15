import 'dart:io';

import 'package:flutter/services.dart';

import 'open_path_hook.dart';
import 'support.dart';

Future<bool> openLocalPath(String path, {String? mime}) async {
  final hook = OpenPathHook.debugOpen;
  if (hook != null) return hook(path, mime: mime);
  if (path.isEmpty || inFlutterTest) return false;
  try {
    if (Platform.isAndroid) {
      const channel = MethodChannel('syncnotes/open');
      final ok = await channel.invokeMethod<bool>('open', {'path': path, 'mime': mime});
      return ok == true;
    }
    if (Platform.isMacOS) {
      final result = await Process.run('open', [path]);
      return result.exitCode == 0;
    }
    if (Platform.isWindows) {
      final result = await Process.run('cmd', ['/c', 'start', '', path]);
      return result.exitCode == 0;
    }
    final result = await Process.run('xdg-open', [path]);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}
