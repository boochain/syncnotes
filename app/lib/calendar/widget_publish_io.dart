import 'dart:io';

import 'package:flutter/services.dart';

import '../platform/support.dart';

Future<void> publishWidgetSnapshot(String text) async {
  try {
    final dir = Directory('${_home()}/.local/share/syncnotes-9-client');
    if (Platform.isAndroid) {
      const channel = MethodChannel('syncnotes/widget');
      await channel.invokeMethod<void>('update', {'text': text});
      return;
    }
    await dir.create(recursive: true);
    await File('${dir.path}/widget.txt').writeAsString(text);
  } catch (_) {}
}

String _home() {
  if (inFlutterTest || Platform.environment['FLUTTER_TEST'] == 'true') {
    return Directory.systemTemp.path;
  }
  return Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
}
