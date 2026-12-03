import 'block.dart';

class SlashCommand {
  const SlashCommand({
    required this.type,
    required this.label,
    required this.hint,
    required this.needles,
    this.icon = '¶',
  });

  final BlockType type;
  final String label;
  final String hint;
  final List<String> needles;
  final String icon;
}

/// Chinese, English, and pinyin-initial aliases (no runtime pinyin library).
const slashCatalog = <SlashCommand>[
  SlashCommand(
    type: BlockType.paragraph,
    label: '段落',
    hint: '正文',
    icon: '¶',
    needles: ['段落', 'zhengwen', 'zw', 'dl', 'paragraph', 'text', 'p'],
  ),
  SlashCommand(
    type: BlockType.heading1,
    label: '标题 1',
    hint: '大标题',
    icon: 'H1',
    needles: ['标题1', '标题 1', 'yijibiaoti', 'yjbt', 'bt1', 'h1', 'heading1', 'heading 1', 'title'],
  ),
  SlashCommand(
    type: BlockType.heading2,
    label: '标题 2',
    hint: '中标题',
    icon: 'H2',
    needles: ['标题2', '标题 2', 'erjibiaoti', 'ejbt', 'bt2', 'h2', 'heading2', 'heading 2'],
  ),
  SlashCommand(
    type: BlockType.heading3,
    label: '标题 3',
    hint: '小标题',
    icon: 'H3',
    needles: ['标题3', '标题 3', 'sanjibiaoti', 'sjbt', 'bt3', 'h3', 'heading3', 'heading 3'],
  ),
  SlashCommand(
    type: BlockType.bulletedList,
    label: '项目符号',
    hint: '无序列表',
    icon: '•',
    needles: ['项目符号', '无序列表', 'xiangmufuhao', 'xmfh', 'wuxuliebiao', 'wxlb', 'bullet', 'ul', 'list'],
  ),
  SlashCommand(
    type: BlockType.numberedList,
    label: '编号列表',
    hint: '有序列表',
    icon: '1.',
    needles: ['编号列表', '有序列表', 'bianhaoliebiao', 'bhlb', 'youxuliebiao', 'yxlb', 'numbered', 'ol', 'number'],
  ),
  SlashCommand(
    type: BlockType.todo,
    label: '待办',
    hint: '可勾选',
    icon: '☑',
    needles: ['待办', '待办列表', 'daiban', 'db', 'todo', 'checkbox', 'task', 'renwu', 'rw'],
  ),
  SlashCommand(
    type: BlockType.toggle,
    label: '折叠块',
    hint: '点击展开',
    icon: '▸',
    needles: ['折叠块', '折叠', 'zhediekuai', 'zdk', 'zhedie', 'zd', 'toggle', 'fold'],
  ),
  SlashCommand(
    type: BlockType.quote,
    label: '引用',
    hint: '摘录',
    icon: '“',
    needles: ['引用', 'yinyong', 'yy', 'quote', 'blockquote'],
  ),
  SlashCommand(
    type: BlockType.callout,
    label: '提示框',
    hint: '强调说明',
    icon: '💡',
    needles: ['提示框', '提示', 'tishikuang', 'tsk', 'tishi', 'ts', 'callout', 'hint'],
  ),
  SlashCommand(
    type: BlockType.code,
    label: '代码',
    hint: '代码块',
    icon: '</>',
    needles: ['代码', '代码块', 'daima', 'dm', 'daimakuai', 'dmk', 'code', 'codeblock'],
  ),
  SlashCommand(
    type: BlockType.divider,
    label: '分割线',
    hint: '视觉分隔',
    icon: '—',
    needles: ['分割线', '分隔线', 'fengexian', 'fgx', 'divider', 'hr'],
  ),
  SlashCommand(
    type: BlockType.image,
    label: '图片',
    hint: '用链接嵌入（不上传文件）',
    icon: '🖼',
    needles: ['图片', '图像', 'tupian', 'tp', 'tuxiang', 'tx', 'image', 'img', 'picture'],
  ),
  SlashCommand(
    type: BlockType.childPage,
    label: '子页面',
    hint: '嵌套一页',
    icon: '📄',
    needles: ['子页面', '页面', 'zimianye', 'zym', 'yemian', 'ym', 'page', 'subpage', 'child'],
  ),
];

List<SlashCommand> filterSlash(String raw) {
  var q = raw.trim().toLowerCase();
  if (q.startsWith('/')) q = q.substring(1);
  if (q.isEmpty) return slashCatalog;
  return [
    for (final cmd in slashCatalog)
      if (cmd.needles.any((n) => n.toLowerCase().contains(q) || n.toLowerCase().startsWith(q)) ||
          cmd.label.toLowerCase().contains(q))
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
