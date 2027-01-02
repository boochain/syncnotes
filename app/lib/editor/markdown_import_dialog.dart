import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../platform/file_pick.dart';
import '../theme/app_icons.dart';
import '../theme/colors.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../widgets/overlay_card.dart';

class MarkdownImportHook {
  static Future<XFile?> Function()? debugPick;
}

/// Asks for Markdown (pasted or from a .md file). Returns the text, or null.
Future<String?> showMarkdownImportDialog(BuildContext context) {
  return showOverlayCard<String>(
    context: context,
    builder: (context) => const OverlayCard(width: 520, child: _MarkdownImportForm()),
  );
}

class _MarkdownImportForm extends StatefulWidget {
  const _MarkdownImportForm();

  @override
  State<_MarkdownImportForm> createState() => _MarkdownImportFormState();
}

class _MarkdownImportFormState extends State<_MarkdownImportForm> {
  final _text = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    try {
      final List<int> bytes;
      if (MarkdownImportHook.debugPick != null) {
        final file = await MarkdownImportHook.debugPick!();
        if (file == null) return;
        bytes = await file.readAsBytes();
      } else {
        final file = await pickSinglePlatformFile(acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Markdown',
            extensions: ['md', 'markdown', 'txt'],
            mimeTypes: ['text/markdown', 'text/plain'],
          ),
        ]);
        if (file == null) return;
        try {
          final len = await file.length();
          if (len > 5 * 1024 * 1024) {
            if (mounted) setState(() => _error = tr('文件超过 5 MB', 'File exceeds 5 MB'));
            return;
          }
          bytes = await file.readAsBytes();
        } finally {
          await file.cleanupTemporary();
        }
      }
      if (bytes.length > 5 * 1024 * 1024) {
        if (mounted) setState(() => _error = tr('文件超过 5 MB', 'File exceeds 5 MB'));
        return;
      }
      if (mounted) {
        setState(() {
          _text.text = utf8.decode(bytes, allowMalformed: true);
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '${tr('读取失败', 'Read failed')}：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.ofContext(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t('导入 Markdown', 'Import Markdown'), style: AppText.title.style.copyWith(color: colors.text)),
        const SizedBox(height: Space.xs),
        Text(
          context.t(
            '粘贴 Markdown，或选择 .md 文件。内容会追加到本页末尾，开头的一级标题作为本页标题（本页没有标题时）。',
            'Paste Markdown or pick a .md file. Blocks are appended to this page; a leading H1 sets an empty title.',
          ),
          style: AppText.caption.style.copyWith(color: colors.text3),
        ),
        const SizedBox(height: Space.m),
        TextField(
          key: const Key('markdownImportText'),
          controller: _text,
          minLines: 6,
          maxLines: 14,
          style: AppText.body.style.copyWith(
            color: colors.text,
            fontFamily: FontTokens.mono,
            fontFamilyFallback: FontTokens.monoFallback,
            fontSize: 13,
          ),
          decoration: InputDecoration(
            hintText: context.t('# 标题\n- 列表\n- [ ] 待办', '# Heading\n- List item\n- [ ] To-do'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.small)),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: Space.xs),
          Text(_error!, style: AppText.caption.style.copyWith(color: colors.danger)),
        ],
        const SizedBox(height: Space.m),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const Key('markdownImportFile'),
              onPressed: _pickFile,
              icon: Icon(AppIcons.upload, size: 15),
              label: Text(context.t('选择文件', 'Choose file')),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.t('取消', 'Cancel')),
                ),
                const SizedBox(width: Space.s),
                FilledButton(
                  key: const Key('markdownImportConfirm'),
                  onPressed: _text.text.trim().isEmpty ? null : () => Navigator.of(context).pop(_text.text),
                  child: Text(context.t('导入', 'Import')),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
