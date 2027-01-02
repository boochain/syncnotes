import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sync/controller.dart';
import 'support.dart';

/// 从其它应用「分享」进来的内容（Android ACTION_SEND / SEND_MULTIPLE）。
class SharedPayload {
  final String? text;
  final String? subject;
  final List<({String name, String path, int? size, String? mime})> files;
  const SharedPayload({this.text, this.subject, this.files = const []});

  static SharedPayload? fromMap(Object? m) {
    if (m is! Map) return null;
    final files = <({String name, String path, int? size, String? mime})>[
      for (final f in (m['files'] as List?) ?? const [])
        if (f is Map && f['path'] is String)
          (
            name: (f['name'] as String?) ?? 'shared',
            path: f['path'] as String,
            size: (f['size'] as num?)?.toInt(),
            mime: f['mime'] as String?,
          ),
    ];
    final text = m['text'] as String?;
    if ((text == null || text.trim().isEmpty) && files.isEmpty) return null;
    return SharedPayload(text: text, subject: m['subject'] as String?, files: files);
  }

  String get combinedText {
    final subject = this.subject?.trim();
    final body = text?.trim();
    final parts = <String>[
      if (subject != null && subject.isNotEmpty && !(body ?? '').contains(subject)) subject,
      if (body != null && body.isNotEmpty) body,
    ];
    return parts.join('\n');
  }
}

class ShareReceiver {
  static const channel = MethodChannel('syncnotes/share');
  static final incoming = ValueNotifier<SharedPayload?>(null);
  static bool _init = false;

  static Future<void> init() async {
    if (_init || !isAndroid) return;
    _init = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') incoming.value = SharedPayload.fromMap(call.arguments);
    });
    try {
      incoming.value = SharedPayload.fromMap(await channel.invokeMethod<Object?>('getInitialShare'));
    } catch (_) {}
  }
}

/// 保存分享进来的内容：文字 → 消息；文件 → 读取缓存里的字节并排队上传。
Future<int> saveShared(SyncController sync, SharedPayload p) async {
  var count = 0;
  final text = p.combinedText;
  if (text.isNotEmpty) {
    await sync.enqueueRecord(
      text: text,
      payload: {'unread': false, 'done': false, 'priority': 'default'},
    );
    count++;
  }
  for (final f in p.files) {
    try {
      await sync.ingestLocalFile(
        name: f.name,
        path: f.path,
        size: f.size,
        mime: f.mime,
        moveSource: isAndroid && !inFlutterTest,
      );
      count++;
    } catch (_) {
      // Skip unreadable/expired temporary share files instead of creating
      // broken metadata-only shell entries.
    }
  }
  return count;
}

void consumeShared(ValueNotifier<SharedPayload?> incoming) => incoming.value = null;
