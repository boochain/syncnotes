import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import 'block.dart';

class SlashCommand {
  const SlashCommand({
    required this.type,
    required this.labelZh,
    required this.labelEn,
    required this.hintZh,
    required this.hintEn,
    required this.needles,
    required this.glyph,
    this.icon = '¶',
    this.shortcut = '',
    this.groupZh = '基础块',
    this.groupEn = 'Basic blocks',
  });

  final BlockType type;
  final String labelZh;
  final String labelEn;
  final String hintZh;
  final String hintEn;
  final List<String> needles;
  final IconData glyph;
  final String icon;
  final String shortcut;
  final String groupZh;
  final String groupEn;

  String get label => tr(labelZh, labelEn);
  String get hint => tr(hintZh, hintEn);
  String get group => tr(groupZh, groupEn);
}

/// Chinese, English, and pinyin-initial aliases (no runtime pinyin library).
const slashCatalog = <SlashCommand>[
  SlashCommand(
    type: BlockType.paragraph,
    labelZh: '正文段落',
    labelEn: 'Text',
    hintZh: '普通正文段落',
    hintEn: 'Plain paragraph text',
    icon: 'T',
    glyph: Icons.notes_rounded,
    needles: ['段落', '正文', 'zhengwen', 'zw', 'dl', 'paragraph', 'text', 'p'],
  ),
  SlashCommand(
    type: BlockType.heading1,
    labelZh: '标题 1',
    labelEn: 'Heading 1',
    hintZh: '一级大标题',
    hintEn: 'Large section heading',
    icon: 'H1',
    shortcut: '#',
    glyph: Icons.looks_one_outlined,
    needles: ['标题1', '标题 1', 'yijibiaoti', 'yjbt', 'bt1', 'h1', 'heading1', 'heading 1', 'title'],
  ),
  SlashCommand(
    type: BlockType.heading2,
    labelZh: '标题 2',
    labelEn: 'Heading 2',
    hintZh: '二级中标题',
    hintEn: 'Medium section heading',
    icon: 'H2',
    shortcut: '##',
    glyph: Icons.looks_two_outlined,
    needles: ['标题2', '标题 2', 'erjibiaoti', 'ejbt', 'bt2', 'h2', 'heading2', 'heading 2'],
  ),
  SlashCommand(
    type: BlockType.heading3,
    labelZh: '标题 3',
    labelEn: 'Heading 3',
    hintZh: '三级小标题',
    hintEn: 'Small section heading',
    icon: 'H3',
    shortcut: '###',
    glyph: Icons.looks_3_outlined,
    needles: ['标题3', '标题 3', 'sanjibiaoti', 'sjbt', 'bt3', 'h3', 'heading3', 'heading 3'],
  ),
  SlashCommand(
    type: BlockType.todo,
    labelZh: '待办列表',
    labelEn: 'To-do list',
    hintZh: '带勾选框的任务项',
    hintEn: 'Track tasks with a checkbox',
    icon: '☑',
    shortcut: '[]',
    glyph: Icons.check_box_outlined,
    groupZh: '列表与结构',
    groupEn: 'Lists & structure',
    needles: ['待办', '待办列表', 'daiban', 'db', 'todo', 'checkbox', 'task', 'renwu', 'rw'],
  ),
  SlashCommand(
    type: BlockType.bulletedList,
    labelZh: '无序列表',
    labelEn: 'Bulleted list',
    hintZh: '圆点项目列表',
    hintEn: 'Simple bulleted list',
    icon: '•',
    shortcut: '-',
    glyph: Icons.format_list_bulleted_rounded,
    groupZh: '列表与结构',
    groupEn: 'Lists & structure',
    needles: ['项目符号', '无序列表', 'xiangmufuhao', 'xmfh', 'wuxuliebiao', 'wxlb', 'bullet', 'ul', 'list'],
  ),
  SlashCommand(
    type: BlockType.numberedList,
    labelZh: '编号列表',
    labelEn: 'Numbered list',
    hintZh: '自动递增编号',
    hintEn: 'List with ordered numbers',
    icon: '1.',
    shortcut: '1.',
    glyph: Icons.format_list_numbered_rounded,
    groupZh: '列表与结构',
    groupEn: 'Lists & structure',
    needles: ['编号列表', '有序列表', 'bianhaoliebiao', 'bhlb', 'youxuliebiao', 'yxlb', 'numbered', 'ol', 'number'],
  ),
  SlashCommand(
    type: BlockType.toggle,
    labelZh: '折叠列表',
    labelEn: 'Toggle list',
    hintZh: '可展开或收起子内容',
    hintEn: 'Toggles can hide and show inside',
    icon: '▸',
    glyph: Icons.keyboard_arrow_right_rounded,
    groupZh: '列表与结构',
    groupEn: 'Lists & structure',
    needles: ['折叠块', '折叠', '折叠列表', 'zhediekuai', 'zdk', 'zhedie', 'zd', 'toggle', 'fold'],
  ),
  SlashCommand(
    type: BlockType.quote,
    labelZh: '引用',
    labelEn: 'Quote',
    hintZh: '摘录与引文样式',
    hintEn: 'Capture a quotation',
    icon: '“',
    shortcut: '>',
    glyph: Icons.format_quote_rounded,
    groupZh: '排版与媒体',
    groupEn: 'Callouts & media',
    needles: ['引用', 'yinyong', 'yy', 'quote', 'blockquote'],
  ),
  SlashCommand(
    type: BlockType.callout,
    labelZh: '提示框',
    labelEn: 'Callout',
    hintZh: '突出显示重点说明',
    hintEn: 'Make writing stand out',
    icon: '!',
    glyph: Icons.lightbulb_outline_rounded,
    groupZh: '排版与媒体',
    groupEn: 'Callouts & media',
    needles: ['提示框', '提示', 'tishikuang', 'tsk', 'tishi', 'ts', 'callout', 'hint'],
  ),
  SlashCommand(
    type: BlockType.code,
    labelZh: '代码块',
    labelEn: 'Code block',
    hintZh: '等宽代码与一键复制',
    hintEn: 'Monospace code snippet',
    icon: '</>',
    shortcut: '```',
    glyph: Icons.code_rounded,
    groupZh: '排版与媒体',
    groupEn: 'Callouts & media',
    needles: ['代码', '代码块', 'daima', 'dm', 'daimakuai', 'dmk', 'code', 'codeblock'],
  ),
  SlashCommand(
    type: BlockType.divider,
    labelZh: '分割线',
    labelEn: 'Divider',
    hintZh: '水平细线分隔段落',
    hintEn: 'Visually divide blocks',
    icon: '—',
    shortcut: '---',
    glyph: Icons.horizontal_rule_rounded,
    groupZh: '排版与媒体',
    groupEn: 'Callouts & media',
    needles: ['分割线', '分隔线', 'fengexian', 'fgx', 'divider', 'hr'],
  ),
  SlashCommand(
    type: BlockType.image,
    labelZh: '图片',
    labelEn: 'Image',
    hintZh: '上传本地图片或嵌入链接',
    hintEn: 'Upload image or embed URL',
    icon: '▣',
    glyph: Icons.image_outlined,
    groupZh: '排版与媒体',
    groupEn: 'Callouts & media',
    needles: ['图片', '图像', 'tupian', 'tp', 'tuxiang', 'tx', 'image', 'img', 'picture'],
  ),
  SlashCommand(
    type: BlockType.childPage,
    labelZh: '子页面',
    labelEn: 'Sub-page',
    hintZh: '在当前页下新建嵌套子页',
    hintEn: 'Embed a nested sub-page',
    icon: '□',
    glyph: Icons.article_outlined,
    groupZh: '排版与媒体',
    groupEn: 'Callouts & media',
    needles: ['子页面', '页面', 'ziyemian', 'zimianye', 'zym', 'yemian', 'ym', 'page', 'subpage', 'child'],
  ),
];

List<SlashCommand> filterSlash(String raw) {
  var q = raw.trim().toLowerCase();
  if (q.startsWith('/')) q = q.substring(1);
  if (q.isEmpty) return slashCatalog;
  return [
    for (final cmd in slashCatalog)
      if (cmd.needles.any((n) => n.toLowerCase().contains(q) || n.toLowerCase().startsWith(q)) ||
          cmd.labelZh.toLowerCase().contains(q) ||
          cmd.labelEn.toLowerCase().contains(q))
        cmd,
  ];
}

/// When the block text is a slash query (`/` or `/h1`), return the query; otherwise null.
String? slashQuery(String text) {
  if (!text.startsWith('/')) return null;
  if (text.contains('\n')) return null;
  if (text.length > 24) return null;
  return text;
}
