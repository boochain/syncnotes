import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// 分享出去：Android 弹系统分享面板；桌面与网页没有统一面板，改为复制到剪贴板。
class ShareOut {
  /// 测试替换：记录分享内容而不调用平台。
  static Future<void> Function(ShareParams p)? debugShare;

  static bool get useSystemSheet =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> text(BuildContext context, String text, {String? subject}) async {
    if (text.trim().isEmpty) return;
    if (debugShare != null) return debugShare!(ShareParams(text: text, subject: subject));
    if (useSystemSheet) {
      await SharePlus.instance.share(ShareParams(text: text, subject: subject));
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制，可粘贴到其它应用')));
    }
  }

  static Future<void> files(BuildContext context, List<XFile> files) async {
    if (files.isEmpty) return;
    if (debugShare != null) return debugShare!(ShareParams(files: files));
    if (useSystemSheet) {
      await SharePlus.instance.share(ShareParams(files: files));
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('桌面没有系统分享面板。可在传输页用系统程序打开该文件。')));
    }
  }
}
