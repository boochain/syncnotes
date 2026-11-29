import 'dart:async';
import 'dart:io';
import '../ui/custom_icons.dart';
import '../ui/ds.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../app_scope.dart';
import '../platform/share_out.dart';
import '../pages/doc.dart';
import '../pages/inline_md.dart';
import '../pages/page_nav.dart';
import '../models/block.dart';
import '../ui/folder_page.dart';
import '../ui/motion.dart';
import '../ui/note_editor_page.dart';
import '../ui/task_editor_page.dart';
import '../ui/tokens.dart';
import '../tasks/task_actions.dart';
import '../tasks/task_models.dart';
import '../tasks/task_queries.dart';
import 'block_type.dart';
import '../calendar/calendar_type.dart';

/// 清理来自其他设备的文件名：去掉路径分隔符和 Windows 非法字符，防止写到下载目录之外。
String safeFileName(String name) {
  var n = name.split(RegExp(r'[/\\]')).last;
  n = n.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_').trim();
  n = n.replaceAll(RegExp(r'^\.+'), '');
  if (n.isEmpty) n = 'file';
  const reserved = {'CON', 'PRN', 'AUX', 'NUL', 'COM1', 'COM2', 'COM3', 'LPT1', 'LPT2', 'LPT3'};
  if (reserved.contains(n.split('.').first.toUpperCase())) n = '_$n';
  return n;
}

void registerBuiltinTypes() {
  BlockTypes.register(MessageType());
  BlockTypes.register(NoteType());
  BlockTypes.register(PageType());
  BlockTypes.register(FileType_());
  BlockTypes.register(FolderType());
  BlockTypes.register(TaskType());
  BlockTypes.register(CalendarType());
  BlockTypes.register(UnknownType());
}

void _toast(BuildContext context, String msg) => showToast(context, msg);

// ------------------------------------------------------------------ message

class MessageType extends BlockType {
  @override
  BlockKind get kind => BlockKind.message;
  @override
  String get label => '消息';
  @override
  IconData get icon => CupertinoIcons.chat_bubble;
  @override
  Color color(ColorScheme cs) => cs.onSurfaceVariant;
  @override
  String get executeLabel => '复制';

  static String textOf(Block b) => (b.payload['text'] ?? '') as String;

  /// Android：分享到其它应用（桌面点一下就是复制，不需要额外入口）
  @override
  List<BlockAction> extraActions(BuildContext context, Block block) => [
        if (ShareOut.useSystemSheet)
          BlockAction('分享', CupertinoIcons.share, () => ShareOut.text(context, textOf(block))),
      ];

  @override
  String previewText(BuildContext context, Block block) {
    final t = textOf(block).replaceAll(RegExp(r'\s+'), ' ').trim();
    // 纯链接：第二行显示“链接 · 域名”
    final u = Uri.tryParse(t);
    if (!t.contains(' ') && u != null && u.hasScheme && u.host.isNotEmpty) return '链接 · ${u.host}';
    // 标题就是正文开头时，第二行显示剩下的部分（去掉开头的标点），避免重复
    if (block.title.isNotEmpty && t.startsWith(block.title)) {
      final rest = t.substring(block.title.length).trim();
      return rest.replaceFirst(RegExp(r'^[…\.\s：:，,。；;、—-]+'), '').trim();
    }
    return t;
  }

  @override
  Widget buildPreview(BuildContext context, Block block) => Text(
        textOf(block),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      );

  @override
  Future<void> execute(BuildContext context, Block block) async {
    final sync = AppScope.of(context).sync;
    await Clipboard.setData(ClipboardData(text: textOf(block)));
    sync.setViewed(block.id, true);
    if (context.mounted) _toast(context, '已复制到剪贴板');
  }

  @override
  Future<bool> edit(BuildContext context, Block? block, {String? parentId}) async {
    final ctrl = TextEditingController(text: block == null ? '' : textOf(block));
    final ok = await showCardDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(block == null ? '新消息' : '编辑消息'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 2,
          maxLines: 8,
          decoration: const InputDecoration(hintText: '输入消息内容'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('发送')),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty || !context.mounted) return false;
    final sync = AppScope.of(context).sync;
    final text = ctrl.text.trim();
    final title = shortTitle(text);
    if (block == null) {
      sync.create(
        kind: BlockKind.message,
        title: title,
        payload: {'text': text},
        parentId: parentId,
        viewedMode: defaultViewedMode(context),
      );
    } else {
      sync.update(block.id, title: title, payload: {...block.payload, 'text': text});
    }
    return true;
  }
}

// ------------------------------------------------------------------ note

class NoteType extends BlockType {
  /// 分享（Android 系统分享面板）/ 复制 Markdown（桌面）
  @override
  List<BlockAction> extraActions(BuildContext context, Block block) => [
        BlockAction(ShareOut.useSystemSheet ? '分享' : '复制 Markdown', CupertinoIcons.share, () {
          final md = (block.payload['markdown'] ?? '') as String;
          final title = block.title.trim();
          return ShareOut.text(context, title.isEmpty || md.trimLeft().startsWith('#') ? md : '# $title\n\n$md', subject: title);
        }),
      ];

  @override
  BlockKind get kind => BlockKind.note;
  @override
  String get label => 'Markdown 笔记';
  @override
  IconData get icon => CupertinoIcons.square_pencil;
  @override
  Color color(ColorScheme cs) => cs.onSurfaceVariant;
  @override
  String get executeLabel => '打开';

  static String mdOf(Block b) => (b.payload['markdown'] ?? '') as String;

  @override
  String previewText(BuildContext context, Block block) => plainInline(mdOf(block)
          .split('\n')
          .map((l) => l.replaceFirst(RegExp(r'^\s*(?:#{1,6}\s+|[-*+]\s+|\d+\.\s+|>\s*|- \[[ xX]\]\s+)'), ''))
          .where((l) => l.trim().isNotEmpty && l.trim() != block.title.trim())
          .join(' · '))
      .trim();

  @override
  Widget buildPreview(BuildContext context, Block block) {
    final md = mdOf(block);
    final short = md.length > 300 ? '${md.substring(0, 300)}…' : md;
    return IgnorePointer(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 96),
        child: ClipRect(child: MarkdownBody(data: short, shrinkWrap: true)),
      ),
    );
  }

  @override
  Future<void> execute(BuildContext context, Block block) async {
    AppScope.of(context).sync.setViewed(block.id, true);
    await Navigator.of(context).push(_fade(NoteEditorPage(blockId: block.id)));
  }

  @override
  Future<bool> edit(BuildContext context, Block? block, {String? parentId}) async {
    if (block != null) {
      await execute(context, block);
      return true;
    }
    final r = await Navigator.of(context)
        .push<bool>(_fade(NoteEditorPage(parentId: parentId)));
    return r == true;
  }
}

// ------------------------------------------------------------------ file

// ignore: camel_case_types
class FileType_ extends BlockType {
  @override
  BlockKind get kind => BlockKind.file;
  @override
  String get label => '文件';
  @override
  IconData get icon => CupertinoIcons.doc;
  @override
  Color color(ColorScheme cs) => cs.onSurfaceVariant;
  @override
  String get executeLabel => '打开';

  static String _fmtSize(int s) {
    if (s < 1024) return '$s B';
    if (s < 1024 * 1024) return '${(s / 1024).toStringAsFixed(1)} KB';
    return '${(s / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  @override
  String previewText(BuildContext context, Block block) {
    final name = (block.payload['name'] ?? block.title) as String;
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 && dot < name.length - 1 ? name.substring(dot + 1).toUpperCase() : '文件';
    return '$ext · ${_fmtSize((block.payload['size'] ?? 0) as int)}';
  }

  @override
  Widget buildPreview(BuildContext context, Block block) {
    final name = (block.payload['name'] ?? block.title) as String;
    final size = (block.payload['size'] ?? 0) as int;
    final sha = block.payload['sha256'] as String?;
    final short = sha != null && sha.length >= 8 ? sha.substring(0, 8) : null;
    return Row(children: [
      Icon(CupertinoIcons.paperclip, size: 16, color: Theme.of(context).colorScheme.outline),
      const SizedBox(width: 4),
      Expanded(child: Text('$name · ${_fmtSize(size)}${short == null ? '' : ' · $short'}', overflow: TextOverflow.ellipsis)),
    ]);
  }

  Future<File> _download(BuildContext context, Block block) async {
    final s = AppScope.of(context);
    final fileId = block.payload['file_id'] as String?;
    if (fileId == null) throw Exception('文件尚未上传');
    Directory? dir;
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
    dir ??= await getApplicationDocumentsDirectory();
    final name = safeFileName((block.payload['name'] ?? block.id) as String);
    final out = File('${dir.path}${Platform.pathSeparator}SyncNotes${Platform.pathSeparator}$name');
    await out.parent.create(recursive: true);
    final size = block.payload['size'];
    final sha = block.payload['sha256'] as String?;
    await s.transfers.downloadToFile(
      name: name,
      fileId: fileId,
      dest: out.path,
      total: size is int ? size : 0,
      expectSha256: sha,
    );
    return out;
  }

  @override
  Future<void> execute(BuildContext context, Block block) async {
    AppScope.of(context).sync.setViewed(block.id, true);
    _toast(context, '正在下载…');
    try {
      final f = await _download(context, block);
      final r = await OpenFilex.open(f.path);
      if (context.mounted && r.type != ResultType.done) _toast(context, '已保存到 ${f.path}');
    } catch (e) {
      if (context.mounted) _toast(context, '打开失败：$e');
    }
  }

  @override
  List<BlockAction> extraActions(BuildContext context, Block block) => [
        // 分享出去（Android 系统分享面板）；桌面用“下载”保存后再自行处理
        if (ShareOut.useSystemSheet)
          BlockAction('分享', CupertinoIcons.share, () async {
            try {
              final f = await _download(context, block);
              if (context.mounted) await ShareOut.file(context, f, name: block.payload['name'] as String?);
            } catch (e) {
              if (context.mounted) _toast(context, '分享失败：$e');
            }
          }),
        BlockAction('下载', CupertinoIcons.arrow_down_circle, () async {
          try {
            final f = await _download(context, block);
            if (context.mounted) _toast(context, '已保存到 ${f.path}');
          } catch (e) {
            if (context.mounted) _toast(context, '下载失败：$e');
          }
        }),
      ];

  @override
  Future<bool> edit(BuildContext context, Block? block, {String? parentId}) async {
    final s = AppScope.of(context);
    if (block != null) {
      // 重命名
      final ctrl = TextEditingController(text: block.title);
      final ok = await showCardDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('重命名文件'),
          content: TextField(controller: ctrl, autofocus: true, onSubmitted: (_) => Navigator.pop(c, true)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('保存')),
          ],
        ),
      );
      if (ok == true) s.sync.update(block.id, title: ctrl.text.trim());
      return ok == true;
    }
    final res = await FilePicker.pickFiles();
    if (res.isEmpty || !context.mounted) return false;
    var n = 0;
    for (final pf in res) {
      final len = await pf.xFile.length();
      if (!context.mounted) return n > 0;
      final disk = pf.path;
      final queued = isDesktopPlatform && disk != null
          ? await uploadFileBlock(context, pf.name, null, path: disk, size: len, parentId: parentId, wait: false)
          : await uploadFileBlock(context, pf.name, null, open: () => pf.xFile.openRead(), size: len, parentId: parentId, wait: false);
      if (queued) n++;
    }
    if (context.mounted) _toast(context, n <= 1 ? '已加入上传队列' : '已加入 $n 个，排队上传');
    return n > 0;
  }
}

/// 上传一个文件并创建文件块（选择文件 / 拖放 / 分享进来共用）。
/// [bytes] 只给已经在内存里的小内容；有路径或可读流时不要再整文件读进来。
Future<bool> uploadFileBlock(BuildContext context, String name, List<int>? bytes,
    {String? parentId, String? path, Stream<List<int>> Function()? open, int? size, bool wait = true}) async {
  final s = AppScope.of(context);
  if (s.settings.server == null || s.settings.token == null) return false;
  if (bytes == null && path == null && open == null) return false;
  final mode = defaultViewedMode(context);
  final total = size ?? bytes?.length ?? 0;
  var created = false;
  final fut = s.transfers.upload(
    name: name,
    bytes: bytes,
    path: path,
    open: open,
    total: total,
    onSuccess: (id, sha, size) {
      if (created) return;
      created = true;
      s.sync.create(
        kind: BlockKind.file,
        title: name,
        payload: {'name': name, 'size': size, 'file_id': id, if (sha.isNotEmpty) 'sha256': sha},
        parentId: parentId,
        viewedMode: mode,
      );
    },
  );
  if (!wait) {
    unawaited(fut.then((_) {}, onError: (Object _) {}));
    return true;
  }
  try {
    await fut;
    if (context.mounted) _toast(context, '上传完成');
    return true;
  } catch (e) {
    if (context.mounted) _toast(context, '上传失败（需在线）：$e');
    return false;
  }
}

// ------------------------------------------------------------------ folder

class FolderType extends BlockType {
  @override
  BlockKind get kind => BlockKind.folder;
  @override
  String get label => '文件夹';
  @override
  IconData get icon => CupertinoIcons.folder;
  @override
  Color color(ColorScheme cs) => cs.onSurfaceVariant;
  @override
  String get executeLabel => '进入';

  @override
  String previewText(BuildContext context, Block block) {
    final kids = AppScope.of(context).sync.childrenOf(block.id);
    final unread = kids.where((k) => !k.isViewed && k.kind != BlockKind.folder).length;
    return '${kids.length} 项${unread > 0 ? ' · $unread 未读' : ''}';
  }

  @override
  Widget buildPreview(BuildContext context, Block block) {
    final sync = AppScope.of(context).sync;
    final kids = sync.childrenOf(block.id);
    final unread = kids.where((k) => !k.isViewed && k.kind != BlockKind.folder).length;
    return Text('${kids.length} 项${unread > 0 ? ' · $unread 未读' : ''}',
        style: Theme.of(context).textTheme.bodySmall);
  }

  @override
  Future<void> execute(BuildContext context, Block block) async {
    await Navigator.of(context).push(_fade(FolderPage(folderId: block.id)));
  }

  @override
  Future<bool> edit(BuildContext context, Block? block, {String? parentId}) async {
    final sync = AppScope.of(context).sync;
    var icon = SyncIcon.normalizeKey(block?.payload['icon'] as String?, fallback: 'folder');
    final ctrl = TextEditingController(text: block?.title ?? '');
    const choices = SyncIcon.folderChoices;
    final ok = await showCardDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: Text(block == null ? '新建文件夹' : '重命名文件夹'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              onSubmitted: (_) => Navigator.pop(c, true),
              decoration: const InputDecoration(hintText: '名称，用来给笔记和文件分组'),
            ),
            const SizedBox(height: Gap.m),
            Wrap(spacing: Gap.xs, runSpacing: Gap.xs, children: [
              for (final e in choices)
                InkWell(
                  onTap: () => setLocal(() => icon = e),
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: icon == e ? AppColors.of(c).selected : null,
                      borderRadius: BorderRadius.circular(AppRadius.s),
                    ),
                    child: Emoji(e, size: 22),
                  ),
                ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('确定')),
          ],
        ),
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty || !context.mounted) return false;
    if (block == null) {
      sync.create(
        kind: BlockKind.folder,
        title: ctrl.text.trim(),
        payload: {'icon': icon},
        parentId: parentId,
        viewedMode: ViewedMode.global,
      );
    } else {
      sync.update(block.id, title: ctrl.text.trim(), payload: {...block.payload, 'icon': icon});
    }
    return true;
  }
}


// ------------------------------------------------------------------ task

class TaskType extends BlockType {
  @override
  BlockKind get kind => BlockKind.task;
  @override
  String get label => '任务';
  @override
  IconData get icon => CupertinoIcons.checkmark_alt_circle;
  @override
  Color color(ColorScheme cs) => cs.onSurfaceVariant;
  @override
  String get executeLabel => '打开';

  @override
  String previewText(BuildContext context, Block block) {
    final sync = AppScope.of(context).sync;
    final byId = taskIndexOf(sync);
    final d = taskDataOf(block);
    final pct = formatProgressPct(computeTaskProgress(block, byId));
    final due = d.dueAt == null ? '' : ' · 截止 ${formatTaskDate(d.dueAt, allDay: d.allDay)}';
    return '${taskStatusLabel(d.status)} · $pct$due';
  }

  @override
  Widget buildPreview(BuildContext context, Block block) => Text(
        previewText(context, block),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );

  @override
  Future<void> execute(BuildContext context, Block block) async {
    AppScope.of(context).sync.setViewed(block.id, true);
    await Navigator.of(context).push(_fade(TaskEditorPage(blockId: block.id, parentId: block.parentId)));
  }

  @override
  Future<bool> edit(BuildContext context, Block? block, {String? parentId}) async {
    if (block != null) {
      await execute(context, block);
      return true;
    }
    final created = saveTask(AppScope.of(context).sync, null, title: '未命名任务', data: const TaskData(), parentId: parentId);
    if (created == null || !context.mounted) return false;
    await Navigator.of(context).push(_fade(TaskEditorPage(blockId: created.id, parentId: parentId, discardIfEmpty: true)));
    return true;
  }
}

// ------------------------------------------------------------------ unknown

class UnknownType extends BlockType {
  @override
  BlockKind get kind => BlockKind.unknown;
  @override
  String get label => '未知类型';
  @override
  IconData get icon => CupertinoIcons.question_circle;
  @override
  Color color(ColorScheme cs) => cs.onSurfaceVariant;
  @override
  String get executeLabel => '查看';
  @override
  String previewText(BuildContext context, Block block) => '此版本无法显示该类型';

  @override
  Widget buildPreview(BuildContext context, Block block) =>
      const Text('此类型需要更新客户端才能显示');
  @override
  Future<void> execute(BuildContext context, Block block) async {
    if (isTaskBlock(block)) {
      await Navigator.of(context).push(_fade(TaskEditorPage(blockId: block.id, parentId: block.parentId)));
    }
  }

  @override
  Future<bool> edit(BuildContext context, Block? block, {String? parentId}) async {
    if (block != null && isTaskBlock(block)) {
      await execute(context, block);
      return true;
    }
    return false;
  }
}

Route<T> _fade<T>(Widget page) => fadeRoute(page);

// ------------------------------------------------------------------ page

/// Notion 式页面（v0.2）：内容由 text 子块组成，支持嵌套子页面。
class PageType extends BlockType {
  @override
  BlockKind get kind => BlockKind.page;
  @override
  String get label => '笔记';
  @override
  IconData get icon => CupertinoIcons.doc_text;
  @override
  Color color(ColorScheme cs) => cs.onSurfaceVariant;
  @override
  String get executeLabel => '打开';

  @override
  String previewText(BuildContext context, Block block) {
    final sync = AppScope.of(context).sync;
    final kids = sync.blocks.where((b) => b.parentId == block.id && b.kind == BlockKind.text).toList()
      ..sort((a, b) => orderOf(a).compareTo(orderOf(b)));
    return kids
        .map((b) => plainInline(docText(b)).replaceAll('\n', ' ').trim().replaceAll(RegExp(r'[。．.！!？?；;，,]+$'), ''))
        .where((t) => t.isNotEmpty)
        .take(3)
        .join(' · ');
  }

  @override
  Widget buildPreview(BuildContext context, Block block) {
    final sync = AppScope.of(context).sync;
    final kids = sync.blocks.where((b) => b.parentId == block.id && b.kind == BlockKind.text).toList()
      ..sort((a, b) => orderOf(a).compareTo(orderOf(b)));
    // 摘要：前三个非空块，去掉句末标点后用“ · ”连接；空页面不显示摘要（Notion 同款）
    final parts = kids
        .map((b) => plainInline(docText(b)).replaceAll('\n', ' ').trim().replaceAll(RegExp(r'[。．.！!？?；;，,]+$'), ''))
        .where((t) => t.isNotEmpty)
        .take(3)
        .toList();
    if (parts.isEmpty) return const SizedBox.shrink();
    return Text(
      parts.join(' · '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Future<void> execute(BuildContext context, Block block) async => openPage(context, block.id);

  @override
  Future<bool> edit(BuildContext context, Block? block, {String? parentId}) async {
    if (block != null) {
      openPage(context, block.id);
      return true;
    }
    final sync = AppScope.of(context).sync;
    final id = sync
        .create(
          kind: BlockKind.page,
          title: '',
          payload: {'icon': 'doc', 'order': DocController.nextRootOrder(sync, parentId)},
          parentId: parentId,
          viewedMode: ViewedMode.global,
        )
        .id;
    openPage(context, id);
    return true;
  }
}
