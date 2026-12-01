/**
 * 页面文档模型（与 App lib/pages/doc.dart 同一规则）：
 * 每个内容块是独立的同步块（kind=text，parent_id = 页面或父块），按 payload.order 排序；
 * 子块 = 缩进；折叠列表收起时不显示子块；子页面（kind=page）显示为链接行。
 */
import { docTypeOf, orderOf, type Block, type DocType } from '../protocol/types';

export interface DocRow {
  block: Block;
  depth: number;
  /** 编号列表序号（从 1 开始），非编号为 0 */
  number: number;
  isPage: boolean;
  type: DocType;
}

export interface SlashCommand {
  label: string;
  hint: string;
  keywords: string[];
  type?: DocType;
  special?: 'page';
}

/** 斜杠菜单：名称、提示、关键字与 App commands.dart 一致。 */
export const SLASH_COMMANDS: SlashCommand[] = [
  { label: '文本', hint: '普通段落', keywords: ['text', 'paragraph', 'p', 'wb'], type: 'paragraph' },
  { label: '一级标题', hint: '#  大标题', keywords: ['h1', 'heading1', 'bt'], type: 'h1' },
  { label: '二级标题', hint: '##  中标题', keywords: ['h2', 'heading2'], type: 'h2' },
  { label: '三级标题', hint: '###  小标题', keywords: ['h3', 'heading3'], type: 'h3' },
  { label: '项目符号列表', hint: '-  无序列表', keywords: ['bullet', 'list', 'ul', 'lb'], type: 'bullet' },
  { label: '编号列表', hint: '1.  有序列表', keywords: ['numbered', 'ol', 'number', 'bh'], type: 'numbered' },
  { label: '待办事项', hint: '[]  复选框', keywords: ['todo', 'task', 'check', 'db'], type: 'todo' },
  { label: '折叠列表', hint: '>>  可展开收起', keywords: ['toggle', 'collapse', 'zd'], type: 'toggle' },
  { label: '引用', hint: '>  引用文字', keywords: ['quote', 'blockquote', 'yy'], type: 'quote' },
  { label: '标注', hint: '!  醒目提示框', keywords: ['callout', 'note', 'tip', 'bz'], type: 'callout' },
  { label: '代码', hint: '```  语法高亮', keywords: ['code', 'snippet', 'dm'], type: 'code' },
  { label: '分割线', hint: '---', keywords: ['divider', 'hr', 'line', 'fgx'], type: 'divider' },
  { label: '图片', hint: '上传或链接', keywords: ['image', 'img', 'picture', 'tp'], type: 'image' },
  { label: '子页面', hint: '在此页面内新建页面', keywords: ['page', 'subpage', 'ym'], special: 'page' },
];

export function filterCommands(q: string): SlashCommand[] {
  if (!q) return SLASH_COMMANDS;
  const l = q.toLowerCase();
  return SLASH_COMMANDS.filter((c) => c.label.includes(q) || c.keywords.some((k) => k.startsWith(l)));
}

export function labelForType(t: DocType): string {
  return SLASH_COMMANDS.find((c) => c.type === t)?.label ?? '文本';
}

export const CODE_LANGUAGES = ['plaintext', 'dart', 'python', 'javascript', 'typescript', 'rust', 'go', 'java', 'kotlin', 'c', 'cpp', 'csharp', 'bash', 'json', 'yaml', 'sql', 'html', 'css', 'markdown'];

export const isTextual = (t: DocType) => t !== 'divider' && t !== 'image';
export const continuesOnEnter = (t: DocType) => t === 'bullet' || t === 'numbered' || t === 'todo' || t === 'toggle';

/** Markdown 快捷方式（段首输入前缀即转换），最长前缀优先。返回 [类型, 去掉前缀的文本]。 */
export function detectShortcut(text: string): [DocType | 'todo_checked', string] | null {
  const map: Record<string, DocType | 'todo_checked'> = {
    '# ': 'h1',
    '## ': 'h2',
    '### ': 'h3',
    '- ': 'bullet',
    '* ': 'bullet',
    '+ ': 'bullet',
    '1. ': 'numbered',
    '[] ': 'todo',
    '[ ] ': 'todo',
    '[x] ': 'todo_checked',
    '> ': 'quote',
    '>> ': 'toggle',
    '! ': 'callout',
    '```': 'code',
    '---': 'divider',
  };
  const keys = Object.keys(map).sort((a, b) => b.length - a.length);
  for (const k of keys) if (text.startsWith(k)) return [map[k]!, text.slice(k.length)];
  return null;
}

function live(b: Block) {
  return !b.deleted && b.deleted_at == null;
}

export function byParent(blocks: Iterable<Block>): Map<string, Block[]> {
  const m = new Map<string, Block[]>();
  for (const b of blocks) {
    if ((b.kind !== 'text' && b.kind !== 'page') || !b.parent_id || !live(b)) continue;
    const l = m.get(b.parent_id) ?? [];
    l.push(b);
    m.set(b.parent_id, l);
  }
  for (const l of m.values()) l.sort((a, b) => orderOf(a) - orderOf(b) || a.id.localeCompare(b.id));
  return m;
}

export function docRows(pageId: string, blocks: Iterable<Block>): DocRow[] {
  const m = byParent(blocks);
  const out: DocRow[] = [];
  const walk = (p: string, depth: number, seen: Set<string>) => {
    let n = 0;
    for (const c of m.get(p) ?? []) {
      if (seen.has(c.id)) continue;
      const t = docTypeOf(c);
      n = c.kind === 'text' && t === 'numbered' ? n + 1 : 0;
      out.push({ block: c, depth, number: n, isPage: c.kind === 'page', type: t });
      if (c.kind === 'text') {
        const collapsed = t === 'toggle' && c.payload.collapsed === true;
        if (!collapsed) walk(c.id, depth + 1, new Set([...seen, c.id]));
      }
    }
  };
  walk(pageId, 0, new Set([pageId]));
  return out;
}

export function orderAfter(siblings: Block[], ref: Block | null): number {
  if (!ref) return siblings.length ? orderOf(siblings[0]!) - 1000 : 1000;
  const i = siblings.findIndex((b) => b.id === ref.id);
  const a = orderOf(ref);
  if (i < 0 || i === siblings.length - 1) return a + 1000;
  return (a + orderOf(siblings[i + 1]!)) / 2;
}

export function orderAtEnd(siblings: Block[]): number {
  return siblings.length ? orderOf(siblings[siblings.length - 1]!) + 1000 : 1000;
}

/** 页面封面色调键（与 App ds.dart coverTones 一致；旧键名映射）。颜色在 CSS `.cover-*` 中按主题给出。 */
export const COVER_KEYS = ['gray', 'blue', 'slate', 'graphite'] as const;
export const COVER_LABELS: Record<string, string> = { gray: '浅灰', blue: '浅蓝', slate: '石板', graphite: '石墨' };
const LEGACY_COVERS: Record<string, string> = { sky: 'blue', ocean: 'blue', lavender: 'slate', night: 'graphite', mint: 'gray', forest: 'slate', peach: 'gray', sunset: 'gray' };
export function coverKey(v: unknown): string | null {
  if (typeof v !== 'string' || !v) return null;
  if ((COVER_KEYS as readonly string[]).includes(v)) return v;
  return LEGACY_COVERS[v] ?? null;
}

/** App 的图标键（如 doc / folder）不是 emoji；只有真正的 emoji 才直接显示。 */
export function emojiIcon(v: unknown): string | null {
  if (typeof v !== 'string' || !v) return null;
  return /^[a-z_]+$/i.test(v) ? null : v;
}
